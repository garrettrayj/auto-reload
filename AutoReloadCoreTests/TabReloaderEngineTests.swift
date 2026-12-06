//
//  TabReloaderEngineTests.swift
//  AutoReloadCoreTests
//
//  SPDX-License-Identifier: MIT
//

import Foundation
import Testing
@testable import AutoReloadCore

/// Deterministic virtual clock for instant, flake-free testing of multi-hour and multi-week schedules.
@MainActor
final class VirtualReloaderClock: ReloaderClock {
    private struct PendingSleep {
        let id: UUID
        let deadline: Date
        let continuation: CheckedContinuation<Void, any Error>
    }

    private(set) var now: Date
    private var pendingSleeps: [PendingSleep] = []

    init(startDate: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        self.now = startDate
    }

    func sleep(for duration: Duration) async throws {
        let seconds = Double(duration.components.seconds)
            + Double(duration.components.attoseconds) / 1e18
        let deadline = now.addingTimeInterval(seconds)
        let id = UUID()

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pendingSleeps.append(PendingSleep(id: id, deadline: deadline, continuation: continuation))
            }
        } onCancel: {
            Task { @MainActor in
                self.cancelSleep(id: id)
            }
        }
    }

    private func cancelSleep(id: UUID) {
        guard let index = pendingSleeps.firstIndex(where: { $0.id == id }) else { return }
        let removed = pendingSleeps.remove(at: index)
        removed.continuation.resume(throwing: CancellationError())
    }

    /// Advances virtual time by `seconds`, waking any due sleeps in chronological order.
    func advance(by seconds: TimeInterval) async {
        let target = now.addingTimeInterval(seconds)
        while true {
            await Task.yield()
            let due = pendingSleeps
                .filter { $0.deadline <= target }
                .sorted { $0.deadline < $1.deadline }
            guard let next = due.first else { break }

            now = next.deadline
            pendingSleeps.removeAll { $0.id == next.id }
            next.continuation.resume()
            await Task.yield()
        }
        now = target
        await Task.yield()
    }

    var pendingSleepCount: Int {
        pendingSleeps.count
    }
}

@MainActor
final class MockTabBridge: TabReloaderBridge {
    typealias TabKey = String

    var openTabs: Set<String> = ["tab-a", "tab-b", "tab-c"]
    var reloadCounts: [String: Int] = [:]

    func reloadTab(_ tab: String) async -> Bool {
        guard openTabs.contains(tab) else { return false }
        reloadCounts[tab, default: 0] += 1
        return true
    }

    func isTabOpen(_ tab: String) async -> Bool {
        openTabs.contains(tab)
    }

    func allOpenTabs() async -> Set<String> {
        openTabs
    }
}

@Suite("TabReloaderEngine & PopoverModel")
@MainActor
struct TabReloaderEngineTests {
    @Test("Independent per-tab timers fire on their own schedules without interfering")
    func independentPerTabTimers() async {
        let bridge = MockTabBridge()
        let clock = VirtualReloaderClock()
        let engine = TabReloaderEngine(bridge: bridge, clock: clock)

        engine.start(tab: "tab-a", interval: ReloadInterval(clamping: 10))
        engine.start(tab: "tab-b", interval: ReloadInterval(clamping: 30))
        await Task.yield()

        #expect(engine.activeTabCount == 2)
        #expect(engine.isReloading(tab: "tab-a"))
        #expect(engine.isReloading(tab: "tab-b"))
        #expect(!engine.isReloading(tab: "tab-c"))
        #expect(engine.otherActiveTabCount(excluding: "tab-a") == 1)
        #expect(engine.otherActiveTabCount(excluding: "tab-c") == 2)
        #expect(engine.otherActiveTabCount(excluding: nil) == 2)

        await clock.advance(by: 35)
        #expect(bridge.reloadCounts["tab-a"] == 3)
        #expect(bridge.reloadCounts["tab-b"] == 1)

        engine.stop(tab: "tab-a")
        await clock.advance(by: 30)
        #expect(bridge.reloadCounts["tab-a"] == 3)
        #expect(bridge.reloadCounts["tab-b"] == 2)

        engine.stopAll()
        #expect(engine.activeTabCount == 0)
    }

    @Test("Restarting a tab replaces its existing timer with zero duplicates")
    func restartReplacesWithoutDuplicate() async {
        let bridge = MockTabBridge()
        let clock = VirtualReloaderClock()
        let engine = TabReloaderEngine(bridge: bridge, clock: clock)

        engine.start(tab: "tab-a", interval: ReloadInterval(clamping: 5))
        await Task.yield()
        engine.start(tab: "tab-a", interval: ReloadInterval(clamping: 20))
        await Task.yield()

        #expect(engine.activeTabCount == 1)

        await clock.advance(by: 25)
        #expect(bridge.reloadCounts["tab-a"] == 1)
        #expect(engine.snapshot(for: "tab-a")?.interval.seconds == 20)

        engine.stopAll()
    }

    @Test("Long-running dashboard simulation runs 1,000 hourly cycles with zero drift or leaks")
    func longRunningDashboardStability() async {
        let bridge = MockTabBridge()
        let clock = VirtualReloaderClock()
        let engine = TabReloaderEngine(bridge: bridge, clock: clock)

        engine.start(tab: "tab-a", interval: .maximum) // 1 hour
        await Task.yield()

        // 1,000 hours (~41.6 days) of continuous hourly reloads
        await clock.advance(by: 1_000 * 3_600)

        #expect(bridge.reloadCounts["tab-a"] == 1_000)
        #expect(engine.snapshot(for: "tab-a")?.reloadCount == 1_000)
        #expect(engine.activeTabCount == 1)
        #expect(clock.pendingSleepCount == 1)

        engine.stopAll()
        await Task.yield()
        #expect(clock.pendingSleepCount == 0)
    }

    @Test("Closed tab is automatically detected and pruned on next tick")
    func closedTabAutoPrunesOnTick() async {
        let bridge = MockTabBridge()
        let clock = VirtualReloaderClock()
        let engine = TabReloaderEngine(bridge: bridge, clock: clock)

        var changeNotifications = 0
        engine.onActiveTabsChanged = { changeNotifications += 1 }

        engine.start(tab: "tab-a", interval: ReloadInterval(clamping: 10))
        await Task.yield()
        #expect(changeNotifications == 1)

        // Close tab before the timer fires
        bridge.openTabs.remove("tab-a")
        await clock.advance(by: 15)

        #expect(bridge.reloadCounts["tab-a", default: 0] == 0)
        #expect(!engine.isReloading(tab: "tab-a"))
        #expect(engine.activeTabCount == 0)
        #expect(changeNotifications == 2)
    }

    @Test("pruneClosedTabs removes closed tabs immediately while keeping open tabs")
    func explicitPruning() async {
        let bridge = MockTabBridge()
        let clock = VirtualReloaderClock()
        let engine = TabReloaderEngine(bridge: bridge, clock: clock)

        engine.start(tab: "tab-a", interval: ReloadInterval(clamping: 60))
        engine.start(tab: "tab-b", interval: ReloadInterval(clamping: 60))
        await Task.yield()

        bridge.openTabs.remove("tab-a")
        await engine.pruneClosedTabs()

        #expect(!engine.isReloading(tab: "tab-a"))
        #expect(engine.isReloading(tab: "tab-b"))
        #expect(engine.activeTabCount == 1)

        engine.stopAll()
    }

    @Test("TabReloadSnapshot progress handles 1-second intervals and past deadlines safely")
    func snapshotProgressMath() {
        let start = Date(timeIntervalSince1970: 1_000)
        let oneSecond = ReloadInterval.minimum
        let snapshot = TabReloadSnapshot(
            interval: oneSecond,
            startedAt: start,
            nextReloadDate: start.addingTimeInterval(1.0),
            reloadCount: 0
        )

        #expect(snapshot.remainingSeconds(at: start) == 1.0)
        #expect(snapshot.progress(at: start) == 0.0)

        let midpoint = start.addingTimeInterval(0.5)
        #expect(abs(snapshot.remainingSeconds(at: midpoint) - 0.5) < 0.0001)
        #expect(abs(snapshot.progress(at: midpoint) - 0.5) < 0.0001)

        let pastDeadline = start.addingTimeInterval(3.0)
        #expect(snapshot.remainingSeconds(at: pastDeadline) == 0.0)
        #expect(snapshot.progress(at: pastDeadline) == 1.0)
    }

    @Test("PopoverModel coordinates interval persistence, per-tab state, and stopAll")
    func popoverModelFlows() async {
        let bridge = MockTabBridge()
        let clock = VirtualReloaderClock()
        let engine = TabReloaderEngine(bridge: bridge, clock: clock)
        let preferences = InMemoryIntervalPreferences(initialInterval: .default)

        @MainActor
        final class TabSelectionBox {
            var current: String? = "tab-a"
        }
        let selection = TabSelectionBox()

        let model = PopoverModel(
            preferences: preferences,
            currentSnapshot: { selection.current.flatMap { engine.snapshot(for: $0) } },
            otherActiveCount: { engine.otherActiveTabCount(excluding: selection.current) },
            hasTargetTab: { selection.current != nil },
            onStart: { interval in
                if let tab = selection.current {
                    engine.start(tab: tab, interval: interval)
                }
            },
            onStop: {
                if let tab = selection.current {
                    engine.stop(tab: tab)
                }
            },
            onStopAll: {
                engine.stopAll()
            }
        )

        #expect(model.selectedInterval == .default)
        #expect(!model.isRunning)

        model.decrementInterval()
        #expect(model.selectedInterval.seconds == 59)
        #expect(preferences.loadDefaultInterval().seconds == 59)

        model.toggleStartStop()
        #expect(model.isRunning)
        #expect(model.activeSession?.interval.seconds == 59)
        #expect(model.otherActiveCount == 0)

        // Switch to Tab B: Tab B is idle, while Tab A appears in otherActiveCount.
        selection.current = "tab-b"
        model.sync()
        #expect(!model.isRunning)
        #expect(model.otherActiveCount == 1)

        model.incrementInterval() // 59s -> 1m
        #expect(model.selectedInterval.seconds == 60)
        model.toggleStartStop()
        #expect(model.isRunning)
        #expect(model.otherActiveCount == 1)

        // Stop All clears both tabs.
        model.stopAll()
        #expect(!model.isRunning)
        #expect(model.otherActiveCount == 0)
        #expect(engine.activeTabCount == 0)

        // Missing target tab ignores toggleStartStop safely.
        selection.current = nil
        model.sync()
        #expect(!model.hasTargetTab)
        model.toggleStartStop()
        #expect(!model.isRunning)
        #expect(engine.activeTabCount == 0)
    }

    @Test("PopoverModel automatically refreshes nextReloadDate and progress across reload cycles")
    func popoverModelRefreshesAfterReloadCycle() async {
        let bridge = MockTabBridge()
        let clock = VirtualReloaderClock()
        let engine = TabReloaderEngine(bridge: bridge, clock: clock)
        let preferences = InMemoryIntervalPreferences(initialInterval: ReloadInterval(clamping: 10))

        let model = PopoverModel(
            preferences: preferences,
            currentSnapshot: { engine.snapshot(for: "tab-a") },
            otherActiveCount: { engine.otherActiveTabCount(excluding: "tab-a") },
            hasTargetTab: { true },
            onStart: { interval in
                engine.start(tab: "tab-a", interval: interval)
            },
            onStop: {
                engine.stop(tab: "tab-a")
            },
            onStopAll: {
                engine.stopAll()
            }
        )

        var sessionUpdateCallbacks = 0
        var activeTabCallbacks = 0
        engine.onActiveTabsChanged = {
            activeTabCallbacks += 1
            model.sync()
        }
        engine.onSessionUpdated = {
            sessionUpdateCallbacks += 1
            model.sync()
        }

        // Start a 10-second reload timer while the popover stays open.
        model.toggleStartStop()
        await Task.yield()

        let firstDeadline = model.activeSession?.nextReloadDate
        #expect(firstDeadline == clock.now.addingTimeInterval(10))
        #expect(model.activeSession?.reloadCount == 0)
        #expect(activeTabCallbacks == 1)
        #expect(sessionUpdateCallbacks == 0)

        // Advance past the first reload into the middle of cycle 2 (t = 12s).
        await clock.advance(by: 12)
        #expect(bridge.reloadCounts["tab-a"] == 1)
        #expect(sessionUpdateCallbacks == 1)
        // Normal ticks should NOT trigger toolbar active-tab updates.
        #expect(activeTabCallbacks == 1)

        guard let secondSnapshot = model.activeSession else {
            Issue.record("Expected activeSession to remain present after first reload.")
            return
        }
        #expect(secondSnapshot.reloadCount == 1)
        #expect(secondSnapshot.nextReloadDate == firstDeadline?.addingTimeInterval(10))
        #expect(abs(secondSnapshot.remainingSeconds(at: clock.now) - 8.0) < 0.0001)
        #expect(abs(secondSnapshot.progress(at: clock.now) - 0.2) < 0.0001)

        // Advance past a second reload into cycle 3 (t = 25s).
        await clock.advance(by: 13)
        #expect(bridge.reloadCounts["tab-a"] == 2)
        #expect(sessionUpdateCallbacks == 2)
        #expect(model.activeSession?.reloadCount == 2)
        #expect(abs((model.activeSession?.remainingSeconds(at: clock.now) ?? -1) - 5.0) < 0.0001)
        #expect(abs((model.activeSession?.progress(at: clock.now) ?? -1) - 0.5) < 0.0001)

        engine.stopAll()
    }
}

//
//  TabReloaderEngine.swift
//  AutoReloadCore
//
//  SPDX-License-Identifier: MIT
//

import Foundation
import Observation
import OSLog

/// Abstracts browser tab operations so the reloader engine can run cleanly against
/// `SafariServices` in production and deterministic mocks in tests.
@MainActor
public protocol TabReloaderBridge: AnyObject {
    associatedtype TabKey: Hashable

    /// Reloads the active page of `tab`. Returns `true` if a reload was dispatched.
    func reloadTab(_ tab: TabKey) async -> Bool

    /// Returns `true` if `tab` still exists in an open browser window.
    func isTabOpen(_ tab: TabKey) async -> Bool

    /// Returns the set of all currently open tabs across all browser windows.
    func allOpenTabs() async -> Set<TabKey>
}

/// Clock abstraction for sleep-safe scheduling in production and deterministic time travel in tests.
@MainActor
public protocol ReloaderClock: AnyObject {
    var now: Date { get }
    func sleep(for duration: Duration) async throws
}

@MainActor
public final class SystemReloaderClock: ReloaderClock {
    public init() {}

    public var now: Date {
        Date.now
    }

    public func sleep(for duration: Duration) async throws {
        // Allow modest timer coalescing for longer intervals to be power-friendly
        // while keeping short countdown intervals crisp.
        let tolerance: Duration? = if duration <= .seconds(5) {
            .zero
        } else if duration <= .seconds(60) {
            .milliseconds(250)
        } else {
            .seconds(1)
        }
        try await Task.sleep(for: duration, tolerance: tolerance)
    }
}

/// Immutable snapshot of an active per-tab reload session for display in UI.
public struct TabReloadSnapshot: Equatable, Sendable {
    public let interval: ReloadInterval
    public let startedAt: Date
    public let nextReloadDate: Date
    public let reloadCount: Int

    public init(
        interval: ReloadInterval,
        startedAt: Date,
        nextReloadDate: Date,
        reloadCount: Int
    ) {
        self.interval = interval
        self.startedAt = startedAt
        self.nextReloadDate = nextReloadDate
        self.reloadCount = reloadCount
    }

    public func remainingSeconds(at date: Date) -> TimeInterval {
        max(0, nextReloadDate.timeIntervalSince(date))
    }

    /// Progress through the current interval in `0.0...1.0`. Safe even for 1-second intervals.
    public func progress(at date: Date) -> Double {
        let total = interval.timeInterval
        guard total > 0 else { return 0 }
        let remaining = remainingSeconds(at: date)
        let elapsed = total - remaining
        return min(max(elapsed / total, 0.0), 1.0)
    }
}

/// Manages independent per-tab repeating reload timers on `@MainActor`.
///
/// Design invariants for multi-week dashboard stability:
/// - All mutable state is isolated to `@MainActor` (zero data races).
/// - At most one active `Task` exists per `TabKey`.
/// - Next reload deadline is always computed fresh after each cycle (zero sleep/wake burst storms).
/// - Closed tabs are automatically detected and pruned so memory stays strictly bounded.
@MainActor
@Observable
public final class TabReloaderEngine<Bridge: TabReloaderBridge> {
    private final class Session {
        let id = UUID()
        let interval: ReloadInterval
        let startedAt: Date
        var nextReloadDate: Date
        var reloadCount: Int = 0
        var task: Task<Void, Never>?

        init(interval: ReloadInterval, startedAt: Date, nextReloadDate: Date) {
            self.interval = interval
            self.startedAt = startedAt
            self.nextReloadDate = nextReloadDate
        }

        func snapshot() -> TabReloadSnapshot {
            TabReloadSnapshot(
                interval: interval,
                startedAt: startedAt,
                nextReloadDate: nextReloadDate,
                reloadCount: reloadCount
            )
        }
    }

    private let bridge: Bridge
    private let clock: any ReloaderClock
    private let logger = Logger(subsystem: AutoReloadIdentifiers.appBundleIdentifier, category: "TabReloaderEngine")
    private var sessions: [Bridge.TabKey: Session] = [:]

    /// Monotonically incremented whenever sessions start, stop, tick, or prune so observers refresh reliably.
    public private(set) var stateRevision: Int = 0

    /// Optional callback invoked whenever the set of active reloading tabs changes.
    public var onActiveTabsChanged: (@MainActor () -> Void)?

    /// Optional callback invoked whenever an active session advances to a new reload cycle.
    public var onSessionUpdated: (@MainActor () -> Void)?

    public init(
        bridge: Bridge,
        clock: any ReloaderClock = SystemReloaderClock()
    ) {
        self.bridge = bridge
        self.clock = clock
    }

    public var activeTabCount: Int {
        sessions.count
    }

    public func isReloading(tab: Bridge.TabKey) -> Bool {
        sessions[tab] != nil
    }

    public func otherActiveTabCount(excluding tab: Bridge.TabKey?) -> Int {
        guard let tab else { return sessions.count }
        return sessions[tab] == nil ? sessions.count : max(0, sessions.count - 1)
    }

    public func snapshot(for tab: Bridge.TabKey) -> TabReloadSnapshot? {
        sessions[tab]?.snapshot()
    }

    @discardableResult
    public func start(tab: Bridge.TabKey, interval: ReloadInterval) -> TabReloadSnapshot {
        // Cancel and replace any existing session for this tab to prevent duplicate timers.
        if let existing = sessions.removeValue(forKey: tab) {
            existing.task?.cancel()
            existing.task = nil
        }

        let now = clock.now
        let session = Session(
            interval: interval,
            startedAt: now,
            nextReloadDate: now.addingTimeInterval(interval.timeInterval)
        )
        let sessionID = session.id
        sessions[tab] = session

        logger.info("Started per-tab reloader with \(interval.seconds, privacy: .public)s interval.")

        session.task = Task { [weak self] in
            await self?.runLoop(for: tab, sessionID: sessionID, interval: interval)
        }

        notifyActiveTabsChanged()
        return session.snapshot()
    }

    public func stop(tab: Bridge.TabKey) {
        guard let session = sessions.removeValue(forKey: tab) else { return }
        session.task?.cancel()
        session.task = nil
        logger.info("Stopped per-tab reloader.")
        notifyActiveTabsChanged()
    }

    public func stopAll() {
        guard !sessions.isEmpty else { return }
        let existingSessions = sessions.values
        sessions.removeAll()
        for session in existingSessions {
            session.task?.cancel()
            session.task = nil
        }
        logger.info("Stopped all \(existingSessions.count, privacy: .public) active reloaders.")
        notifyActiveTabsChanged()
    }

    /// Queries the browser for all currently open tabs and removes any stale sessions.
    public func pruneClosedTabs() async {
        guard !sessions.isEmpty else { return }
        let openTabs = await bridge.allOpenTabs()
        let closedTabs = sessions.keys.filter { !openTabs.contains($0) }
        guard !closedTabs.isEmpty else { return }

        for tab in closedTabs {
            if let removed = sessions.removeValue(forKey: tab) {
                removed.task?.cancel()
                removed.task = nil
            }
        }
        logger.info("Pruned \(closedTabs.count, privacy: .public) closed tab reloader(s).")
        notifyActiveTabsChanged()
    }

    private func runLoop(for tab: Bridge.TabKey, sessionID: UUID, interval: ReloadInterval) async {
        while !Task.isCancelled {
            guard let session = sessions[tab], session.id == sessionID else {
                return
            }

            do {
                try await clock.sleep(for: interval.duration)
            } catch {
                // Task cancelled while sleeping.
                return
            }

            guard !Task.isCancelled,
                  let currentSession = sessions[tab],
                  currentSession.id == sessionID
            else {
                return
            }

            let stillOpen = await bridge.isTabOpen(tab)
            guard !Task.isCancelled,
                  let verifiedSession = sessions[tab],
                  verifiedSession.id == sessionID
            else {
                return
            }

            guard stillOpen else {
                logger.info("Auto-stopping reloader because target tab is no longer open.")
                sessions.removeValue(forKey: tab)
                verifiedSession.task = nil
                notifyActiveTabsChanged()
                return
            }

            let reloaded = await bridge.reloadTab(tab)
            guard !Task.isCancelled,
                  let postReloadSession = sessions[tab],
                  postReloadSession.id == sessionID
            else {
                return
            }

            if reloaded {
                postReloadSession.reloadCount += 1
            }

            // Compute a fresh deadline after each cycle (no sleep/wake catch-up bursts)
            // and notify observers so an open popover immediately restarts its countdown.
            postReloadSession.nextReloadDate = clock.now.addingTimeInterval(interval.timeInterval)
            notifySessionUpdated()
        }
    }

    private func notifySessionUpdated() {
        stateRevision &+= 1
        onSessionUpdated?()
    }

    private func notifyActiveTabsChanged() {
        stateRevision &+= 1
        onActiveTabsChanged?()
    }
}

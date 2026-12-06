//
//  PopoverUITestHarnessView.swift
//  AutoReload
//
//  SPDX-License-Identifier: MIT
//

#if DEBUG
import AutoReloadCore
import Observation
import SwiftUI

/// In-memory multi-tab browser bridge used exclusively in DEBUG UI tests (`--ui-testing-popover`)
/// to verify the real `PopoverView` end-to-end with XCUIAutomation.
@MainActor
@Observable
final class UITestTabBridge: TabReloaderBridge {
    typealias TabKey = String

    var openTabs: Set<String> = ["Tab A", "Tab B"]
    var reloadCounts: [String: Int] = ["Tab A": 0, "Tab B": 0]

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

@MainActor
@Observable
final class PopoverUITestHarnessModel {
    let bridge = UITestTabBridge()
    let engine: TabReloaderEngine<UITestTabBridge>
    let preferences: InMemoryIntervalPreferences

    var selectedTab: String = "Tab A" {
        didSet {
            popoverModel.sync()
        }
    }

    @ObservationIgnored
    lazy var popoverModel: PopoverModel = PopoverModel(
        preferences: preferences,
        currentSnapshot: { [weak self] in
            guard let self else { return nil }
            return self.engine.snapshot(for: self.selectedTab)
        },
        otherActiveCount: { [weak self] in
            guard let self else { return 0 }
            return self.engine.otherActiveTabCount(excluding: self.selectedTab)
        },
        hasTargetTab: { [weak self] in
            guard let self else { return false }
            return self.bridge.openTabs.contains(self.selectedTab)
        },
        onStart: { [weak self] interval in
            guard let self else { return }
            self.engine.start(tab: self.selectedTab, interval: interval)
        },
        onStop: { [weak self] in
            guard let self else { return }
            self.engine.stop(tab: self.selectedTab)
        },
        onStopAll: { [weak self] in
            self?.engine.stopAll()
        }
    )

    init() {
        let initialInterval = Self.parseInitialInterval() ?? .default
        self.preferences = InMemoryIntervalPreferences(initialInterval: initialInterval)
        self.engine = TabReloaderEngine(bridge: bridge)
        self.engine.onActiveTabsChanged = { [weak self] in
            self?.popoverModel.sync()
        }
        self.engine.onSessionUpdated = { [weak self] in
            self?.popoverModel.sync()
        }
    }

    private static func parseInitialInterval() -> ReloadInterval? {
        let prefix = "--ui-testing-initial-seconds="
        guard let arg = CommandLine.arguments.first(where: { $0.hasPrefix(prefix) }),
              let seconds = Double(arg.dropFirst(prefix.count))
        else {
            return nil
        }
        return ReloadInterval(clamping: seconds)
    }
}

struct PopoverUITestHarnessView: View {
    @State private var harness = PopoverUITestHarnessModel()

    var body: some View {
        VStack {
            HStack {
                Button {
                    harness.selectedTab = "Tab A"
                } label: {
                    Text(verbatim: "Tab A")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("selectTabAButton")

                Button {
                    harness.selectedTab = "Tab B"
                } label: {
                    Text(verbatim: "Tab B")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("selectTabBButton")
            }

            Text(verbatim: "Active: \(harness.selectedTab)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("activeTabIndicator")

            PopoverView(model: harness.popoverModel)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))

            Text(verbatim: "A: \(harness.bridge.reloadCounts["Tab A", default: 0]) | B: \(harness.bridge.reloadCounts["Tab B", default: 0])")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("reloadCountsLabel")
        }
        .scenePadding()
        .frame(width: 260)
    }
}
#endif

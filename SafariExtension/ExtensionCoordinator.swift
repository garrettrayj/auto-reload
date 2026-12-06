//
//  ExtensionCoordinator.swift
//  SafariExtension
//
//  SPDX-License-Identifier: MIT
//

import AppKit
import AutoReloadCore
import OSLog
@preconcurrency import SafariServices

/// `@MainActor` coordinator owning the per-tab reloader engine, popover model, and toolbar icon state.
@MainActor
final class ExtensionCoordinator {
    static let shared = ExtensionCoordinator()

    let engine: TabReloaderEngine<SafariTabBridge>

    private let preferences: UserDefaultsIntervalPreferences
    private let logger = Logger(
        subsystem: AutoReloadIdentifiers.appBundleIdentifier,
        category: "ExtensionCoordinator"
    )

    private var currentWindow: SFSafariWindow?
    private var currentTab: SFSafariTab?
    private var isPopoverOpen = false
    private var lastPruneDate: Date = .distantPast

    private lazy var activeToolbarImage: NSImage? = {
        let bundle = Bundle(for: ExtensionCoordinator.self)
        return bundle.image(forResource: "ToolbarItemIconActive")
            ?? NSImage(named: "ToolbarItemIconActive.pdf")
    }()

    private lazy var inactiveToolbarImage: NSImage? = {
        let bundle = Bundle(for: ExtensionCoordinator.self)
        return bundle.image(forResource: "ToolbarItemIcon")
            ?? NSImage(named: "ToolbarItemIcon.pdf")
    }()

    lazy var popoverModel: PopoverModel = PopoverModel(
        preferences: preferences,
        currentSnapshot: { [weak self] in
            guard let self, let tab = self.currentTab else { return nil }
            return self.engine.snapshot(for: tab)
        },
        otherActiveCount: { [weak self] in
            guard let self else { return 0 }
            return self.engine.otherActiveTabCount(excluding: self.currentTab)
        },
        hasTargetTab: { [weak self] in
            self?.currentTab != nil
        },
        onStart: { [weak self] interval in
            guard let self, let tab = self.currentTab else { return }
            self.engine.start(tab: tab, interval: interval)
            self.updateToolbarIconForCurrentWindow()
        },
        onStop: { [weak self] in
            guard let self, let tab = self.currentTab else { return }
            self.engine.stop(tab: tab)
            self.updateToolbarIconForCurrentWindow()
        },
        onStopAll: { [weak self] in
            guard let self else { return }
            self.engine.stopAll()
            self.updateToolbarIconForCurrentWindow()
        }
    )

    private init() {
        let bridge = SafariTabBridge()
        let preferences = UserDefaultsIntervalPreferences()
        let engine = TabReloaderEngine(bridge: bridge)

        self.preferences = preferences
        self.engine = engine

        engine.onActiveTabsChanged = { [weak self] in
            guard let self else { return }
            if self.isPopoverOpen {
                self.popoverModel.sync()
                SafariExtensionViewController.shared.updatePreferredContentSize()
            }
            SFSafariApplication.setToolbarItemsNeedUpdate()
        }

        engine.onSessionUpdated = { [weak self] in
            guard let self, self.isPopoverOpen else { return }
            self.popoverModel.sync()
        }
    }

    func handleToolbarValidation(in window: SFSafariWindow) async {
        // Opportunistically prune closed tabs at most once every 15 seconds on validation bursts.
        let now = Date.now
        if engine.activeTabCount > 0, now.timeIntervalSince(lastPruneDate) >= 15 {
            lastPruneDate = now
            await engine.pruneClosedTabs()
        }

        await updateToolbarIcon(in: window)
    }

    func preparePopover(for window: SFSafariWindow) async {
        isPopoverOpen = true
        currentWindow = window

        if engine.activeTabCount > 0 {
            await engine.pruneClosedTabs()
        }

        currentTab = await window.activeTab()
        popoverModel.sync()
        SafariExtensionViewController.shared.updatePreferredContentSize()
        await updateToolbarIcon(in: window)
    }

    func popoverDidClose(in window: SFSafariWindow) {
        if currentWindow == window {
            isPopoverOpen = false
        }
    }

    func updateToolbarIcon(in window: SFSafariWindow) async {
        let activeTab = await window.activeTab()
        let isReloading = activeTab.map { engine.isReloading(tab: $0) } ?? false
        guard let toolbarItem = await window.toolbarItem() else { return }

        if isReloading {
            toolbarItem.setImage(activeToolbarImage)
        } else {
            toolbarItem.setImage(inactiveToolbarImage)
        }
    }

    private func updateToolbarIconForCurrentWindow() {
        guard let window = currentWindow else { return }
        Task { @MainActor in
            await updateToolbarIcon(in: window)
        }
    }
}

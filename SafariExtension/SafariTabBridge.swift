//
//  SafariTabBridge.swift
//  SafariExtension
//
//  SPDX-License-Identifier: MIT
//

import AutoReloadCore
import OSLog
@preconcurrency import SafariServices

/// Production `TabReloaderBridge` backed by SafariServices' `SFSafariTab` and `SFSafariApplication`.
@MainActor
final class SafariTabBridge: TabReloaderBridge {
    typealias TabKey = SFSafariTab

    private let logger = Logger(
        subsystem: AutoReloadIdentifiers.appBundleIdentifier,
        category: "SafariTabBridge"
    )

    func reloadTab(_ tab: SFSafariTab) async -> Bool {
        // Always fetch the active page fresh so navigations or WebContent restarts never use a stale proxy.
        guard let page = await tab.activePage() else {
            logger.debug("Skipping reload because tab has no active page.")
            return false
        }
        page.reload()
        return true
    }

    func isTabOpen(_ tab: SFSafariTab) async -> Bool {
        // Fast path: check the tab's current containing window.
        if let window = await tab.containingWindow() {
            let tabs = await window.allTabs()
            if tabs.contains(tab) {
                return true
            }
        }

        // Fallback: scan all open windows in case the tab moved windows between calls.
        let allTabs = await allOpenTabs()
        return allTabs.contains(tab)
    }

    func allOpenTabs() async -> Set<SFSafariTab> {
        let windows = await SFSafariApplication.allWindows()
        var openTabs = Set<SFSafariTab>()
        for window in windows {
            let tabs = await window.allTabs()
            openTabs.formUnion(tabs)
        }
        return openTabs
    }
}

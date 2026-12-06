//
//  ExtensionStatusMonitor.swift
//  AutoReload
//
//  SPDX-License-Identifier: MIT
//

import AppKit
import AutoReloadCore
import Observation
import OSLog
import SafariServices

enum ExtensionActivationState: Equatable {
    case checking
    case enabled
    case disabled
    case unavailable
}

/// Observes whether the Auto Reload Safari App Extension is currently enabled in Safari.
@MainActor
@Observable
final class ExtensionStatusMonitor {
    private(set) var state: ExtensionActivationState = .checking
    private(set) var settingsErrorMessage: String?

    private let isLive: Bool
    private let logger = Logger(
        subsystem: AutoReloadIdentifiers.appBundleIdentifier,
        category: "ExtensionStatusMonitor"
    )

    init(initialState: ExtensionActivationState = .checking, isLive: Bool = true) {
        self.state = initialState
        self.isLive = isLive
    }

    func monitorStatus() async {
        guard isLive else { return }

        await refreshStatus()
        for await _ in NotificationCenter.default.notifications(
            named: NSApplication.didBecomeActiveNotification
        ) {
            await refreshStatus()
        }
    }

    func refreshStatus() async {
        guard isLive else { return }

        do {
            let extensionState = try await SFSafariExtensionManager.stateOfSafariExtension(
                withIdentifier: AutoReloadIdentifiers.safariExtensionBundleIdentifier
            )
            state = extensionState.isEnabled ? .enabled : .disabled
        } catch {
            logger.error("Failed to query Safari extension state: \(error.localizedDescription, privacy: .public)")
            state = .unavailable
        }
    }

    func openSafariExtensionSettings() async {
        guard isLive else { return }

        settingsErrorMessage = nil
        do {
            try await SFSafariApplication.showPreferencesForExtension(
                withIdentifier: AutoReloadIdentifiers.safariExtensionBundleIdentifier
            )
        } catch {
            logger.error("Failed to open Safari Extensions Settings: \(error.localizedDescription, privacy: .public)")
            settingsErrorMessage = String(
                localized: "Enable in Safari → Settings → Extensions",
                comment: "Error message shown below the Open Safari Settings button when Safari's Extensions settings cannot be opened automatically."
            )
        }
    }
}

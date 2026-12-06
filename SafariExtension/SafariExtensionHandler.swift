//
//  SafariExtensionHandler.swift
//  SafariExtension
//
//  SPDX-License-Identifier: MIT
//

@preconcurrency import SafariServices

/// Principal class for the Auto Reload Safari App Extension.
/// Safely bridges Safari's XPC callbacks onto `@MainActor`.
final class SafariExtensionHandler: SFSafariExtensionHandler {
    override func validateToolbarItem(
        in window: SFSafariWindow,
        validationHandler: @escaping (Bool, String) -> Void
    ) {
        validationHandler(true, "")
        Task { @MainActor in
            await ExtensionCoordinator.shared.handleToolbarValidation(in: window)
        }
    }

    override func popoverWillShow(in window: SFSafariWindow) {
        Task { @MainActor in
            await ExtensionCoordinator.shared.preparePopover(for: window)
        }
    }

    override func popoverDidClose(in window: SFSafariWindow) {
        Task { @MainActor in
            ExtensionCoordinator.shared.popoverDidClose(in: window)
        }
    }

    override func popoverViewController() -> SFSafariExtensionViewController {
        MainActor.assumeIsolated {
            SafariExtensionViewController.shared
        }
    }
}

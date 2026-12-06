//
//  AutoReloadCore.swift
//  AutoReloadCore
//
//  SPDX-License-Identifier: MIT
//

import Foundation

public enum AutoReloadIdentifiers {
    public static let appBundleIdentifier = "net.devsci.autoreload"
    public static let safariExtensionBundleIdentifier = "net.devsci.autoreload.safariextension"
    public static let githubURL = URL(string: "https://github.com/garrettrayj/auto-reload")!
    public static let uiTestingPopoverArgument = "--ui-testing-popover"
}

private final class AutoReloadCoreBundleToken {}

extension Bundle {
    /// The `AutoReloadCore` framework bundle used for resolving shared UI localizations
    /// regardless of whether the host process is the Mac app or the Safari extension.
    static let autoReloadCore = Bundle(for: AutoReloadCoreBundleToken.self)
}

//
//  AutoReloadApp.swift
//  AutoReload
//
//  SPDX-License-Identifier: MIT
//

import AppKit
import AutoReloadCore
import SwiftUI

final class AppLifecycleDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct AutoReloadApp: App {
    @NSApplicationDelegateAdaptor(AppLifecycleDelegate.self) private var appDelegate

    private var isPopoverUITestMode: Bool {
        #if DEBUG
        CommandLine.arguments.contains(AutoReloadIdentifiers.uiTestingPopoverArgument)
        #else
        false
        #endif
    }

    var body: some Scene {
        Window(
            Text("Auto Reload", comment: "Main application window title and application name."),
            id: "main"
        ) {
            #if DEBUG
            if isPopoverUITestMode {
                PopoverUITestHarnessView()
            } else {
                OnboardingView()
            }
            #else
            OnboardingView()
            #endif
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

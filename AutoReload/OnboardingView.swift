//
//  OnboardingView.swift
//  AutoReload
//
//  SPDX-License-Identifier: MIT
//

import AppKit
import AutoReloadCore
import SwiftUI

struct OnboardingView: View {
    @State private var statusMonitor: ExtensionStatusMonitor

    init(statusMonitor: ExtensionStatusMonitor = ExtensionStatusMonitor()) {
        self._statusMonitor = State(initialValue: statusMonitor)
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "3.0"
    }

    var body: some View {
        VStack(spacing: 16) {
            if let icon = NSImage(named: NSImage.applicationIconName) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 68, height: 68)
                    .accessibilityHidden(true)
            }
            
            Text(
                "Auto Reload",
                comment: "Application name displayed as the main heading in the onboarding window."
            )
            .font(.largeTitle.weight(.semibold))
            .accessibilityIdentifier("appTitleLabel")
            
            Text(
                "Automatically reload Safari tabs with recurring timers.",
                comment: "Tagline under the application title in the onboarding window explaining what Auto Reload does."
            )
            .font(.body)
            .foregroundStyle(.secondary)

            statusBadge
            
            openSettingsButton

            if let errorMessage = statusMonitor.settingsErrorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 240)
            }
            
            Divider()
            
            Label {
                Text(
                    "No JavaScript · No website permissions · macOS Native",
                    comment: "Privacy and technical summary shown in the bottom-left footer of the onboarding window."
                )
            } icon: {
                Image(systemName: "lock.shield")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("privacyCaption")
            
            Link(destination: AutoReloadIdentifiers.githubURL) {
                Label {
                    Text(
                        "Open Source on GitHub",
                        comment: "Link title shown in the bottom-right footer of the onboarding window pointing to the project's GitHub repository."
                    )
                } icon: {
                    Image(systemName: "arrow.up.right.square")
                }
                .font(.caption)
            }
            .accessibilityIdentifier("githubLink")
        }
        .scenePadding()
        .frame(width: 400, height: 360)
        .task {
            await statusMonitor.monitorStatus()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboardingView")
    }

    // MARK: - Header

    private var statusBadge: some View {
        HStack(spacing: 6) {
            switch statusMonitor.state {
            case .checking:
                ProgressView()
                    .controlSize(.mini)
                Text(
                    "Checking extension status…",
                    comment: "Status label in the onboarding window while querying whether the Safari extension is enabled."
                )
                .foregroundStyle(.secondary)
            case .enabled:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(
                    "Enabled in Safari",
                    comment: "Status label in the onboarding window indicating that the Safari extension is enabled."
                )
                .foregroundStyle(.primary)
            case .disabled:
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
                Text(
                    "Not yet enabled in Safari",
                    comment: "Status label in the onboarding window indicating that the Safari extension is currently disabled."
                )
                .foregroundStyle(.primary)
            case .unavailable:
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(.secondary)
                Text(
                    "Enable in Safari → Settings → Extensions",
                    comment: "Fallback status label in the onboarding window when the extension's enabled state cannot be checked. Refers to Safari's Settings > Extensions menu path."
                )
                .foregroundStyle(.secondary)
            }
        }
        .font(.callout.weight(.medium))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("extensionStatusBadge")
    }

    @ViewBuilder
    private var openSettingsButton: some View {
        let button = Button {
            Task {
                await statusMonitor.openSafariExtensionSettings()
            }
        } label: {
            Label {
                Text(
                    "Open Safari Settings…",
                    comment: "Primary button title in the onboarding window that opens Safari's Extensions settings."
                )
            } icon: {
                Image(systemName: "safari")
            }
        }
        .controlSize(.large)
        .accessibilityIdentifier("openSafariSettingsButton")

        if #available(macOS 26, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.borderedProminent)
        }
    }
}

#Preview("Enabled") {
    OnboardingView(statusMonitor: ExtensionStatusMonitor(initialState: .enabled, isLive: false))
}

#Preview("Disabled") {
    OnboardingView(statusMonitor: ExtensionStatusMonitor(initialState: .disabled, isLive: false))
}

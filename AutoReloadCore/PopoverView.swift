//
//  PopoverView.swift
//  AutoReloadCore
//
//  SPDX-License-Identifier: MIT
//

import SwiftUI

/// SwiftUI popover interface for per-tab Auto Reload control.
public struct PopoverView: View {
    @Environment(\.locale) private var locale
    @Bindable private var model: PopoverModel

    public init(model: PopoverModel) {
        self.model = model
    }

    public var body: some View {
        VStack {
            if let session = model.activeSession {
                runningContent(session: session)
            } else {
                configContent
            }

            startStopButton

            if model.otherActiveCount > 0 {
                otherTabsFooter
            }
        }
        .padding()
        .frame(width: 160)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("autoReloadPopover")
    }

    // MARK: - Config Mode

    private var configContent: some View {
        VStack(spacing: 8) {
            HStack {
                stepButton(
                    systemImage: "minus.circle.fill",
                    label: Text(
                        "Decrease Interval",
                        bundle: .autoReloadCore,
                        comment: "VoiceOver accessibility label for the minus button that shortens the reload interval."
                    ),
                    identifier: "decreaseIntervalButton",
                    isEnabled: model.selectedInterval.canDecrement,
                    action: model.decrementInterval
                )
                Spacer()
                CircularDialView(
                    interval: model.selectedInterval,
                    onSelectFraction: model.setDialFraction,
                    onIncrement: model.incrementInterval,
                    onDecrement: model.decrementInterval
                )
                Spacer()
                stepButton(
                    systemImage: "plus.circle.fill",
                    label: Text(
                        "Increase Interval",
                        bundle: .autoReloadCore,
                        comment: "VoiceOver accessibility label for the plus button that lengthens the reload interval."
                    ),
                    identifier: "increaseIntervalButton",
                    isEnabled: model.selectedInterval.canIncrement,
                    action: model.incrementInterval
                )
            }

            VStack {
                Text(
                    "Reload every",
                    bundle: .autoReloadCore,
                    comment: "Caption shown above the configured reload interval in the Safari extension popover when the timer is stopped."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("statusLabel")

                Text(model.selectedInterval.duration, format: ReloadIntervalFormatter.compactUnitsStyle)
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .contentTransition(.numericText())
                    .accessibilityLabel(
                        ReloadIntervalFormatter.accessibilityDescription(
                            for: model.selectedInterval,
                            locale: locale
                        )
                    )
                    .accessibilityIdentifier("intervalLabel")
            }
        }
    }

    // MARK: - Running Mode

    private func runningContent(session: TabReloadSnapshot) -> some View {
        TimelineView(.animation(minimumInterval: 0.1)) { context in
            let remaining = session.remainingSeconds(at: context.date)
            let progress = session.progress(at: context.date)

            VStack(spacing: 8) {
                CountdownRingView(progress: progress).id(session.nextReloadDate)

                VStack {
                    Text(
                        "Reloading in",
                        bundle: .autoReloadCore,
                        comment: "Caption shown above the live countdown in the Safari extension popover while the current tab is reloading."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("statusLabel")

                    Text(
                        ReloadIntervalFormatter.countdownDuration(remainingSeconds: remaining),
                        format: ReloadIntervalFormatter.compactUnitsStyle
                    )
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .accessibilityLabel(
                        ReloadIntervalFormatter.accessibilityCountdownDescription(
                            remainingSeconds: remaining,
                            locale: locale
                        )
                    )
                    .accessibilityIdentifier("countdownLabel")
                }
            }
        }
    }

    // MARK: - Controls

    private func stepButton(
        systemImage: String,
        label: Text,
        identifier: String,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(isEnabled ? Color.secondary : Color.secondary.opacity(0.35))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private var startStopButton: some View {
        let button = Button {
            model.toggleStartStop()
        } label: {
            Label {
                if model.isRunning {
                    Text(
                        "Stop",
                        bundle: .autoReloadCore,
                        comment: "Primary button title in the Safari extension popover to stop automatically reloading the current tab."
                    )
                } else {
                    Text(
                        "Start",
                        bundle: .autoReloadCore,
                        comment: "Primary button title in the Safari extension popover to start automatically reloading the current tab."
                    )
                }
            } icon: {
                Image(systemName: model.isRunning ? "stop.fill" : "play.fill")
            }
            .frame(maxWidth: .infinity)
        }
        .disabled(!model.hasTargetTab)
        .keyboardShortcut(.return, modifiers: [])
        .accessibilityIdentifier("startStopButton")

        if #available(macOS 26, *) {
            if model.isRunning {
                button.buttonStyle(.glass).tint(.red)
            } else {
                button.buttonStyle(.glassProminent)
            }
        } else {
            if model.isRunning {
                button.buttonStyle(.bordered).tint(.red)
            } else {
                button.buttonStyle(.borderedProminent)
            }
        }
    }

    private var otherTabsFooter: some View {
        VStack(spacing: 8) {
            Divider()
            HStack {
                Text(
                    "^[\(model.otherActiveCount) other tab](inflect: true)",
                    bundle: .autoReloadCore,
                    comment: "Footer label in the Safari extension popover showing how many other Safari tabs have active reload timers. %lld is the count of other active tabs."
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("otherTabsLabel")

                Spacer()

                Button {
                    model.stopAll()
                } label: {
                    Text(
                        "Stop All",
                        bundle: .autoReloadCore,
                        comment: "Footer button title in the Safari extension popover to stop all active reload timers across every Safari tab."
                    )
                }
                .buttonStyle(.borderless)
                .font(.caption2.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .accessibilityIdentifier("stopAllButton")
            }
        }
    }
}

// MARK: - Previews

#Preview("Config — 1m") {
    let model = PopoverModel(
        preferences: InMemoryIntervalPreferences(initialInterval: .default),
        currentSnapshot: { nil },
        otherActiveCount: { 0 },
        hasTargetTab: { true },
        onStart: { _ in },
        onStop: {},
        onStopAll: {}
    )
    PopoverView(model: model)
}

#Preview("Running — 45s with Other Tabs") {
    let now = Date.now
    let snapshot = TabReloadSnapshot(
        interval: ReloadInterval(clamping: 45),
        startedAt: now.addingTimeInterval(-18),
        nextReloadDate: now.addingTimeInterval(27),
        reloadCount: 4
    )
    let model = PopoverModel(
        preferences: InMemoryIntervalPreferences(initialInterval: ReloadInterval(clamping: 45)),
        currentSnapshot: { snapshot },
        otherActiveCount: { 2 },
        hasTargetTab: { true },
        onStart: { _ in },
        onStop: {},
        onStopAll: {}
    )
    PopoverView(model: model)
}

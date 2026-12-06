//
//  CircularDialView.swift
//  AutoReloadCore
//
//  SPDX-License-Identifier: MIT
//

import SwiftUI

/// Interactive circular dial for picking a reload interval (1s–59s on the right half, 1m–1h on the left half).
public struct CircularDialView: View {
    public let interval: ReloadInterval
    public let onSelectFraction: (Double) -> Void
    public let onIncrement: () -> Void
    public let onDecrement: () -> Void

    @Environment(\.locale) private var locale
    @State private var lastDragFraction: Double?

    private let diameter: CGFloat = 64
    private let ringWidth: CGFloat = 8
    private let indicatorDiameter: CGFloat = 12

    public init(
        interval: ReloadInterval,
        onSelectFraction: @escaping (Double) -> Void,
        onIncrement: @escaping () -> Void,
        onDecrement: @escaping () -> Void
    ) {
        self.interval = interval
        self.onSelectFraction = onSelectFraction
        self.onIncrement = onIncrement
        self.onDecrement = onDecrement
    }

    public var body: some View {
        let fraction = interval.dialFraction
        let angle = Angle.degrees(fraction * 360.0 - 90.0)
        let knobRadius = (diameter - ringWidth) / 2.0
        let knobOffset = CGSize(
            width: cos(angle.radians) * knobRadius,
            height: sin(angle.radians) * knobRadius
        )

        ZStack {
            Circle().fill(.quinary)
            
            // Track ring
            Circle()
                .inset(by: ringWidth / 2.0)
                .stroke(.quaternary, lineWidth: ringWidth)

            // Active arc
            Circle()
                .inset(by: ringWidth / 2.0)
                .trim(from: 0, to: max(0.015, fraction))
                .stroke(
                    Color.accentColor,
                    style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            // Subtle 6 o'clock tick marking the 59s / 1m boundary
            Capsule()
                .fill(.secondary.opacity(0.45))
                .frame(width: 1.5, height: 4)
                .offset(y: (diameter / 2.0) - ringWidth - 4)

            // Center icon
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.secondary)

            // Draggable dial indicator knob
            Circle()
                .fill(.background)
                .overlay {
                    Circle().strokeBorder(Color.accentColor, lineWidth: 2)
                }
                .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                .frame(width: indicatorDiameter, height: indicatorDiameter)
                .offset(knobOffset)
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let raw = Self.fraction(for: value.location, in: CGSize(width: diameter, height: diameter))
                    let clamped = Self.clampWrapAround(raw: raw, previous: lastDragFraction ?? fraction)
                    lastDragFraction = clamped
                    onSelectFraction(clamped)
                }
                .onEnded { _ in
                    lastDragFraction = nil
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(
                "Reload Interval",
                bundle: .autoReloadCore,
                comment: "VoiceOver accessibility label for the circular dial used to choose the reload interval."
            )
        )
        .accessibilityValue(ReloadIntervalFormatter.accessibilityDescription(for: interval, locale: locale))
        .accessibilityIdentifier("intervalDial")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onIncrement()
            case .decrement:
                onDecrement()
            @unknown default:
                break
            }
        }
    }

    /// Converts a point in the dial's coordinate space to a clockwise fraction in `0.0...1.0`,
    /// starting at 12 o'clock.
    nonisolated static func fraction(for point: CGPoint, in size: CGSize) -> Double {
        let dx = point.x - size.width / 2.0
        let dy = point.y - size.height / 2.0
        var radians = atan2(dy, dx) + (.pi / 2.0)
        if radians < 0 {
            radians += 2.0 * .pi
        }
        return min(max(radians / (2.0 * .pi), 0.0), 1.0)
    }

    /// Prevents accidental full-circle jumps across the 12 o'clock seam while dragging.
    nonisolated static func clampWrapAround(raw: Double, previous: Double) -> Double {
        if previous > 0.85 && raw < 0.15 {
            return 1.0
        }
        if previous < 0.15 && raw > 0.85 {
            return 0.0
        }
        return raw
    }
}

/// Live circular countdown ring shown in the exact same centerpiece geometry while reloading.
public struct CountdownRingView: View {
    public let progress: Double

    @Environment(\.locale) private var locale

    private let diameter: CGFloat = 64
    private let ringWidth: CGFloat = 8

    public init(progress: Double) {
        self.progress = min(max(progress, 0.0), 1.0)
    }

    public var body: some View {
        ZStack {
            Circle().fill(.tint.quinary)

            Circle()
                .inset(by: ringWidth / 2.0)
                .stroke(.tint.quaternary, lineWidth: ringWidth)

            Circle()
                .inset(by: ringWidth / 2.0)
                .trim(from: 0, to: progress)
                .stroke(
                    .tint,
                    style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.1), value: progress)

            Image(systemName: "arrow.clockwise")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.tint)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(
                "Reload progress",
                bundle: .autoReloadCore,
                comment: "VoiceOver accessibility label for the circular countdown ring shown while a tab reload timer is active."
            )
        )
        .accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0)).locale(locale)))
        .accessibilityIdentifier("countdownRing")
    }
}

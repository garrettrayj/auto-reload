//
//  ReloadInterval.swift
//  AutoReloadCore
//
//  SPDX-License-Identifier: MIT
//

import Foundation

/// A validated reload interval on a 119-stop scale:
/// - Stops `0...58`: `1s...59s` in 1-second increments (~50% of the dial)
/// - Stops `59...118`: `1m...60m` in 1-minute increments (~50% of the dial)
public struct ReloadInterval: Hashable, Comparable, Codable, Sendable {
    public static let minimumSeconds = 1
    public static let maximumSeconds = 3_600
    public static let defaultSeconds = 60

    public static let maxStopIndex = 118
    public static let minimum = ReloadInterval(stopIndex: 0)
    public static let maximum = ReloadInterval(stopIndex: maxStopIndex)
    public static let `default` = ReloadInterval(stopIndex: 59)

    /// Total duration in whole seconds (`1...3600`).
    public let seconds: Int

    /// Discrete position on the 119-stop dial (`0...118`).
    public let stopIndex: Int

    public init(stopIndex: Int) {
        let clampedIndex = min(max(stopIndex, 0), Self.maxStopIndex)
        self.stopIndex = clampedIndex
        if clampedIndex < 59 {
            self.seconds = clampedIndex + 1
        } else {
            self.seconds = (clampedIndex - 58) * 60
        }
    }

    /// Clamps and snaps an arbitrary number of seconds onto the nearest valid stop.
    public init(clamping seconds: Double) {
        guard seconds.isFinite else {
            self = .default
            return
        }

        let clamped = min(max(seconds, Double(Self.minimumSeconds)), Double(Self.maximumSeconds))
        if clamped < 59.5 {
            let wholeSeconds = max(Self.minimumSeconds, Int(clamped.rounded()))
            self.init(stopIndex: wholeSeconds - 1)
        } else {
            let wholeMinutes = min(max(Int((clamped / 60.0).rounded()), 1), 60)
            self.init(stopIndex: 58 + wholeMinutes)
        }
    }

    /// Restores a stored preference value, falling back to `.default` for non-positive or invalid values.
    public static func fromStoredValue(_ seconds: Double) -> ReloadInterval {
        guard seconds.isFinite, seconds > 0 else {
            return .default
        }
        return ReloadInterval(clamping: seconds)
    }

    /// Creates an interval from a normalized dial position in `0.0...1.0`.
    public init(dialFraction: Double) {
        guard dialFraction.isFinite else {
            self = .default
            return
        }
        let clamped = min(max(dialFraction, 0.0), 1.0)
        let index = Int((clamped * Double(Self.maxStopIndex)).rounded())
        self.init(stopIndex: index)
    }

    /// Normalized position on the circular dial (`0.0...1.0`).
    public var dialFraction: Double {
        Double(stopIndex) / Double(Self.maxStopIndex)
    }

    public var timeInterval: TimeInterval {
        TimeInterval(seconds)
    }

    public var duration: Duration {
        .seconds(seconds)
    }

    public var canIncrement: Bool {
        stopIndex < Self.maxStopIndex
    }

    public var canDecrement: Bool {
        stopIndex > 0
    }

    public func incremented() -> ReloadInterval {
        ReloadInterval(stopIndex: stopIndex + 1)
    }

    public func decremented() -> ReloadInterval {
        ReloadInterval(stopIndex: stopIndex - 1)
    }

    public static func < (lhs: ReloadInterval, rhs: ReloadInterval) -> Bool {
        lhs.seconds < rhs.seconds
    }

    public static let allStops: [ReloadInterval] = (0...maxStopIndex).map {
        ReloadInterval(stopIndex: $0)
    }
}

/// Pure, thread-safe, locale-aware formatting utilities backed by `Duration.UnitsFormatStyle`.
public enum ReloadIntervalFormatter {
    /// Compact locale-aware duration style (e.g. `"5s"`, `"1m"`, `"1m 30s"`, `"1h"` in `en_US`).
    public static let compactUnitsStyle: Duration.UnitsFormatStyle = .units(
        allowed: [.hours, .minutes, .seconds],
        width: .narrow
    )

    /// Full-width locale-aware duration style for VoiceOver (e.g. `"5 seconds"`, `"1 minute"`, `"1 hour"` in `en_US`).
    public static let accessibilityUnitsStyle: Duration.UnitsFormatStyle = .units(
        allowed: [.hours, .minutes, .seconds],
        width: .wide
    )

    /// Converts remaining seconds into a whole-second `Duration`, rounding up so a running
    /// countdown never displays `0s` while time remains and clamping invalid/negative values to `.zero`.
    public static func countdownDuration(remainingSeconds: TimeInterval) -> Duration {
        guard remainingSeconds.isFinite, remainingSeconds > 0 else {
            return .zero
        }
        return .seconds(max(0, Int(ceil(remainingSeconds))))
    }

    /// Formats a configured interval compactly using `Duration` (e.g. `"5s"`, `"1m"`, `"15m"`, `"1h"`).
    public static func formatInterval(
        _ interval: ReloadInterval,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        interval.duration.formatted(compactUnitsStyle.locale(locale))
    }

    /// Formats a remaining countdown duration safely using `Duration` (never negative or `"?"`).
    public static func formatCountdown(
        remainingSeconds: TimeInterval,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        countdownDuration(remainingSeconds: remainingSeconds)
            .formatted(compactUnitsStyle.locale(locale))
    }

    /// VoiceOver-friendly interval description using `Duration` (e.g. `"1 minute"`, `"45 seconds"`, `"1 hour"`).
    public static func accessibilityDescription(
        for interval: ReloadInterval,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        interval.duration.formatted(accessibilityUnitsStyle.locale(locale))
    }

    /// VoiceOver-friendly countdown description using `Duration` (e.g. `"1 minute, 30 seconds"`).
    public static func accessibilityCountdownDescription(
        remainingSeconds: TimeInterval,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        countdownDuration(remainingSeconds: remainingSeconds)
            .formatted(accessibilityUnitsStyle.locale(locale))
    }
}

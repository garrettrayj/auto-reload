//
//  AutoReloadCoreTests.swift
//  AutoReloadCoreTests
//
//  SPDX-License-Identifier: MIT
//

import CoreGraphics
import Foundation
import Testing
@testable import AutoReloadCore

@Suite("ReloadInterval & Formatting")
struct ReloadIntervalTests {
    @Test("119-stop scale covers 1s–59s and 1m–60m strictly monotonically")
    func scaleInvariants() {
        let stops = ReloadInterval.allStops
        #expect(stops.count == 119)
        #expect(stops.first == ReloadInterval.minimum)
        #expect(stops.first?.seconds == 1)
        #expect(stops[58].seconds == 59)
        #expect(stops[59].seconds == 60)
        #expect(stops[59] == ReloadInterval.default)
        #expect(stops[60].seconds == 120)
        #expect(stops.last == ReloadInterval.maximum)
        #expect(stops.last?.seconds == 3_600)

        for i in 1..<stops.count {
            #expect(stops[i] > stops[i - 1])
            #expect(stops[i].stopIndex == i)
        }
    }

    @Test("Incrementing and decrementing traverses every stop without regressions")
    func stepTraversal() {
        var current = ReloadInterval.minimum
        #expect(!current.canDecrement)
        #expect(current.decremented() == .minimum)

        for expectedIndex in 1...ReloadInterval.maxStopIndex {
            #expect(current.canIncrement)
            let next = current.incremented()
            #expect(next.stopIndex == expectedIndex)
            #expect(next > current)
            current = next
        }

        #expect(current == .maximum)
        #expect(!current.canIncrement)
        #expect(current.incremented() == .maximum)

        for expectedIndex in stride(from: ReloadInterval.maxStopIndex - 1, through: 0, by: -1) {
            #expect(current.canDecrement)
            let previous = current.decremented()
            #expect(previous.stopIndex == expectedIndex)
            #expect(previous < current)
            current = previous
        }

        #expect(current == .minimum)
    }

    @Test("Minute-to-second boundary steps cleanly between 2m, 1m, and 59s")
    func minuteSecondBoundary() {
        let twoMinutes = ReloadInterval(clamping: 120)
        let oneMinute = twoMinutes.decremented()
        let fiftyNineSeconds = oneMinute.decremented()

        #expect(oneMinute.seconds == 60)
        #expect(fiftyNineSeconds.seconds == 59)
        #expect(fiftyNineSeconds.incremented().seconds == 60)
        #expect(oneMinute.incremented().seconds == 120)
    }

    @Test("Clamping and snapping handles out-of-range, unrounded, and non-finite inputs")
    func clampingAndSnapping() {
        #expect(ReloadInterval(clamping: -100).seconds == 1)
        #expect(ReloadInterval(clamping: 0).seconds == 1)
        #expect(ReloadInterval(clamping: 0.2).seconds == 1)
        #expect(ReloadInterval(clamping: 14.7).seconds == 15)
        #expect(ReloadInterval(clamping: 59.4).seconds == 59)
        #expect(ReloadInterval(clamping: 59.6).seconds == 60)
        #expect(ReloadInterval(clamping: 61).seconds == 60)
        #expect(ReloadInterval(clamping: 89).seconds == 60)
        #expect(ReloadInterval(clamping: 95.3).seconds == 120)
        #expect(ReloadInterval(clamping: 119).seconds == 120)
        #expect(ReloadInterval(clamping: 9999).seconds == 3_600)
        #expect(ReloadInterval(clamping: .nan) == .default)
        #expect(ReloadInterval(clamping: .infinity) == .default)
        #expect(ReloadInterval(clamping: -.infinity) == .default)
    }

    @Test("fromStoredValue falls back to default for non-positive or invalid values")
    func storedValueFallback() {
        #expect(ReloadInterval.fromStoredValue(0) == .default)
        #expect(ReloadInterval.fromStoredValue(-5) == .default)
        #expect(ReloadInterval.fromStoredValue(.nan) == .default)
        #expect(ReloadInterval.fromStoredValue(1).seconds == 1)
        #expect(ReloadInterval.fromStoredValue(95.3).seconds == 120)
        #expect(ReloadInterval.fromStoredValue(3_660).seconds == 3_600)
    }

    @Test("Dial fraction round-trips cleanly across all 119 stops")
    func dialFractionRoundTrip() {
        for stop in ReloadInterval.allStops {
            let roundTripped = ReloadInterval(dialFraction: stop.dialFraction)
            #expect(roundTripped == stop)
        }

        #expect(ReloadInterval(dialFraction: -0.5) == .minimum)
        #expect(ReloadInterval(dialFraction: 1.5) == .maximum)
        #expect(ReloadInterval(dialFraction: .nan) == .default)
    }

    @Test("Dial geometry computes clockwise angles and clamps seam wrap-around")
    func dialGeometry() {
        let size = CGSize(width: 100, height: 100)
        #expect(abs(CircularDialView.fraction(for: CGPoint(x: 50, y: 0), in: size) - 0.0) < 0.001)
        #expect(abs(CircularDialView.fraction(for: CGPoint(x: 100, y: 50), in: size) - 0.25) < 0.001)
        #expect(abs(CircularDialView.fraction(for: CGPoint(x: 50, y: 100), in: size) - 0.5) < 0.001)
        #expect(abs(CircularDialView.fraction(for: CGPoint(x: 0, y: 50), in: size) - 0.75) < 0.001)

        // Crossing 12 o'clock clockwise clamps to 1.0 instead of wrapping to 0.0
        #expect(CircularDialView.clampWrapAround(raw: 0.04, previous: 0.95) == 1.0)
        // Crossing 12 o'clock counter-clockwise clamps to 0.0 instead of wrapping to 1.0
        #expect(CircularDialView.clampWrapAround(raw: 0.96, previous: 0.05) == 0.0)
        // Normal movement passes through unchanged
        #expect(CircularDialView.clampWrapAround(raw: 0.5, previous: 0.45) == 0.5)
    }

    @Test("Interval and countdown formatting uses Duration and adapts across locales")
    func formatting() {
        let enUS = Locale(identifier: "en_US")
        #expect(ReloadIntervalFormatter.formatInterval(ReloadInterval(clamping: 1), locale: enUS) == "1s")
        #expect(ReloadIntervalFormatter.formatInterval(ReloadInterval(clamping: 59), locale: enUS) == "59s")
        #expect(ReloadIntervalFormatter.formatInterval(ReloadInterval(clamping: 60), locale: enUS) == "1m")
        #expect(ReloadIntervalFormatter.formatInterval(ReloadInterval(clamping: 15 * 60), locale: enUS) == "15m")
        #expect(ReloadIntervalFormatter.formatInterval(ReloadInterval(clamping: 3_600), locale: enUS) == "1h")

        #expect(ReloadIntervalFormatter.formatCountdown(remainingSeconds: -5, locale: enUS) == "0s")
        #expect(ReloadIntervalFormatter.formatCountdown(remainingSeconds: 0, locale: enUS) == "0s")
        #expect(ReloadIntervalFormatter.formatCountdown(remainingSeconds: .nan, locale: enUS) == "0s")
        #expect(ReloadIntervalFormatter.formatCountdown(remainingSeconds: 0.2, locale: enUS) == "1s")
        #expect(ReloadIntervalFormatter.formatCountdown(remainingSeconds: 59.1, locale: enUS) == "1m")
        #expect(ReloadIntervalFormatter.formatCountdown(remainingSeconds: 61, locale: enUS) == "1m 1s")
        #expect(ReloadIntervalFormatter.formatCountdown(remainingSeconds: 3_600, locale: enUS) == "1h")
        #expect(ReloadIntervalFormatter.formatCountdown(remainingSeconds: 3_660, locale: enUS) == "1h 1m")
        #expect(ReloadIntervalFormatter.formatCountdown(remainingSeconds: 3_661, locale: enUS) == "1h 1m 1s")

        #expect(ReloadIntervalFormatter.accessibilityDescription(for: ReloadInterval(clamping: 1), locale: enUS) == "1 second")
        #expect(ReloadIntervalFormatter.accessibilityDescription(for: ReloadInterval(clamping: 2), locale: enUS) == "2 seconds")
        #expect(ReloadIntervalFormatter.accessibilityDescription(for: ReloadInterval(clamping: 60), locale: enUS) == "1 minute")
        #expect(ReloadIntervalFormatter.accessibilityDescription(for: ReloadInterval(clamping: 300), locale: enUS) == "5 minutes")
        #expect(ReloadIntervalFormatter.accessibilityDescription(for: ReloadInterval(clamping: 3_600), locale: enUS) == "1 hour")
        #expect(ReloadIntervalFormatter.accessibilityCountdownDescription(remainingSeconds: 61, locale: enUS) == "1 minute, 1 second")
        #expect(ReloadIntervalFormatter.accessibilityCountdownDescription(remainingSeconds: 0, locale: enUS) == "0 seconds")

        // Verify Duration formatting adapts natively to non-English locales.
        let jaJP = Locale(identifier: "ja_JP")
        #expect(ReloadIntervalFormatter.formatInterval(ReloadInterval(clamping: 60), locale: jaJP) == "1分")
        #expect(ReloadIntervalFormatter.formatInterval(ReloadInterval(clamping: 3_600), locale: jaJP) == "1時間")
        #expect(ReloadIntervalFormatter.formatCountdown(remainingSeconds: 61, locale: jaJP) == "1分1秒")

        let deDE = Locale(identifier: "de_DE")
        #expect(ReloadIntervalFormatter.accessibilityDescription(for: ReloadInterval(clamping: 60), locale: deDE) == "1 Minute")
        #expect(ReloadIntervalFormatter.accessibilityDescription(for: ReloadInterval(clamping: 3_600), locale: deDE) == "1 Stunde")
    }
}

@Suite("IntervalPreferences")
@MainActor
struct IntervalPreferencesTests {
    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suiteName = "net.devsci.autoreload.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (defaults, suiteName)
    }

    @Test("Loads default interval when empty and round-trips saved values")
    func saveAndLoad() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = UserDefaultsIntervalPreferences(defaults: defaults)
        #expect(prefs.loadDefaultInterval() == .default)

        prefs.saveDefaultInterval(ReloadInterval(clamping: 1))
        #expect(prefs.loadDefaultInterval().seconds == 1)

        prefs.saveDefaultInterval(ReloadInterval(clamping: 900))
        #expect(prefs.loadDefaultInterval().seconds == 900)
    }

    @Test("Migrates legacy v2 intervalSliderValue safely including corrupted values")
    func legacyV2Migration() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Unrounded v2 value migrates cleanly to nearest valid stop.
        defaults.set(95.3, forKey: UserDefaultsIntervalPreferences.legacyV2IntervalKey)
        let prefs = UserDefaultsIntervalPreferences(defaults: defaults)
        #expect(prefs.loadDefaultInterval().seconds == 120)
        #expect(defaults.integer(forKey: UserDefaultsIntervalPreferences.v3IntervalKey) == 120)

        // Corrupted v2 0.0 falls back to default (60s).
        let (defaults2, suiteName2) = makeIsolatedDefaults()
        defer { defaults2.removePersistentDomain(forName: suiteName2) }
        defaults2.set(0.0, forKey: UserDefaultsIntervalPreferences.legacyV2IntervalKey)
        let prefs2 = UserDefaultsIntervalPreferences(defaults: defaults2)
        #expect(prefs2.loadDefaultInterval() == .default)
    }
}

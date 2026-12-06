//
//  IntervalPreferences.swift
//  AutoReloadCore
//
//  SPDX-License-Identifier: MIT
//

import Foundation

/// Persists the user's preferred default reload interval.
@MainActor
public protocol IntervalPreferences: AnyObject {
    func loadDefaultInterval() -> ReloadInterval
    func saveDefaultInterval(_ interval: ReloadInterval)
}

@MainActor
public final class UserDefaultsIntervalPreferences: IntervalPreferences {
    public static let v3IntervalKey = "defaultIntervalSeconds"
    public static let legacyV2IntervalKey = "intervalSliderValue"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadDefaultInterval() -> ReloadInterval {
        if defaults.object(forKey: Self.v3IntervalKey) != nil {
            let stored = defaults.double(forKey: Self.v3IntervalKey)
            return ReloadInterval.fromStoredValue(stored)
        }

        // One-way fallback migration from v2's unrounded slider preference.
        if defaults.object(forKey: Self.legacyV2IntervalKey) != nil {
            let legacy = defaults.double(forKey: Self.legacyV2IntervalKey)
            let migrated = ReloadInterval.fromStoredValue(legacy)
            defaults.set(migrated.seconds, forKey: Self.v3IntervalKey)
            return migrated
        }

        return .default
    }

    public func saveDefaultInterval(_ interval: ReloadInterval) {
        defaults.set(interval.seconds, forKey: Self.v3IntervalKey)
    }
}

/// In-memory preferences for previews and tests.
@MainActor
public final class InMemoryIntervalPreferences: IntervalPreferences {
    private var storedInterval: ReloadInterval

    public init(initialInterval: ReloadInterval = .default) {
        self.storedInterval = initialInterval
    }

    public func loadDefaultInterval() -> ReloadInterval {
        storedInterval
    }

    public func saveDefaultInterval(_ interval: ReloadInterval) {
        storedInterval = interval
    }
}

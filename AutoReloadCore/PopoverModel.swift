//
//  PopoverModel.swift
//  AutoReloadCore
//
//  SPDX-License-Identifier: MIT
//

import Foundation
import Observation

/// Non-generic `@MainActor` view model driving `PopoverView`, decoupled from `SafariServices`
/// so it works identically in the Safari Extension, SwiftUI Previews, and UI tests.
@MainActor
@Observable
public final class PopoverModel {
    public private(set) var selectedInterval: ReloadInterval
    public private(set) var activeSession: TabReloadSnapshot?
    public private(set) var otherActiveCount: Int = 0
    public private(set) var hasTargetTab: Bool = false

    private let preferences: any IntervalPreferences
    private let currentSnapshotProvider: @MainActor () -> TabReloadSnapshot?
    private let otherActiveCountProvider: @MainActor () -> Int
    private let hasTargetTabProvider: @MainActor () -> Bool
    private let startAction: @MainActor (ReloadInterval) -> Void
    private let stopAction: @MainActor () -> Void
    private let stopAllAction: @MainActor () -> Void

    public var isRunning: Bool {
        activeSession != nil
    }

    public init(
        preferences: any IntervalPreferences,
        currentSnapshot: @escaping @MainActor () -> TabReloadSnapshot?,
        otherActiveCount: @escaping @MainActor () -> Int,
        hasTargetTab: @escaping @MainActor () -> Bool,
        onStart: @escaping @MainActor (ReloadInterval) -> Void,
        onStop: @escaping @MainActor () -> Void,
        onStopAll: @escaping @MainActor () -> Void
    ) {
        self.preferences = preferences
        self.selectedInterval = preferences.loadDefaultInterval()
        self.currentSnapshotProvider = currentSnapshot
        self.otherActiveCountProvider = otherActiveCount
        self.hasTargetTabProvider = hasTargetTab
        self.startAction = onStart
        self.stopAction = onStop
        self.stopAllAction = onStopAll
        sync()
    }

    /// Synchronizes observable UI state with the underlying reloader engine.
    public func sync() {
        hasTargetTab = hasTargetTabProvider()
        activeSession = currentSnapshotProvider()
        otherActiveCount = otherActiveCountProvider()

        if let session = activeSession {
            selectedInterval = session.interval
        } else {
            selectedInterval = preferences.loadDefaultInterval()
        }
    }

    public func setInterval(_ interval: ReloadInterval) {
        selectedInterval = interval
        preferences.saveDefaultInterval(interval)
    }

    public func setDialFraction(_ fraction: Double) {
        setInterval(ReloadInterval(dialFraction: fraction))
    }

    public func incrementInterval() {
        guard selectedInterval.canIncrement else { return }
        setInterval(selectedInterval.incremented())
    }

    public func decrementInterval() {
        guard selectedInterval.canDecrement else { return }
        setInterval(selectedInterval.decremented())
    }

    public func toggleStartStop() {
        guard hasTargetTab else { return }
        if isRunning {
            stopAction()
        } else {
            startAction(selectedInterval)
        }
        sync()
    }

    public func stopAll() {
        stopAllAction()
        sync()
    }
}

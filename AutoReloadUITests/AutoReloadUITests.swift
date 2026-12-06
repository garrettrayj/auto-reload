//
//  AutoReloadUITests.swift
//  AutoReloadUITests
//
//  SPDX-License-Identifier: MIT
//

import XCTest

final class AutoReloadUITests: XCTestCase {
    private static let appBundleIdentifier = "net.devsci.autoreload"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func makeApp(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: Self.appBundleIdentifier)
        app.launchArguments = arguments
        return app
    }

    @MainActor
    func testOnboardingWindowDisplaysStatusAndControls() throws {
        let app = makeApp()
        app.launch()
        defer { app.terminate() }

        let title = app.staticTexts["appTitleLabel"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "Auto Reload")

        XCTAssertTrue(app.descendants(matching: .any)["extensionStatusBadge"].exists)

        let openSettingsButton = app.buttons["openSafariSettingsButton"]
        XCTAssertTrue(openSettingsButton.exists)
        XCTAssertTrue(openSettingsButton.isEnabled)

        XCTAssertTrue(app.descendants(matching: .any)["privacyCaption"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["githubLink"].exists)
    }

    @MainActor
    func testPopoverIntervalSteppingAcrossMinuteSecondBoundary() throws {
        let app = makeApp(arguments: ["--ui-testing-popover"])
        app.launch()
        defer { app.terminate() }

        let intervalLabel = app.staticTexts["intervalLabel"]
        XCTAssertTrue(intervalLabel.waitForExistence(timeout: 5))
        XCTAssertEqual(intervalLabel.value as? String, "1 minute")

        let decreaseButton = app.buttons["decreaseIntervalButton"]
        let increaseButton = app.buttons["increaseIntervalButton"]
        XCTAssertTrue(decreaseButton.exists)
        XCTAssertTrue(increaseButton.exists)
        XCTAssertTrue(app.descendants(matching: .any)["intervalDial"].exists)

        // 1m -> 59s -> 58s
        decreaseButton.click()
        XCTAssertEqual(intervalLabel.value as? String, "59 seconds")

        decreaseButton.click()
        XCTAssertEqual(intervalLabel.value as? String, "58 seconds")

        // 58s -> 59s -> 1m -> 2m
        increaseButton.click()
        XCTAssertEqual(intervalLabel.value as? String, "59 seconds")

        increaseButton.click()
        XCTAssertEqual(intervalLabel.value as? String, "1 minute")

        increaseButton.click()
        XCTAssertEqual(intervalLabel.value as? String, "2 minutes")
    }

    @MainActor
    func testPopoverPerTabIndependentTimersAndStopAll() throws {
        let app = makeApp(arguments: ["--ui-testing-popover"])
        app.launch()
        defer { app.terminate() }

        let startStopButton = app.buttons["startStopButton"]
        XCTAssertTrue(startStopButton.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["statusLabel"].value as? String, "Reload every")

        // Start timer on Tab A
        startStopButton.click()

        let countdownLabel = app.staticTexts["countdownLabel"]
        XCTAssertTrue(countdownLabel.waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["statusLabel"].value as? String, "Reloading in")
        XCTAssertFalse(app.buttons["decreaseIntervalButton"].exists)
        XCTAssertFalse(app.buttons["increaseIntervalButton"].exists)

        // Switch to Tab B: Tab B is idle, and Tab A appears as 1 other active tab
        app.buttons["selectTabBButton"].click()

        let intervalLabel = app.staticTexts["intervalLabel"]
        XCTAssertTrue(intervalLabel.waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["statusLabel"].value as? String, "Reload every")

        let otherTabsLabel = app.staticTexts["otherTabsLabel"]
        XCTAssertTrue(otherTabsLabel.waitForExistence(timeout: 3))
        XCTAssertEqual(otherTabsLabel.value as? String, "1 other tab")

        let stopAllButton = app.buttons["stopAllButton"]
        XCTAssertTrue(stopAllButton.exists)

        // Start a second independent timer on Tab B
        app.buttons["increaseIntervalButton"].click()
        XCTAssertEqual(intervalLabel.value as? String, "2 minutes")
        startStopButton.click()

        XCTAssertTrue(countdownLabel.waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["otherTabsLabel"].value as? String, "1 other tab")

        // Switch back to Tab A: confirm Tab A is still running
        app.buttons["selectTabAButton"].click()
        XCTAssertTrue(countdownLabel.waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["statusLabel"].value as? String, "Reloading in")

        // Stop All clears both Tab A and Tab B
        app.buttons["stopAllButton"].click()
        XCTAssertTrue(intervalLabel.waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["otherTabsLabel"].exists)

        app.buttons["selectTabBButton"].click()
        XCTAssertTrue(intervalLabel.waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["otherTabsLabel"].exists)
    }

    @MainActor
    func testPopoverCountdownRestartsAfterReloadCycle() throws {
        let app = makeApp(arguments: [
            "--ui-testing-popover",
            "--ui-testing-initial-seconds=2"
        ])
        app.launch()
        defer { app.terminate() }

        let startStopButton = app.buttons["startStopButton"]
        XCTAssertTrue(startStopButton.waitForExistence(timeout: 5))
        startStopButton.click()

        let countdownLabel = app.staticTexts["countdownLabel"]
        let reloadCountsLabel = app.staticTexts["reloadCountsLabel"]
        XCTAssertTrue(countdownLabel.waitForExistence(timeout: 3))

        // Wait for the first 2-second reload cycle to fire while the popover stays open.
        let firstReload = expectation(
            for: NSPredicate(format: "value == %@", "A: 1 | B: 0"),
            evaluatedWith: reloadCountsLabel
        )
        wait(for: [firstReload], timeout: 5)

        // Immediately after the first reload, the countdown must restart (> 0s) rather than staying stuck at 0s.
        let countdownAfterFirstReload = countdownLabel.value as? String
        XCTAssertNotNil(countdownAfterFirstReload)
        XCTAssertNotEqual(countdownAfterFirstReload, "0s")
        XCTAssertNotEqual(countdownAfterFirstReload, "0 seconds")

        // Confirm a second cycle also fires cleanly.
        let secondReload = expectation(
            for: NSPredicate(format: "value == %@", "A: 2 | B: 0"),
            evaluatedWith: reloadCountsLabel
        )
        wait(for: [secondReload], timeout: 5)

        startStopButton.click()
        XCTAssertTrue(app.staticTexts["intervalLabel"].waitForExistence(timeout: 3))
    }
}

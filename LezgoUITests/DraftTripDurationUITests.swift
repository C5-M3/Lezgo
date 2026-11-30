//
//  DraftTripDurationUITests.swift
//  LezgoUITests
//
//  Created by Oky Faishal on 30/11/26.
//

import XCTest

/// The saved-trip card must never show an invented travel time. The debug fixture keeps the saved route but drops
/// its endpoints, so no directions result can arrive and a "37 min" badge can only come from the fake default (audit
/// #416).
final class DraftTripDurationUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-DebugScreen", "draftTrip", "-DraftTripNoDirections"]
        app.launch()
    }

    @MainActor
    func testDraftTripNeverShowsAFakeDuration() throws {
        XCTAssertTrue(app.buttons["Continue Trip"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["37 min"].waitForExistence(timeout: 3))

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Draft trip without a saved duration"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

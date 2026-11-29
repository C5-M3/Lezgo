//
//  DraftTripEndedNoticeTests.swift
//  LezgoUITests
//
//  Created by Oky Faishal on 29/11/26.
//

import XCTest

/// The live-end notice on the saved-trip card: it uses the accepted copy, keeps the card until answered, and returns
/// Home on OK (US-03). The view model tests cover when the notice is raised; this covers what the person sees.
final class DraftTripEndedNoticeTests: XCTestCase {
    private var app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testEndedNoticeShowsAcceptedCopyAndClosesTheCard() throws {
        app.launchArguments = ["-DebugScreen", "draftTrip", "-DraftTripShowEnded"]
        app.launch()

        let dialog = app.Dialog("Your last trip has ended.")
        XCTAssertTrue(dialog.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Continue Trip"].exists, "The card must stay until the notice is answered")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Trip ended notice"
        attachment.lifetime = .keepAlways
        add(attachment)

        dialog.buttons["OK"].tap()

        XCTAssertFalse(app.dialog.waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Lead a trip"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Continue Trip"].exists, "Answering the notice must remove the draft card")
        XCTAssertFalse(app.staticTexts["YOU HAVE A TRIP IN PROGRESS"].exists)
    }

    /// Refresh removes the Draft Trip card when iCloud reports no live trip, so the same copy must be shown on Home
    /// instead (review finding r3-1).
    @MainActor
    func testHomeShowsEndedNoticeWhenRefreshFindsNoLiveTrip() throws {
        app.launchArguments = ["-DebugScreen", "homeLastTripEnded"]
        app.launch()

        let dialog = app.Dialog("Your last trip has ended.")
        XCTAssertTrue(dialog.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Lead a trip"].exists, "The notice must be over Home")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Home trip ended notice"
        attachment.lifetime = .keepAlways
        add(attachment)

        dialog.buttons["OK"].tap()

        XCTAssertFalse(app.dialog.waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Lead a trip"].waitForExistence(timeout: 5))
    }
}

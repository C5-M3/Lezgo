//
//  TripRoomStartTripUITests.swift
//  LezgoUITests
//
//  Created by Oky Faishal on 29/10/26.
//

import XCTest

/// Starting the trip from the Trip Room (US-05). This runs as a UI test because the move to the map happens in the
/// view, when it sees the trip has started, which a view model test cannot see.
final class TripRoomStartTripUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-DebugScreen", "tripRoomLeader"]
        app.launch()
    }

    /// After the leader confirms the start, the lobby closes and the "Lez Go!" animation opens the map. The leader's
    /// "End Trip" is in the bottom card, out of reach until the card is opened.
    @MainActor
    func testStartTripOpensTheMap() throws {
        let startTrip = app.buttons["Start Trip"]
        XCTAssertTrue(startTrip.waitForExistence(timeout: 5))
        Attach(named: "Lobby before the start")

        startTrip.tap()
        // The LEZGO logo button; VoiceOver and this test know it as "Start". Citra is offline in the sample trip,
        // so the dialog shows the not-ready warning.
        let start = app.dialog.buttons["Start"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        XCTAssertTrue(app.dialog.staticTexts[notReadyWarning].exists)
        Attach(named: "Start trip confirmation")
        start.tap()

        let openCard = app.buttons["Show trip actions"]
        // The animation alone takes about 3 seconds; a simulator busy with a long test run can take several times that.
        XCTAssertTrue(openCard.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["End Trip"].exists)
        // The card slides in, so it is only hittable once it has settled.
        let settled = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: openCard)
        wait(for: [settled], timeout: 5)
        openCard.tap()
        XCTAssertTrue(app.buttons["End Trip"].waitForExistence(timeout: 3))
        // The map covers the lobby, which stays in the tree below it, so its button can no longer be tapped.
        XCTAssertFalse(startTrip.isHittable)
        Attach(named: "Map after the start")
    }

    /// Cancelling the confirmation keeps everyone in the lobby.
    @MainActor
    func testCancelKeepsTheLobby() throws {
        let startTrip = app.buttons["Start Trip"]
        XCTAssertTrue(startTrip.waitForExistence(timeout: 5))

        startTrip.tap()
        let cancel = app.dialog.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        cancel.tap()

        XCTAssertFalse(app.dialog.waitForExistence(timeout: 2))
        XCTAssertTrue(startTrip.isHittable)
    }

    /// Once the leader confirms End Trip, the Start Trip action must not stay available for a second tap (ROOM-02).
    @MainActor
    func testStartTripIsUnavailableAfterEndTripConfirmation() throws {
        addUIInterruptionMonitor(withDescription: "Location access") { alert in
            let allow = alert.buttons.matching(
                NSPredicate(format: "label CONTAINS[c] %@", "Allow While Using")
            ).firstMatch
            guard allow.exists else { return false }
            allow.tap()
            return true
        }

        let startTrip = app.buttons["Start Trip"]
        XCTAssertTrue(startTrip.waitForExistence(timeout: 5))
        // Let a location prompt be answered before a control underneath it is tapped.
        app.tap()

        app.buttons["End Trip"].tap()
        let confirm = app.dialog.buttons["Confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()

        XCTAssertFalse(app.dialog.waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Lead a trip"].waitForExistence(timeout: 5))
        // The room closes on a confirmed leave; a Start Trip action must not be left available in either state.
        XCTAssertFalse(startTrip.exists && startTrip.isEnabled)
    }

    private let notReadyWarning = "Some participants are not yet ready, are you sure you want to start the trip?"

    private func Attach(named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

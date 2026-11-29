//
//  TripRoomExitUITests.swift
//  LezgoUITests
//
//  Created by Oky Faishal on 29/10/26.
//

import XCTest

/// "Exit Trip" for a member and "End Trip" for the leader, the round button at the top left (US-07). The view model
/// test checks which confirmation is asked; this checks that the alert shows it with the spec's words and that
/// "Cancel" keeps the person in the room.
final class TripRoomExitUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testMemberIsAskedToExitTheRoom() throws {
        Launch(debugScreen: "tripRoomMember")

        TapLeave("Exit Trip")

        let alert = app.Dialog("Exit the room?")
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.buttons["Confirm"].exists)
        Attach(named: "Member exit alert")

        alert.buttons["Cancel"].tap()
        XCTAssertFalse(app.dialog.waitForExistence(timeout: 1))
        XCTAssertTrue(app.buttons["Exit Trip"].exists, "Cancel must keep the member in the room")
    }

    @MainActor
    func testLeaderIsWarnedThatTheTripEndsForEveryone() throws {
        Launch(debugScreen: "tripRoomLeader")

        TapLeave("End Trip")

        let alert = app.Dialog("Exit and end the trip for everyone? All members will leave this trip.")
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.buttons["Confirm"].exists)
        Attach(named: "Leader exit alert")
    }

    /// The leader exits on another phone, so the member is told and the room closes on OK.
    @MainActor
    func testMemberIsToldTheLeaderEndedTheTrip() throws {
        Launch(debugScreen: "tripRoomMemberLeaderEndsTrip")

        let alert = app.Dialog("The leader ended the trip.")
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        Attach(named: "Leader ended the trip alert")

        alert.buttons["OK"].tap()
        XCTAssertFalse(app.dialog.waitForExistence(timeout: 1))
    }

    /// A critical dialog must be tappable even while the Invite sheet covers the room (ROOM-01).
    @MainActor
    func testCriticalAlertAppearsAboveTheInviteSheet() throws {
        Launch(debugScreen: "tripRoomMemberLeaderEndsTrip")
        app.buttons["Add participants"].tap()
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 3))

        let alert = app.Dialog("The leader ended the trip.")
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        Attach(named: "Critical dialog above the invite sheet")
        alert.buttons["OK"].tap()
        XCTAssertFalse(app.dialog.waitForExistence(timeout: 1))
    }

    private func Launch(debugScreen: String) {
        app = XCUIApplication()
        app.launchArguments = ["-DebugScreen", debugScreen]
        app.launch()
    }

    private func TapLeave(_ title: String) {
        let button = app.buttons[title]
        // The first launch on a cold simulator can take longer than the room usually needs to load.
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        // At the top of the screen, so it is there without scrolling, whatever the number of cars.
        XCTAssertTrue(button.isHittable)
        button.tap()
    }

    private func Attach(named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

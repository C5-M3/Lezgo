//
//  TripRoomStartTripUITests.swift
//  LezgoUITests
//
//  Created by Oky Faishal on 29/10/26.
//

import XCTest

/// Starting the trip from the Trip Room (US-05). This runs as a UI test because the move to the map happens in the
/// view, when it sees the trip has started, which a view model test cannot see.
final class TripRoomStartTripUITests: TripRoomUITestCase {
    /// After the leader confirms the start, the lobby closes and the "Lez Go!" animation opens the map. The leader's
    /// "End Trip" is in the bottom card, out of reach until the card is opened.
    @MainActor
    func testStartTripOpensTheMap() throws {
        Launch(debugScreen: "tripRoomLeader")

        let startTrip = app.buttons["Start Trip"]
        XCTAssertTrue(startTrip.waitForExistence(timeout: 5))
        Attach(named: "Lobby before the start")

        TapWhenReady(startTrip)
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
        Launch(debugScreen: "tripRoomLeader")

        let startTrip = app.buttons["Start Trip"]
        XCTAssertTrue(startTrip.waitForExistence(timeout: 5))

        TapWhenReady(startTrip)
        let cancel = app.dialog.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        cancel.tap()

        XCTAssertFalse(app.dialog.waitForExistence(timeout: 2))
        XCTAssertTrue(startTrip.isHittable)
    }

    /// Once the leader confirms End Trip, the Start Trip action must not stay available for a second tap (ROOM-02).
    /// The leave is held in flight by a debug launch argument, so this checks the room while it is still on screen
    /// instead of after it has been replaced by Home, where no Start action exists in either build.
    @MainActor
    func testStartTripIsUnavailableAfterEndTripConfirmation() throws {
        Launch(debugScreen: "tripRoomLeader", extraArguments: ["-LeaveDelay", leaveDelay])

        TapWhenReady(app.buttons["End Trip"])
        let confirm = app.dialog.buttons["Confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()

        XCTAssertFalse(app.dialog.waitForExistence(timeout: 2))
        // The leave is held in flight, so the room is still on screen and can be inspected before Home replaces it.
        XCTAssertTrue(app.staticTexts["Participants"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["Lead a trip"].exists, "The room closed before the leave could be inspected")

        // A confirmed leave removes the start action and the room's management affordances (ROOM-02, #393). Read the
        // elements directly: waiting for them to become hittable would make a false assertion out of a timeout.
        AssertUnavailable(app.buttons["Start Trip"], "Start Trip stayed available while the leave was in flight")
        AssertUnavailable(app.buttons["Add participants"], "Add stayed available while the leave was in flight")
        XCTAssertFalse(
            app.staticTexts["Hold to manage participants"].exists,
            "The hold hint stayed visible while the leave was in flight"
        )
        XCTAssertFalse(app.staticTexts["Starting Trip..."].exists, "A leave must not be labelled as a start")

        XCTAssertTrue(app.buttons["Lead a trip"].waitForExistence(timeout: 15))
        AssertUnavailable(app.buttons["Start Trip"], "Start Trip came back on Home")
    }

    /// While leaving, the bottom action renders no row, so it must give up the measured Start Trip height instead of
    /// keeping a spacer for it (#437).
    @MainActor
    func testBottomActionCollapsesWhileLeaving() throws {
        Launch(
            debugScreen: "tripRoomLeader",
            extraArguments: ["-LeaveDelay", leaveDelay, "-RevealRoomForLayout"]
        )

        let bottomAction = app.descendants(matching: .any).matching(identifier: "TripRoomBottomAction").firstMatch
        XCTAssertTrue(bottomAction.waitForExistence(timeout: 10))
        let lobbyHeight = bottomAction.frame.height
        XCTAssertGreaterThan(lobbyHeight, 40, "The Start Trip row must reserve its height in the lobby")

        TapWhenReady(app.buttons["End Trip"])
        app.dialog.buttons["Confirm"].tap()
        XCTAssertFalse(app.dialog.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Participants"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["Lead a trip"].exists, "The room closed before the leave could be inspected")

        let leavingHeight = bottomAction.frame.height
        XCTAssertLessThan(leavingHeight, lobbyHeight - 40, "The leaving state kept the Start Trip spacer")
        AssertUnavailable(app.buttons["Start Trip"], "Start Trip stayed in the leaving state")
        XCTAssertGreaterThan(leavingHeight, 8, "The leaving state removed the strip's own padding")
        Attach(named: "Bottom action collapsed while leaving")
    }

    private let notReadyWarning = "Some participants are not yet ready, are you sure you want to start the trip?"
    /// Long enough to inspect the held room after the confirmation, short enough to keep the test quick.
    private let leaveDelay = "8"
}

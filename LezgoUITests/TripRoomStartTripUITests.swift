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

    /// A cold simulator asks for location as soon as the room starts sharing it. Answer the system prompt, otherwise
    /// it covers the room and the controls below are never tappable. `Launch` taps once so the monitor gets to run.
    override func setUpWithError() throws {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Location access") { alert in
            let allow = alert.buttons.matching(
                NSPredicate(format: "label CONTAINS[c] %@", "Allow While Using")
            ).firstMatch
            guard allow.exists else { return false }
            allow.tap()
            return true
        }
    }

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
        // Wait for the action to stop being hittable instead of assuming SwiftUI updated on the tap's frame.
        XCTAssertFalse(
            WaitUntilHittable(app.buttons["Start Trip"], timeout: 1),
            "Start Trip stayed available while the leave was in flight"
        )
        XCTAssertFalse(app.staticTexts["Starting Trip..."].exists, "A leave must not be labelled as a start")

        XCTAssertTrue(app.buttons["Lead a trip"].waitForExistence(timeout: 10))
        let startTrip = app.buttons["Start Trip"]
        XCTAssertFalse(startTrip.exists && startTrip.isEnabled)
    }

    private let notReadyWarning = "Some participants are not yet ready, are you sure you want to start the trip?"
    /// Long enough to check the room after the confirmation, short enough to keep the test quick.
    private let leaveDelay = "3"

    /// A system prompt can arrive just after the room loads, so a single tap is not a reliable readiness check. Wait
    /// for the control to be really tappable; if a prompt is still on top, tap once to let the monitor answer it.
    @discardableResult
    private func WaitUntilHittable(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let settled = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: element)
        return XCTWaiter().wait(for: [settled], timeout: timeout) == .completed
    }

    private func TapWhenReady(_ element: XCUIElement, timeout: TimeInterval = 10) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "\(element) never appeared")
        if !WaitUntilHittable(element, timeout: timeout) {
            app.tap()
            XCTAssertTrue(WaitUntilHittable(element, timeout: timeout), "\(element) never became tappable")
        }
        element.tap()
    }

    private func Launch(debugScreen: String, extraArguments: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-DebugScreen", debugScreen] + extraArguments
        app.launch()
        // The room has loaded, so CoreLocation has had a chance to ask. Tap once to let the interruption monitor
        // answer a prompt that is already up, before the test touches a control it would otherwise consume.
        _ = app.buttons["Add participants"].waitForExistence(timeout: 10)
        app.tap()
    }

    private func Attach(named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

//
//  TripRoomExitUITests.swift
//  LezgoUITests
//
//  Created by Oky Faishal on 29/10/26.
//

import XCTest

/// "Exit Trip" for a member and "End Trip" for the leader, the round button at the top left (US-07). The view model
/// test checks which confirmation is asked; this checks that the alert shows it with the spec's words, that
/// "Cancel" keeps the person in the room, and that a critical alert can be answered while a layer covers the room.
final class TripRoomExitUITests: XCTestCase {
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

    /// A cold launch takes several seconds and the hold menu needs a wait, up to six swipes and a 1.2 s press. Give the
    /// simulated second phone time for all of that; the tests also wait for every control to be hittable before it is
    /// tapped, so the delay alone does not decide whether the sheet was open first (ROOM-01).
    private let criticalEventDelay = "20"

    /// A critical dialog must be tappable while the Invite sheet covers the room (ROOM-01).
    @MainActor
    func testCriticalAlertIsTappableAboveTheInviteSheet() throws {
        Launch(
            debugScreen: "tripRoomMemberLeaderEndsTrip",
            extraArguments: ["-LeaderEndsTripDelay", criticalEventDelay]
        )
        TapWhenReady(app.buttons["Add participants"])
        // SwiftUI sheets are "Other" in the AX tree here, so check the sheet's own title rather than `app.sheets`.
        XCTAssertTrue(app.staticTexts["Add Participants"].waitForExistence(timeout: 5))

        AssertDialogIsAnswered("The leader ended the trip.")
    }

    /// The same, behind the Edit Profile sheet opened from a held avatar (ROOM-01).
    @MainActor
    func testCriticalAlertIsTappableAboveTheEditProfileSheet() throws {
        Launch(
            debugScreen: "tripRoomMemberLeaderEndsTrip",
            extraArguments: ["-LeaderEndsTripDelay", criticalEventDelay]
        )
        let avatar = app.ParticipantAvatar(named: "Budi")
        XCTAssertTrue(avatar.waitForExistence(timeout: 10))
        XCTAssertTrue(WaitUntilHittable(avatar, timeout: 10), "Budi's avatar never became tappable")
        avatar.press(forDuration: 1.2)
        TapWhenReady(app.buttons["Edit Details"])
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 5))

        AssertDialogIsAnswered("The leader ended the trip.")
    }

    /// A takeover message must be tappable while the Edit Route full-screen cover is open (ROOM-01).
    @MainActor
    func testCriticalAlertIsTappableAboveTheEditRouteCover() throws {
        Launch(debugScreen: "tripRoomTakenOver", extraArguments: ["-RoomTakeoverDelay", criticalEventDelay])
        TapWhenReady(app.buttons["Edit route"], timeout: 10)
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 5))

        AssertDialogIsAnswered("You joined this trip on another device.")
    }

    /// A dialog under a presented layer is in the accessibility tree but not hittable, so existence alone is not a
    /// reproduction. Wait for the button to be really tappable, answer it, and check the room closes on Home.
    private func AssertDialogIsAnswered(_ title: String) {
        let alert = app.Dialog(title)
        XCTAssertTrue(alert.waitForExistence(timeout: 25))
        let ok = alert.buttons["OK"]
        XCTAssertTrue(WaitUntilHittable(ok, timeout: 15), "OK in \(title) never became tappable")
        Attach(named: "Critical dialog above a presented layer")

        ok.tap()
        XCTAssertFalse(app.dialog.waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Lead a trip"].waitForExistence(timeout: 5))
    }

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

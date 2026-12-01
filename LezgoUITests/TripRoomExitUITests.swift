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
final class TripRoomExitUITests: TripRoomUITestCase {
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

    /// iPhone 17 Pro Max reports status bar maxY ≈ 54 pt while top safe area is 62 pt + 4 pt padding = 66 pt
    /// (12 pt gap). 20 pt leaves ~8 pt headroom across devices while still catching a reserved ~44 pt navigation bar
    /// (~66 pt gap).
    private let maximumGapBelowStatusBar: CGFloat = 20
    private let maximumLeadingInset: CGFloat = 30

    /// The round leave button replaces Back in the top-left corner, just under the status bar (US-07, #472).
    /// Portrait only (iPhone is locked to UIInterfaceOrientationPortrait in project.pbxproj); AX5 is covered below.
    /// Compare with the status bar, not a fixed y, because the safe-area height differs between devices.
    @MainActor
    func testLeaveButtonSitsBelowStatusBarAtTopLeft() {
        Launch(debugScreen: "tripRoomLeader")
        AssertLeaveButtonAtTopLeft(label: "End Trip")
    }

    /// Shared checks for the leader, member, and AX5 leave buttons in portrait.
    @MainActor
    private func AssertLeaveButtonAtTopLeft(label: String, attachmentName: String? = nil) {
        let leave = app.buttons[label]
        XCTAssertTrue(leave.waitForExistence(timeout: 10))
        let statusBar = XCUIApplication(bundleIdentifier: "com.apple.springboard").statusBars.firstMatch
        XCTAssertTrue(statusBar.waitForExistence(timeout: 3))

        let frame = leave.frame
        let statusBarBottom = statusBar.frame.maxY
        XCTAssertGreaterThanOrEqual(frame.minX, 0, "Leave button is clipped off the leading edge; frame \(frame)")
        XCTAssertLessThan(frame.minX, maximumLeadingInset, "Leave button is not at the left edge; frame \(frame)")
        XCTAssertGreaterThanOrEqual(frame.minY, statusBarBottom, "Leave button covers the status bar; frame \(frame)")
        XCTAssertLessThan(
            frame.minY,
            statusBarBottom + maximumGapBelowStatusBar,
            "Leave button is \(frame.minY - statusBarBottom) pt below the status bar " +
                "(frame \(frame)); expected under \(maximumGapBelowStatusBar) pt"
        )
        XCTAssertGreaterThanOrEqual(
            frame.width,
            44,
            "Leave button is narrower than the minimum touch target; frame \(frame)"
        )
        XCTAssertGreaterThanOrEqual(
            frame.height,
            44,
            "Leave button is shorter than the minimum touch target; frame \(frame)"
        )
        Attach(named: attachmentName ?? "Leave button at top left (\(label))")
    }

    /// The member's "Exit Trip" uses the same top-left layout as the leader's "End Trip" (US-07, #472).
    @MainActor
    func testMemberLeaveButtonSitsBelowStatusBarAtTopLeft() {
        Launch(debugScreen: "tripRoomMember")
        AssertLeaveButtonAtTopLeft(label: "Exit Trip")
    }

    /// At Accessibility XXXL the leave button stays in the top-left corner and keeps its 44×44 touch target (#472).
    @MainActor
    func testLeaveButtonSitsBelowStatusBarAtAccessibilityXXXL() {
        Launch(debugScreen: "tripRoomLeader", extraArguments: ["-ForceAccessibility5"])
        AssertLeaveButtonAtTopLeft(label: "End Trip", attachmentName: "Leave button at top left (AX5)")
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

    private func TapLeave(_ title: String) {
        let button = app.buttons[title]
        // The first launch on a cold simulator can take longer than the room usually needs to load.
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        // At the top of the screen, so it is there without scrolling, whatever the number of cars.
        XCTAssertTrue(button.isHittable)
        button.tap()
    }
}

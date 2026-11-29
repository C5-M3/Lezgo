//
//  TripRoomUITestCase.swift
//  LezgoUITests
//
//  Created by Oky Faishal on 29/11/26.
//

import XCTest

/// Shared setup and gestures for the Trip Room UI suites. A cold simulator asks for location as soon as the room
/// starts sharing it, so the interruption monitor answers that alert when it appears. Not final by design:
/// `TripRoomStartTripUITests`, `TripRoomExitUITests` and `TripRoomHoldMenuUITests` inherit it.
class TripRoomUITestCase: XCTestCase {
    var app = XCUIApplication()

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

    /// Waits for a positive readiness signal before an action; never use it to assert that a control is gone.
    @discardableResult
    func WaitUntilHittable(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let settled = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: element)
        return XCTWaiter().wait(for: [settled], timeout: timeout) == .completed
    }

    /// A negative assertion reads the element as it is now. `WaitUntilHittable` waits for a positive transition, so
    /// putting `XCTAssertFalse` around its timeout passes even when the control is still on screen (ROOM-02).
    func AssertUnavailable(_ element: XCUIElement, _ message: String) {
        XCTAssertFalse(element.exists && element.isHittable, message)
    }

    /// A system prompt can arrive just after the room loads, so a single tap is not a reliable readiness check. Wait
    /// for the control to be really tappable; if a prompt is still on top, tap once to let the monitor answer it.
    func TapWhenReady(_ element: XCUIElement, timeout: TimeInterval = 10) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "\(element) never appeared")
        if !WaitUntilHittable(element, timeout: timeout) {
            app.tap()
            XCTAssertTrue(WaitUntilHittable(element, timeout: timeout), "\(element) never became tappable")
        }
        element.tap()
    }

    func Launch(debugScreen: String, extraArguments: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-DebugScreen", debugScreen] + extraArguments
        app.launch()
        // Wait for the room before a test touches a control. A system prompt is answered by the interruption monitor
        // registered in setUpWithError; a blind tap can instead hit the Precise Location notice's Settings button
        // and launch Settings (#437).
        _ = app.buttons["Add participants"].waitForExistence(timeout: 10)
    }

    /// Scrolls until the avatar's whole cell clears the bottom inset. `press` uses the cell's centre, which can land
    /// on a button in the inset when the Precise Location notice pushes the cell down (#437). Launch with
    /// `-RevealRoomForLayout` so the inset has the identifier this measures.
    @discardableResult
    func ScrollAvatarAboveBottomAction(named name: String) -> XCUIElement {
        let avatar = app.ParticipantAvatar(named: name)
        let inset = app.descendants(matching: .any).matching(identifier: "TripRoomBottomAction").firstMatch
        XCTAssertTrue(inset.waitForExistence(timeout: 10))
        for _ in 0..<8 where avatar.frame.maxY > inset.frame.minY {
            app.swipeUp()
        }
        XCTAssertLessThanOrEqual(avatar.frame.maxY, inset.frame.minY, "\(name)'s cell still overlaps the bottom action")
        return avatar
    }

    /// Holds an avatar whose whole cell clears the bottom inset (#437).
    func HoldAvatarAboveBottomAction(named name: String) {
        ScrollAvatarAboveBottomAction(named: name).press(forDuration: 1.2)
    }

    func Attach(named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

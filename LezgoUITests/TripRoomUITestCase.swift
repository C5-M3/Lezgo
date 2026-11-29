//
//  TripRoomUITestCase.swift
//  LezgoUITests
//
//  Created by Oky Faishal on 29/11/26.
//

import XCTest

/// Shared setup and gestures for the Trip Room UI suites. A cold simulator asks for location as soon as the room
/// starts sharing it, so the monitor answers that once and each `Launch` taps once to give it a chance to run.
/// Not final by design: `TripRoomStartTripUITests`, `TripRoomExitUITests` and `TripRoomHoldMenuUITests` inherit it.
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
        // The room has loaded, so CoreLocation has had a chance to ask. Tap once to let the interruption monitor
        // answer a prompt that is already up, before the test touches a control it would otherwise consume.
        _ = app.buttons["Add participants"].waitForExistence(timeout: 10)
        app.tap()
    }

    func Attach(named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

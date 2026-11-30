//
//  TripMapSheetUITests.swift
//  LezgoUITests
//
//  Created by Oky Faishal on 30/11/26.
//

import XCTest

/// The bottom card on the trip map (NAV-07, #403). An arrival opens it; when the arrival card goes away, End Trip
/// must leave with it. This is view state driven by a live view model, so a unit test cannot see it.
final class TripMapSheetUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-DebugScreen", "tripMapArrivalCardGone"]
        app.launch()
    }

    /// After a route change moves the destination, the sheet must collapse back to "Show trip actions".
    @MainActor
    func testBottomCardClosesWhenTheArrivalCardGoesAway() throws {
        let endTrip = app.buttons["End Trip"]
        XCTAssertTrue(endTrip.waitForExistence(timeout: 10), "The arrival card never opened the sheet")
        Attach(named: "Open sheet with the arrival card")

        let collapsed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: endTrip)
        wait(for: [collapsed], timeout: 15)

        XCTAssertTrue(app.buttons["Show trip actions"].exists, "The sheet stayed open after the arrival card went")
        Attach(named: "Sheet collapsed after the arrival card went")
    }

    /// MapKit's Apple Maps attribution must sit immediately above the bottom sheet at every sheet height (#473).
    @MainActor
    func testAttributionSitsAboveTheBottomSheetAtEveryHeight() {
        app = XCUIApplication()
        app.launchArguments = ["-DebugScreen", "tripMapLeader"]
        app.launch()

        let inset = app.descendants(matching: .any).matching(identifier: "TripMapAttributionInset").firstMatch
        let sheet = app.descendants(matching: .any).matching(identifier: "TripMapBottomSheet").firstMatch

        XCTAssertTrue(inset.waitForExistence(timeout: 10), "The attribution inset is missing")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "The bottom sheet is missing")
        XCTAssertLessThanOrEqual(
            abs(inset.frame.minY - sheet.frame.minY), 2, "Attribution overlaps the collapsed sheet"
        )
        Attach(named: "Attribution above the collapsed sheet")

        let showActions = app.buttons["Show trip actions"]
        XCTAssertTrue(showActions.waitForExistence(timeout: 10), "The collapsed sheet has no grabber")
        showActions.tap()
        XCTAssertTrue(app.buttons["End Trip"].waitForExistence(timeout: 10), "The sheet did not expand")
        XCTAssertLessThanOrEqual(
            abs(inset.frame.minY - sheet.frame.minY), 2, "Attribution overlaps the expanded sheet"
        )
        Attach(named: "Attribution above the expanded sheet")

        app.buttons["Hide trip actions"].tap()
        XCTAssertTrue(app.buttons["Show trip actions"].waitForExistence(timeout: 10), "The sheet did not collapse")
        XCTAssertLessThanOrEqual(
            abs(inset.frame.minY - sheet.frame.minY), 2, "Attribution overlaps the sheet after collapsing"
        )
        Attach(named: "Attribution above the sheet after collapsing")
    }

    private func Attach(named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

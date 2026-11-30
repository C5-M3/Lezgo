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

    private func Attach(named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

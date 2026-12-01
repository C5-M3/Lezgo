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
    }

    private func Launch(arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
    }

    /// After a route change moves the destination, the sheet must collapse back to "Show trip actions".
    @MainActor
    func testBottomCardClosesWhenTheArrivalCardGoesAway() throws {
        Launch(arguments: ["-DebugScreen", "tripMapArrivalCardGone"])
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
        Launch(arguments: ["-DebugScreen", "tripMapLeader"])

        let inset = app.descendants(matching: .any).matching(identifier: "TripMapAttributionInset").firstMatch
        let sheet = app.descendants(matching: .any).matching(identifier: "TripMapBottomSheet").firstMatch

        XCTAssertTrue(inset.waitForExistence(timeout: 10), "The attribution inset is missing")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "The bottom sheet is missing")
        XCTAssertLessThanOrEqual(
            abs(StableFrame(inset).minY - StableFrame(sheet).minY), 2, "Attribution overlaps the collapsed sheet"
        )
        Attach(named: "Attribution above the collapsed sheet")

        let showActions = app.buttons["Show trip actions"]
        XCTAssertTrue(showActions.waitForExistence(timeout: 10), "The collapsed sheet has no grabber")
        showActions.tap()
        AssertAttributionTracksSheetDuringTransition(inset: inset, sheet: sheet)
        XCTAssertTrue(app.buttons["End Trip"].waitForExistence(timeout: 10), "The sheet did not expand")
        XCTAssertLessThanOrEqual(
            abs(StableFrame(inset).minY - StableFrame(sheet).minY), 2, "Attribution overlaps the expanded sheet"
        )
        Attach(named: "Attribution above the expanded sheet")

        app.buttons["Hide trip actions"].tap()
        AssertAttributionTracksSheetDuringTransition(inset: inset, sheet: sheet)
        XCTAssertTrue(app.buttons["Show trip actions"].waitForExistence(timeout: 10), "The sheet did not collapse")
        XCTAssertLessThanOrEqual(
            abs(StableFrame(inset).minY - StableFrame(sheet).minY), 2, "Attribution overlaps the sheet after collapsing"
        )
        Attach(named: "Attribution above the sheet after collapsing")
    }

    /// Samples inset and sheet frames across the 0.4 s panel spring so a dropped/un-animated inset fails.
    private func AssertAttributionTracksSheetDuringTransition(inset: XCUIElement, sheet: XCUIElement) {
        for sample in 0..<6 {
            Thread.sleep(forTimeInterval: 0.05)
            let insetMinY = inset.frame.minY
            let sheetMinY = sheet.frame.minY
            XCTAssertLessThanOrEqual(
                insetMinY, sheetMinY + 40,
                "Attribution dropped behind the sheet during transition sample \(sample)"
            )
        }
    }

    /// Polls the element's frame until two consecutive reads agree within 1 pt, or a 5 s deadline passes.
    /// On timeout it fails the test rather than returning a still-moving frame.
    private func StableFrame(_ element: XCUIElement) -> CGRect {
        var previous = element.frame
        let deadline = Date().addingTimeInterval(5)
        var settled = false
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
            let current = element.frame
            settled = abs(current.minX - previous.minX) < 1 && abs(current.minY - previous.minY) < 1
                && abs(current.width - previous.width) < 1 && abs(current.height - previous.height) < 1
            if settled { return current }
            previous = current
        }
        XCTAssertTrue(settled, "The frame did not settle within 5 s")
        return previous
    }

    /// The attribution must follow the sheet when the driver drags it, with a warning banner showing (#473).
    @MainActor
    func testAttributionFollowsADragAndStaysAboveTheBanner() {
        Launch(arguments: ["-DebugScreen", "tripMapLeaderSeesMemberOffRoute"])
        let inset = app.descendants(matching: .any).matching(identifier: "TripMapAttributionInset").firstMatch
        let sheet = app.descendants(matching: .any).matching(identifier: "TripMapBottomSheet").firstMatch
        XCTAssertTrue(inset.waitForExistence(timeout: 10), "The attribution inset is missing")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "The bottom sheet is missing")
        let grabber = app.buttons["Show trip actions"]
        XCTAssertTrue(grabber.waitForExistence(timeout: 10), "The collapsed sheet has no grabber")
        let dragStart = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let dragEnd = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -1))
        dragStart.press(forDuration: 0.2, thenDragTo: dragEnd)
        XCTAssertTrue(app.buttons["End Trip"].waitForExistence(timeout: 10), "The sheet did not expand after the drag")
        XCTAssertLessThanOrEqual(
            abs(StableFrame(inset).minY - StableFrame(sheet).minY), 2,
            "Attribution overlaps the sheet after a drag with a warning banner showing"
        )
        Attach(named: "Attribution above the sheet after drag with banner")
    }

    /// At Accessibility XXXL the sheet must not push the attribution off-screen or behind itself (#473).
    @MainActor
    func testAttributionStaysAboveTheSheetAtAccessibilityTextSize() {
        Launch(arguments: ["-DebugScreen", "tripMapLeader", "-DebugTextSize", "accessibility5"])
        let inset = app.descendants(matching: .any).matching(identifier: "TripMapAttributionInset").firstMatch
        let sheet = app.descendants(matching: .any).matching(identifier: "TripMapBottomSheet").firstMatch
        XCTAssertTrue(inset.waitForExistence(timeout: 10), "The attribution inset is missing")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "The bottom sheet is missing")
        app.buttons["Show trip actions"].tap()
        XCTAssertTrue(app.buttons["End Trip"].waitForExistence(timeout: 10), "The sheet did not expand")
        let insetFrame = StableFrame(inset)
        let sheetFrame = StableFrame(sheet)
        XCTAssertLessThanOrEqual(insetFrame.minY, sheetFrame.minY + 2, "Attribution is hidden behind the sheet at XXXL")
        XCTAssertGreaterThanOrEqual(
            insetFrame.minY, app.frame.minY + 140 - 1,
            "Attribution is pushed into the top clearance at XXXL"
        )
        Attach(named: "Attribution above the sheet at accessibility XXXL")
    }

    private func Attach(named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

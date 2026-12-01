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
    /// Mirrors `TripMapView.AttributionInset.bottomPadding`.
    private static let sheetBottomPadding: CGFloat = 25
    /// Mirrors `TripMapView.AttributionInset.attributionClearance`.
    private static let attributionClearance: CGFloat = 44

    private var app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// After a route change moves the destination, the sheet must collapse back to "Show trip actions".
    @MainActor
    func testBottomCardClosesWhenTheArrivalCardGoesAway() throws {
        Launch(arguments: ["-DebugScreen", "tripMapArrivalCardGone"])
        let endTrip = app.buttons["End Trip"]
        XCTAssertTrue(endTrip.waitForExistence(timeout: 10), "The arrival card never opened the sheet")
        let inset = Element("TripMapAttributionInset")
        let sheet = Element("TripMapBottomSheet")
        let topCards = Element("TripMapTopCards")
        let cameraControls = Element("TripMapCameraControls")
        XCTAssertTrue(inset.waitForExistence(timeout: 10), "The attribution inset is missing")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "The bottom sheet is missing")
        XCTAssertTrue(topCards.waitForExistence(timeout: 10), "The top cards are missing")
        XCTAssertTrue(cameraControls.waitForExistence(timeout: 10), "The camera controls are missing")
        let frames = StableFrames([inset, sheet, topCards, cameraControls])
        XCTAssertLessThanOrEqual(
            abs(frames[0].minY - frames[1].minY), 2, "Attribution overlaps the open arrival sheet"
        )
        AssertSheetAnchoredToBottom(frames[1], insetFrame: frames[0])
        XCTAssertGreaterThanOrEqual(
            frames[3].minY, frames[2].maxY - 1, "Camera controls overlap the arrival top card"
        )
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

        let inset = Element("TripMapAttributionInset")
        let sheet = Element("TripMapBottomSheet")
        let topCards = Element("TripMapTopCards")
        let cameraControls = Element("TripMapCameraControls")

        XCTAssertTrue(inset.waitForExistence(timeout: 10), "The attribution inset is missing")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "The bottom sheet is missing")
        XCTAssertTrue(topCards.waitForExistence(timeout: 10), "The top cards are missing")
        XCTAssertTrue(cameraControls.waitForExistence(timeout: 10), "The camera controls are missing")

        let collapsed = StableFrames([inset, sheet, topCards, cameraControls])
        XCTAssertLessThanOrEqual(abs(collapsed[0].minY - collapsed[1].minY), 2, "Attribution overlaps collapsed sheet")
        AssertSheetAnchoredToBottom(collapsed[1], insetFrame: collapsed[0])
        XCTAssertGreaterThanOrEqual(
            collapsed[3].minY, collapsed[2].maxY - 1, "Camera controls overlap top cards when collapsed"
        )
        Attach(named: "Attribution above the collapsed sheet")

        let showActions = app.buttons["Show trip actions"]
        XCTAssertTrue(showActions.waitForExistence(timeout: 10), "The collapsed sheet has no grabber")
        showActions.tap()
        XCTAssertTrue(app.buttons["End Trip"].waitForExistence(timeout: 10), "The sheet did not expand")
        let expanded = StableFrames([inset, sheet, topCards, cameraControls])
        XCTAssertLessThanOrEqual(abs(expanded[0].minY - expanded[1].minY), 2, "Attribution overlaps expanded sheet")
        AssertSheetAnchoredToBottom(expanded[1], insetFrame: expanded[0])
        XCTAssertGreaterThanOrEqual(
            expanded[3].minY, expanded[2].maxY - 1, "Camera controls overlap top cards when expanded"
        )
        Attach(named: "Attribution above the expanded sheet")

        app.buttons["Hide trip actions"].tap()
        XCTAssertTrue(app.buttons["Show trip actions"].waitForExistence(timeout: 10), "The sheet did not collapse")
        let recollapsed = StableFrames([inset, sheet, topCards, cameraControls])
        XCTAssertLessThanOrEqual(
            abs(recollapsed[0].minY - recollapsed[1].minY), 2, "Attribution overlaps the sheet after collapsing"
        )
        AssertSheetAnchoredToBottom(recollapsed[1], insetFrame: recollapsed[0])
        XCTAssertGreaterThanOrEqual(
            recollapsed[3].minY, recollapsed[2].maxY - 1, "Camera controls overlap top cards after collapsing"
        )
        Attach(named: "Attribution above the sheet after collapsing")
    }

    /// The attribution must follow the sheet when the driver drags it, with a warning banner showing (#473).
    @MainActor
    func testAttributionFollowsADragAndStaysAboveTheBanner() {
        Launch(arguments: ["-DebugScreen", "tripMapLeaderSeesMemberOffRoute"])
        let inset = Element("TripMapAttributionInset")
        let sheet = Element("TripMapBottomSheet")
        let topCards = Element("TripMapTopCards")
        let cameraControls = Element("TripMapCameraControls")
        let alertBanner = Element("TripMapAlertBanner")
        XCTAssertTrue(inset.waitForExistence(timeout: 10), "The attribution inset is missing")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "The bottom sheet is missing")
        XCTAssertTrue(topCards.waitForExistence(timeout: 10), "The top cards are missing")
        XCTAssertTrue(cameraControls.waitForExistence(timeout: 10), "The camera controls are missing")
        XCTAssertTrue(alertBanner.waitForExistence(timeout: 12), "The warning banner never appeared")

        let grabber = app.buttons["Show trip actions"]
        XCTAssertTrue(grabber.waitForExistence(timeout: 10), "The collapsed sheet has no grabber")
        let dragStart = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let dragEnd = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -1))
        dragStart.press(forDuration: 0.2, thenDragTo: dragEnd)
        XCTAssertTrue(app.buttons["End Trip"].waitForExistence(timeout: 10), "The sheet did not expand after the drag")
        let expanded = StableFrames([inset, sheet, topCards, cameraControls])
        XCTAssertLessThanOrEqual(
            abs(expanded[0].minY - expanded[1].minY), 2,
            "Attribution overlaps the sheet after a drag with a warning banner showing"
        )
        XCTAssertGreaterThanOrEqual(
            expanded[0].minY - Self.attributionClearance, expanded[2].maxY - 2,
            "Attribution overlaps the warning banner after expanding"
        )
        AssertSheetAnchoredToBottom(expanded[1], insetFrame: expanded[0])
        XCTAssertGreaterThanOrEqual(
            expanded[3].minY, expanded[2].maxY - 1, "Camera controls overlap the turn card or warning banner"
        )
        Attach(named: "Attribution above the sheet after drag with banner")

        let collapseGrabber = app.buttons["Hide trip actions"]
        XCTAssertTrue(collapseGrabber.waitForExistence(timeout: 10), "The expanded sheet has no collapse grabber")
        let collapseStart = collapseGrabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let collapseEnd = collapseGrabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 2.0))
        collapseStart.press(forDuration: 0.2, thenDragTo: collapseEnd)
        XCTAssertTrue(
            app.buttons["Show trip actions"].waitForExistence(timeout: 10),
            "The sheet did not collapse after dragging down"
        )
        let collapsed = StableFrames([inset, sheet, topCards, cameraControls])
        XCTAssertLessThanOrEqual(
            abs(collapsed[0].minY - collapsed[1].minY), 2,
            "Attribution did not follow the sheet down after collapsing"
        )
        AssertSheetAnchoredToBottom(collapsed[1], insetFrame: collapsed[0])
        XCTAssertGreaterThanOrEqual(
            collapsed[3].minY, collapsed[2].maxY - 1, "Camera controls overlap top cards after collapsing drag"
        )
    }

    /// At Accessibility XXXL the sheet must not push the attribution off-screen or behind itself (#473).
    @MainActor
    func testAttributionStaysAboveTheSheetAtAccessibilityTextSize() {
        Launch(arguments: ["-DebugScreen", "tripMapLeader", "-DebugTextSize", "accessibility5"])
        let inset = Element("TripMapAttributionInset")
        let sheet = Element("TripMapBottomSheet")
        let topCards = Element("TripMapTopCards")
        XCTAssertTrue(inset.waitForExistence(timeout: 10), "The attribution inset is missing")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "The bottom sheet is missing")
        XCTAssertTrue(topCards.waitForExistence(timeout: 10), "The top cards are missing")

        let collapsed = StableFrames([inset, sheet, topCards])
        XCTAssertLessThanOrEqual(
            abs(collapsed[0].minY - collapsed[1].minY), 2,
            "Attribution is misaligned with the collapsed sheet at XXXL"
        )
        AssertSheetAnchoredToBottom(collapsed[1], insetFrame: collapsed[0])

        app.buttons["Show trip actions"].tap()
        XCTAssertTrue(app.buttons["End Trip"].waitForExistence(timeout: 10), "The sheet did not expand")
        let frames = StableFrames([inset, sheet, topCards])
        let insetFrame = frames[0]
        let sheetFrame = frames[1]
        let topCardsFrame = frames[2]
        XCTAssertLessThanOrEqual(
            abs(insetFrame.minY - sheetFrame.minY), 2,
            "Attribution is misaligned or hidden behind the sheet at XXXL"
        )
        XCTAssertGreaterThanOrEqual(
            sheetFrame.minY, topCardsFrame.maxY - 1, "Sheet overlaps the turn card at XXXL"
        )
        XCTAssertGreaterThanOrEqual(
            insetFrame.minY - Self.attributionClearance, topCardsFrame.maxY - 2,
            "Attribution area is pushed behind the turn card at XXXL"
        )
        AssertSheetAnchoredToBottom(sheetFrame, insetFrame: insetFrame)
        Attach(named: "Attribution above the sheet at accessibility XXXL")
    }

    /// In landscape the attribution must stay aligned above the sheet and clear of top cards (#473).
    @MainActor
    func testAttributionStaysAboveTheSheetInLandscape() throws {
        addTeardownBlock {
            await MainActor.run {
                XCUIDevice.shared.orientation = .portrait
            }
        }
        Launch(arguments: ["-DebugScreen", "tripMapLeader"])

        let inset = Element("TripMapAttributionInset")
        let sheet = Element("TripMapBottomSheet")
        let topCards = Element("TripMapTopCards")
        XCTAssertTrue(inset.waitForExistence(timeout: 10), "The attribution inset is missing")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "The bottom sheet is missing")
        XCTAssertTrue(topCards.waitForExistence(timeout: 10), "The top cards are missing")

        XCUIDevice.shared.orientation = .landscapeLeft
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline, app.frame.width <= app.frame.height {
            Thread.sleep(forTimeInterval: 0.1)
        }
        try XCTSkipIf(
            app.frame.width <= app.frame.height,
            "This device is locked to portrait (UISupportedInterfaceOrientations)"
        )

        let collapsed = StableFrames([inset, sheet, topCards])
        XCTAssertLessThanOrEqual(
            abs(collapsed[0].minY - collapsed[1].minY), 2,
            "Attribution overlaps the collapsed sheet in landscape"
        )
        XCTAssertGreaterThanOrEqual(
            collapsed[0].minY - Self.attributionClearance, collapsed[2].maxY - 2,
            "Attribution overlaps top cards in landscape"
        )
        AssertSheetAnchoredToBottom(collapsed[1], insetFrame: collapsed[0])
        Attach(named: "Attribution above the collapsed sheet in landscape")

        let showActions = app.buttons["Show trip actions"]
        XCTAssertTrue(showActions.waitForExistence(timeout: 10), "The collapsed sheet has no grabber in landscape")
        showActions.tap()
        XCTAssertTrue(app.buttons["End Trip"].waitForExistence(timeout: 10), "The sheet did not expand in landscape")
        let expanded = StableFrames([inset, sheet, topCards])
        XCTAssertLessThanOrEqual(
            abs(expanded[0].minY - expanded[1].minY), 2,
            "Attribution overlaps the expanded sheet in landscape"
        )
        XCTAssertGreaterThanOrEqual(
            expanded[0].minY - Self.attributionClearance, expanded[2].maxY - 2,
            "Attribution overlaps top cards when expanded in landscape"
        )
        AssertSheetAnchoredToBottom(expanded[1], insetFrame: expanded[0])
        Attach(named: "Attribution above the expanded sheet in landscape")
    }
}

extension TripMapSheetUITests {
    private func Launch(arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
    }

    private func Element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func AssertSheetAnchoredToBottom(_ sheetFrame: CGRect, insetFrame: CGRect) {
        XCTAssertLessThanOrEqual(
            abs(sheetFrame.maxY - (insetFrame.maxY - Self.sheetBottomPadding)), 4,
            "Bottom sheet floated away from bottom padding"
        )
        XCTAssertGreaterThanOrEqual(
            sheetFrame.maxY, app.frame.maxY - 70, "Bottom sheet is too high above the bottom of the screen"
        )
    }

    /// Polls all elements together until two consecutive non-empty reads agree within 1 pt, or a 5 s deadline passes.
    private func StableFrames(_ elements: [XCUIElement]) -> [CGRect] {
        var previous = elements.map(\.frame)
        let deadline = Date().addingTimeInterval(5)
        var settled = false
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
            let current = elements.map(\.frame)
            settled = zip(previous, current).allSatisfy { old, new in
                !new.isEmpty
                    && abs(new.minX - old.minX) < 1 && abs(new.minY - old.minY) < 1
                    && abs(new.width - old.width) < 1 && abs(new.height - old.height) < 1
            }
            if settled { return current }
            previous = current
        }
        XCTAssertTrue(settled, "The frames did not settle within 5 s")
        return previous
    }

    private func Attach(named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

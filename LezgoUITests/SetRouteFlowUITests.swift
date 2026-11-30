//
//  SetRouteFlowUITests.swift
//  LezgoUITests
//
//  Created by Farrell Sudjatmiko on 28/10/26.
//

import XCTest

final class SetRouteFlowUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// Opens the real Set Route planner through a debug-only launch argument. The earlier `-ui-testing-set-route-map`
    /// argument opened `SetRouteMapView`, so none of these tests reached `SetRouteView`.
    private func LaunchSetRoute(withStop: Bool = false) {
        app.launchArguments = ["-DebugScreen", withStop ? "setRouteWithStop" : "setRoute"]
        app.launch()
    }

    // MARK: - SetRouteView Inline Search Flow

    @MainActor
    func testSetRouteViewPresentsSearchOnAppear() throws {
        LaunchSetRoute()

        // Given SetRouteView appears with no destinations,
        // it starts in search mode with title "Route Plan"
        let routePlanTitle = app.staticTexts["Route Plan"]
        XCTAssertTrue(routePlanTitle.waitForExistence(timeout: 5), "Expected 'Route Plan' header on appear")

        // Search text field placeholder "Where to?"
        let searchField = app.textFields["Where to?"]
        XCTAssertTrue(searchField.exists, "Expected search text field in RoutePlanCard")

        // Back button exists to cancel / go back
        let backButton = app.buttons["Back"]
        XCTAssertTrue(backButton.exists, "Expected Back button")
    }

    @MainActor
    func testSetRouteViewDisplaysStartingPointAndDestinations() throws {
        LaunchSetRoute(withStop: true)

        // The planner is open with a stop saved and no active selection
        let startPoint = app.buttons["Tunjungan Plaza"]
        XCTAssertTrue(startPoint.waitForExistence(timeout: 5), "Expected the planned start point on screen")

        // The Add Stop row is the action that adds another stop; it only appears when a destination is planned
        let addStopButton = app.buttons["Add Stop"]
        XCTAssertTrue(
            addStopButton.waitForExistence(timeout: 5),
            "Expected Add Stop button when a stop is planned"
        )

        let addStopButtons = app.buttons.matching(NSPredicate(format: "label == %@", "Add Stop"))
        XCTAssertEqual(addStopButtons.count, 1, "Expected exactly one Add Stop button")

        let legacyAddStopButton = app.buttons.matching(
            NSPredicate(format: "label == %@", "+ Add Stop")
        ).firstMatch
        XCTAssertFalse(legacyAddStopButton.exists, "Expected the legacy + Add Stop button to be absent")
    }

    @MainActor
    func testTappingStartingPointActivatesSearchForStart() throws {
        LaunchSetRoute()

        let routePlanTitle = app.staticTexts["Route Plan"]
        XCTAssertTrue(routePlanTitle.waitForExistence(timeout: 5))

        let startPointRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@", "Current Location", "Starting Point")
        ).firstMatch
        if startPointRow.waitForExistence(timeout: 3) {
            startPointRow.tap()

            let searchStartField = app.textFields["Search starting point"]
            XCTAssertTrue(searchStartField.waitForExistence(timeout: 3), "Expected search starting point field")
        }
    }
}

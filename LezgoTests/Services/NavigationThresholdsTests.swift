//
//  NavigationThresholdsTests.swift
//  LezgoTests
//

import Foundation
import Testing
@testable import Lezgo

/// Characterization guards for the navigation thresholds (`specs/UserStories.md` → US-06, "Footprint"). A drift in
/// any of these values changes guidance while driving, so the numbers are pinned here instead of living only in the
/// services. No service behavior is changed by this suite.
struct NavigationThresholdsTests {
    private typealias Fixtures = TripMapFixtures
    private static let origin = Coordinate(latitude: -7.2700, longitude: 112.7300)

    /// A point `east` and `north` metres from the origin.
    private static func Point(east: Double, north: Double) -> Coordinate {
        let metresPerDegreeEast = 111_320 * cos(origin.latitude * .pi / 180)
        return Coordinate(
            latitude: origin.latitude + north / 111_320,
            longitude: origin.longitude + east / metresPerDegreeEast
        )
    }

    private static let start = Point(east: 0, north: 0)
    private static let end = Point(east: 0, north: 400)
    private static let member = Point(east: 100, north: 200)
    /// A road due north from the member: its first leg agrees with a course of 0° and turns back against 180°.
    private static let northRoad = [member, Point(east: 100, north: 300)]

    private static func State() -> TripState {
        var state = Fixtures.State(cars: [
            Fixtures.Car(id: Fixtures.agusID, name: "Agus"),
            Fixtures.Car(id: Fixtures.budiID, name: "Budi")
        ])
        state.participants[0].coordinate = end
        state.route?.polyline = [start, end]
        return state
    }

    @Test func ShortcutAndWayBackThresholdsArePinned() {
        #expect(TripMapFootprint.loopRatio == 1.5)
        #expect(TripMapFootprint.shortcutMinimumDistance == 200)
        #expect(TripMapFootprint.shortcutCheckInterval == 15)
        #expect(TripMapFootprint.shortcutSaving == 250)
        #expect(TripMapWayBackPlanner.placeSpacing == 150)
        #expect(TripMapWayBackPlanner.uTurnPenalty == 500)
    }

    /// The U-turn penalty is added to the road length only when the road starts against the car's course
    /// (`TripMapWayBackPlanner.swift:59-60`), so a shortest-road choice does not send a driver straight back into
    /// traffic. Checked through `Best`, the planner's public decision, without exposing its private scoring helper.
    @Test func ARoadAgainstTheCourseCarriesTheUTurnPenalty() async throws {
        let directions = MockDirectionsService(results: [])
        directions.roads = { _ in Self.northRoad }
        let planner = TripMapWayBackPlanner(directionsService: directions)
        let state = Self.State()
        let roadLength = try #require(PathTurns.LengthsAlong(Self.northRoad).last)

        let aligned = await planner.Best(from: Self.member, course: 0, joiningAfter: 0, in: state)
        let turningBack = await planner.Best(from: Self.member, course: 180, joiningAfter: 0, in: state)

        let alignedLength = try #require(aligned?.length)
        let turningBackLength = try #require(turningBack?.length)
        #expect(abs(alignedLength - roadLength) < 0.001)
        #expect(abs(turningBackLength - (roadLength + TripMapWayBackPlanner.uTurnPenalty)) < 0.001)
    }
}

//
//  TripMapCheckpointProgressTests.swift
//  LezgoTests
//

import Foundation
import Testing
@testable import Lezgo

struct TripMapCheckpointProgressTests {
    private typealias Fixtures = TripMapFixtures
    private static let metresPerDegree = 111_320.0

    private static func Along(_ metres: Double) -> Coordinate {
        Coordinate(latitude: metres / metresPerDegree, longitude: 0)
    }

    private static func Stop(_ order: Int, _ kind: WaypointKind, _ name: String, at metres: Double) -> Waypoint {
        Waypoint(
            id: UUID(), tripID: Fixtures.tripID, orderIndex: order, kind: kind, name: name,
            coordinate: Along(metres)
        )
    }

    private static func State() -> TripState {
        let waypoints = [
            Stop(0, .start, "Start", at: 0),
            Stop(1, .checkpoint, "First", at: 100),
            Stop(2, .checkpoint, "Second", at: 200),
            Stop(3, .destination, "End", at: 300)
        ]
        var state = Fixtures.State(waypoints: waypoints, currentWaypointIndex: 1)
        state.route?.polyline = waypoints.map(\.coordinate)
        return state
    }

    @Test func TwoCheckpointsInOneDriveAdvanceToTheLastOne() {
        let state = Self.State()
        var progress = TripMapCheckpointProgress()
        _ = progress.Update(state, leaderCoordinate: Self.Along(0))

        let next = progress.Update(state, leaderCoordinate: Self.Along(250))

        #expect(next == 3)
    }
}

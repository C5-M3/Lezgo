//
//  FormationAlertDetectorDestinationTests.swift
//  LezgoTests
//

import Testing
@testable import Lezgo

/// Destination regressions for the US-06 formation alerts (`specs/UserStories.md`). The state and alert helpers are
/// shared with `FormationAlertDetectorTests`; here the leader turns past the end or the route loops back near its
/// start.
struct FormationAlertDetectorDestinationTests {
    private static let metresPerDegree = 111_320.0
    private static let checkpointAlongRoute = 0.01 * metresPerDegree

    private let detectorTests = FormationAlertDetectorTests()

    /// A point `east` metres east and `north` metres north of the route start.
    private static func Point(east: Double, north: Double) -> Coordinate {
        Coordinate(latitude: north / metresPerDegree, longitude: east / metresPerDegree)
    }

    @Test func MemberParkedByTheDestinationWithATurningLeaderHasNoOffRouteAlert() {
        // Agus turned north-east after the final leg, so his footprint has no point at the destination and Budi
        // projects onto it before its end. Budi is inside the arrival radius, so he keeps the quiet map and
        // "I've Arrived" instead of an off-route banner.
        let parked = Self.Point(east: Self.checkpointAlongRoute + 200, north: Self.checkpointAlongRoute + 30)
        let leader = Self.Point(east: Self.checkpointAlongRoute + 200, north: Self.checkpointAlongRoute + 200)
        let readings = [0.0, 5].map { seconds -> TripState in
            var state = detectorTests.State(
                at: seconds,
                budi: parked,
                agus: leader,
                currentWaypointIndex: 2
            )
            state.trail = [
                FormationAlertDetectorTests.Along(0),
                FormationAlertDetectorTests.Along(Self.checkpointAlongRoute),
                Self.Point(east: Self.checkpointAlongRoute, north: Self.checkpointAlongRoute - 30)
            ]
            return state
        }

        #expect(detectorTests.Alert(after: readings) == .none)
    }

    @Test func CarNearAnEarlierLoopLegIsNotPastTheDestination() {
        // The last leg loops back east just north of the start. Budi is 60 m off the initial leg, but his bearing
        // from the destination projects 210 m along that last leg. He has not reached the end, so the way back is
        // still there and the banner must stay off route.
        let destination = Self.Point(east: 0, north: 200)
        let readings = [0.0, 5].map { seconds -> TripState in
            var state = detectorTests.State(
                at: seconds,
                budi: Self.Point(east: 210, north: 60),
                agus: destination,
                currentWaypointIndex: 2
            )
            state.waypoints[2].coordinate = destination
            state.route?.polyline = [
                Self.Point(east: 0, north: 0),
                Self.Point(east: Self.checkpointAlongRoute, north: 0),
                Self.Point(east: Self.checkpointAlongRoute, north: 200),
                Self.Point(east: -200, north: 200),
                destination
            ]
            return state
        }

        #expect(detectorTests.Alert(after: readings) == .offRoute)
    }
}

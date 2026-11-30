//
//  TripMapViewModelRerouteFailureTests.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 05/11/26.
//

import Foundation
import Testing
@testable import Lezgo

/// "Couldn't update the route. Trying again." on the leader's phone (`specs/UserStories.md` → US-06).
struct TripMapViewModelRerouteFailureTests {
    private typealias Fixtures = TripMapFixtures

    /// About 150 m north of the start, away from the route.
    private static let offRoute = Coordinate(
        latitude: Fixtures.startPoint.coordinate.latitude + 0.00136,
        longitude: Fixtures.startPoint.coordinate.longitude
    )

    private func State(onRoute: Bool = false, secondsAgo: Double, routeVersion: Int = 1) -> TripState {
        var agus = Fixtures.Car(id: Fixtures.agusID, name: "Agus", lastSeenSecondsAgo: secondsAgo)
        agus.coordinate = onRoute ? Fixtures.startPoint.coordinate : Self.offRoute
        var state = Fixtures.State(cars: [agus, Fixtures.Car(id: Fixtures.budiID, name: "Budi")])
        state.trip.routeVersion = routeVersion
        state.route?.version = routeVersion
        return state
    }

    @Test func AFailedRerouteIsReportedOnTheLeadersPhone() async throws {
        let viewModel = TripMapViewModel(
            tripID: Fixtures.tripID,
            myParticipantID: Fixtures.agusID,
            tripService: MockTripService(states: [State(secondsAgo: 10), State(secondsAgo: 4)]),
            navigator: MockTripMapNavigator(results: [.success(Fixtures.Guidance())]),
            streetNameService: MockStreetNameService(),
            directionsService: MockDirectionsService(results: [.failure(.init())]),
            clock: { Fixtures.now }
        )

        // `Start()` returns once the reroute has handled every state, so its result is known here.
        await viewModel.Start()

        let reroute = try #require(viewModel.reroute)
        #expect(reroute.hasFailed)
        #expect(viewModel.noticeBanner == .rerouteFailed)
    }

    /// A stale off-route state waiting behind a held request is dropped when a newer on-route state arrives, so the
    /// group is not rerouted for a road the leader has already left (`.bufferingNewest(1)`).
    @Test func OnlyTheNewestStateWaitsWhileARerouteRequestIsHeld() async throws {
        let states = [
            State(secondsAgo: 30), State(secondsAgo: 14),
            State(secondsAgo: 30, routeVersion: 2), State(secondsAgo: 14, routeVersion: 2),
            State(onRoute: true, secondsAgo: 0, routeVersion: 2)
        ]
        let directions = MockDirectionsService(results: [.success([Self.offRoute, Fixtures.destination.coordinate])])
        directions.holdsRequests = true
        let viewModel = TripMapViewModel(
            tripID: Fixtures.tripID, myParticipantID: Fixtures.agusID,
            tripService: MockTripService(states: states),
            navigator: MockTripMapNavigator(results: [.success(Fixtures.Guidance())]),
            streetNameService: MockStreetNameService(),
            directionsService: directions, clock: { Fixtures.now }
        )
        let open = Task { await viewModel.Start() }

        for _ in 0..<1_000 where directions.requestedPoints.count < 1 || viewModel.state != states.last {
            await Task.yield()
        }
        directions.ReleaseRequests()
        await open.value
        // The stale version-2 states are behind the held request; any reroute they cause follows that request.
        for _ in 0..<50 where directions.requestedPoints.count < 2 {
            try? await Task.sleep(for: .milliseconds(10))
        }

        #expect(directions.requestedPoints.count == 1)
    }
}

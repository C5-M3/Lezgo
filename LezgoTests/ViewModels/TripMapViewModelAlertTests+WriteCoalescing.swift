//
//  TripMapViewModelAlertTests+WriteCoalescing.swift
//  LezgoTests
//

import Foundation
import Testing
@testable import Lezgo

/// The saves that follow a trip update: they run beside guidance and coalesce per kind, so a slow request neither
/// holds another write nor queues the same write twice.
private enum WriteCoalescingFixtures {
    typealias Fixtures = TripMapFixtures
    static let metre = 1 / 111_320.0
    static let onRoute = Fixtures.startPoint.coordinate
    static let offRoute = Coordinate(latitude: onRoute.latitude + 0.00136, longitude: onRoute.longitude)
    static let corner = Coordinate(latitude: -7.2700, longitude: 112.7300)
    static let lost = Coordinate(latitude: corner.latitude, longitude: corner.longitude - 300 * metre)
    static let wayBack = [lost, corner]
}

extension TripMapViewModelAlertTests {
    private typealias Support = WriteCoalescingFixtures

    private func MemberState(budi: Coordinate, secondsAgo: Double) -> TripState {
        var budiCar = TripMapFixtures.Car(
            id: TripMapFixtures.budiID, name: "Budi", lastSeenSecondsAgo: secondsAgo
        )
        budiCar.coordinate = budi
        return TripMapFixtures.State(cars: [
            TripMapFixtures.Car(id: TripMapFixtures.agusID, name: "Agus"), budiCar
        ])
    }

    private func LeaderState(agus: Coordinate) -> TripState {
        var agusCar = TripMapFixtures.Car(id: TripMapFixtures.agusID, name: "Agus")
        agusCar.coordinate = agus
        return TripMapFixtures.State(cars: [
            agusCar, TripMapFixtures.Car(id: TripMapFixtures.budiID, name: "Budi")
        ])
    }

    private func WayBackState(budi: Coordinate, secondsAgo: Double) -> TripState {
        var agus = TripMapFixtures.Car(id: TripMapFixtures.agusID, name: "Agus")
        agus.coordinate = Support.corner
        var budiCar = TripMapFixtures.Car(id: TripMapFixtures.budiID, name: "Budi", lastSeenSecondsAgo: secondsAgo)
        budiCar.coordinate = budi
        var state = TripMapFixtures.State(cars: [agus, budiCar])
        state.route?.polyline = [Support.corner, TripMapFixtures.destination.coordinate]
        return state
    }

    private func OpenMap(
        _ service: MockTripService,
        me: UUID,
        navigator: MockTripMapNavigator,
        directions: MockDirectionsService? = nil
    ) -> TripMapViewModel {
        TripMapViewModel(
            tripID: TripMapFixtures.tripID, myParticipantID: me, tripService: service,
            navigator: navigator, streetNameService: MockStreetNameService(),
            directionsService: directions, clock: { TripMapFixtures.now }
        )
    }

    /// MapKit's turn is asked for while the way-back lookup is still held (r3-1).
    @Test func GuidanceIsAskedWhileTheWayBackLookupIsHeld() async {
        let directions = MockDirectionsService(results: [.success(Support.wayBack)])
        directions.holdsRequests = true
        let navigator = MockTripMapNavigator(results: [.success(TripMapFixtures.Guidance())])
        let service = MockTripService(states: [
            WayBackState(budi: Support.lost, secondsAgo: 10),
            WayBackState(budi: Support.lost, secondsAgo: 4)
        ])
        let viewModel = OpenMap(service, me: TripMapFixtures.budiID, navigator: navigator, directions: directions)
        let open = Task { await viewModel.Start() }

        for _ in 0..<10_000 where directions.requestedPoints.isEmpty { await Task.yield() }
        for _ in 0..<10_000 where navigator.requestedPositions.count < 2 { await Task.yield() }

        // The second guidance request did not wait for directions, which are still held.
        #expect(navigator.requestedPositions.count == 2)

        directions.ReleaseRequests()
        await open.value
    }

    /// A local detection is queued before waiting for guidance (r3-2).
    @Test func TheCheckpointIsSavedWhileAGuidanceRequestIsHeld() async {
        let navigator = MockTripMapNavigator(results: [.success(TripMapFixtures.Guidance())])
        let gate = AlertSaveGate()
        navigator.whileRequestingGuidance = { await gate.Hold() }
        let service = MockTripService(states: [LeaderState(agus: TripMapFixtures.checkpoint.coordinate)])
        let viewModel = OpenMap(service, me: TripMapFixtures.agusID, navigator: navigator)
        let open = Task { await viewModel.Start() }

        await gate.WaitForSave()
        for _ in 0..<10_000 where service.advancedCheckpointIndexes.isEmpty { await Task.yield() }

        #expect(service.advancedCheckpointIndexes == [2])

        gate.Release()
        await open.value
    }

    /// The same way back is not queued again while its first save is on its way (r3-3).
    @Test func OneWayBackIsSavedWhileTheFirstSaveIsHeld() async {
        let service = MockTripService(states: [
            WayBackState(budi: Support.lost, secondsAgo: 10),
            WayBackState(budi: Support.lost, secondsAgo: 4),
            WayBackState(budi: Support.lost, secondsAgo: 3),
            WayBackState(budi: Support.lost, secondsAgo: 2)
        ])
        let gate = AlertSaveGate()
        service.whileSavingWayBack = { await gate.Hold() }
        let navigator = MockTripMapNavigator(results: [.success(TripMapFixtures.Guidance())])
        let viewModel = OpenMap(
            service, me: TripMapFixtures.budiID, navigator: navigator,
            directions: MockDirectionsService(results: [.success(Support.wayBack)])
        )
        let open = Task { await viewModel.Start() }

        await gate.WaitForSave()
        for _ in 0..<10_000 where navigator.requestedPositions.count < 4 { await Task.yield() }

        gate.Release()
        await open.value

        #expect(service.savedWayBacks == [Support.wayBack])
    }

    /// Returning to the road sends the alert clear while the first save is still pending (r3-4).
    @Test func TheClearIsSavedWhileTheOffRouteSaveIsStillOnItsWay() async {
        let service = MockTripService(states: [
            MemberState(budi: Support.offRoute, secondsAgo: 30),
            MemberState(budi: Support.offRoute, secondsAgo: 14),
            MemberState(budi: Support.onRoute, secondsAgo: 1)
        ])
        let gate = AlertSaveGate()
        service.whileSavingAlert = { await gate.Hold() }
        let navigator = MockTripMapNavigator(results: [.success(TripMapFixtures.Guidance())])
        let viewModel = OpenMap(service, me: TripMapFixtures.budiID, navigator: navigator)
        let open = Task { await viewModel.Start() }

        await gate.WaitForSave()
        for _ in 0..<10_000 where navigator.requestedPositions.count < 3 { await Task.yield() }

        gate.Release()
        await open.value

        #expect(service.savedAlerts == [.offRoute, .none])
    }

    /// Leaving the way back sends a clear while its first save is still pending (r3-5).
    @Test func LeavingTheWayBackClearsItWhileTheFirstSaveIsHeld() async {
        let service = MockTripService(states: [
            WayBackState(budi: Support.lost, secondsAgo: 10),
            WayBackState(budi: Support.lost, secondsAgo: 4),
            WayBackState(budi: Support.corner, secondsAgo: 1)
        ])
        let gate = AlertSaveGate()
        service.whileSavingWayBack = { await gate.Hold() }
        let navigator = MockTripMapNavigator(results: [.success(TripMapFixtures.Guidance())])
        let viewModel = OpenMap(
            service, me: TripMapFixtures.budiID, navigator: navigator,
            directions: MockDirectionsService(results: [.success(Support.wayBack)])
        )
        let open = Task { await viewModel.Start() }

        await gate.WaitForSave()
        for _ in 0..<10_000 where navigator.requestedPositions.count < 3 { await Task.yield() }

        gate.Release()
        await open.value

        #expect(service.savedWayBacks == [Support.wayBack, []])
    }

    /// A failed checkpoint from an old route is never retried on a new one (r3-6).
    @Test func CheckpointRetryFromAnOldRouteIsDropped() {
        let viewModel = OpenMap(
            MockTripService(states: []), me: TripMapFixtures.agusID,
            navigator: MockTripMapNavigator(results: [.success(TripMapFixtures.Guidance())])
        )
        viewModel.state = LeaderState(agus: TripMapFixtures.checkpoint.coordinate)
        viewModel.checkpointRetry = CheckpointWrite(waypointIndex: 2, routeVersion: 1)

        #expect(viewModel.CheckpointToPass(routeVersion: 2) == nil)
        #expect(viewModel.checkpointRetry == nil)
    }
}

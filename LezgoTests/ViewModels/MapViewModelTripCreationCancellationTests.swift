//
//  MapViewModelTripCreationCancellationTests.swift
//  LezgoTests
//

import CoreLocation
import MapKit
import Testing
@testable import Lezgo

/// Back and repeated Save around an in-flight create (reviews r1-1 through r3-4).
extension MapViewModelTripCreationTests {
    /// A committed trip is never thrown away just because Back started a newer create while the service was still
    /// answering. The second create sees the first task's session and leaves it in place (review r3-2).
    @Test func BackThenSaveAgainKeepsTheCommittedTrip() async throws {
        let first = MockTripService(states: [Fixtures.State()])
        let gate = CreateTripGate()
        first.whileCreatingTrip = { await gate.wait() }
        let storage = FakeActiveTripStorage()
        let viewModel = MapViewModel(tripService: first, activeTripStorage: storage)
        SetValidRoute(viewModel)

        let firstTask = viewModel.StartCreateTrip(using: first)
        await gate.entered()
        #expect(viewModel.isCreatingTrip)

        viewModel.CancelCreateTrip()
        viewModel.clearDestinationSearch()
        SetValidRoute(viewModel) // Back clears the planner; Save again starts from a newly planned route.
        let secondTask = viewModel.StartCreateTrip(using: InMemoryTripService())
        #expect(viewModel.isCreatingTrip) // Busy while the second task waits on the first (review r3-4).

        gate.open()
        _ = await firstTask.value
        _ = await secondTask.value

        let committedID = try #require(viewModel.createdSession?.state.trip.id)
        #expect(committedID == Fixtures.tripID)
        #expect(storage.storedSummary?.tripID == committedID)
        #expect(viewModel.isCreatingTrip == false)
        #expect(viewModel.errorMessage == nil)
    }

    /// Back → Save again on the same service: the first create already won the seat, so the second must not send a
    /// create that fails with `alreadyInTrip` and hides the first trip (review r3-2).
    @Test func BackThenSaveAgainOnTheSameServiceKeepsTheCommittedTrip() async throws {
        let service = MockTripService(states: [Fixtures.State()])
        let gate = CreateTripGate()
        service.whileCreatingTrip = { await gate.wait() }
        let storage = FakeActiveTripStorage()
        let viewModel = MapViewModel(tripService: service, activeTripStorage: storage)
        SetValidRoute(viewModel)
        var shownTripIDs: [UUID] = []

        let firstTask = viewModel.StartCreateTrip(using: service) { shownTripIDs.append($0.state.trip.id) }
        await gate.entered()
        viewModel.CancelCreateTrip()
        viewModel.clearDestinationSearch()
        SetValidRoute(viewModel)
        let secondTask = viewModel.StartCreateTrip(using: service) { shownTripIDs.append($0.state.trip.id) }

        gate.open()
        _ = await firstTask.value
        _ = await secondTask.value

        #expect(shownTripIDs == [Fixtures.tripID])
        #expect(viewModel.createdSession?.state.trip.id == Fixtures.tripID)
        #expect(storage.storedSummary?.tripID == Fixtures.tripID)
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.isCreatingTrip == false)
    }

    /// Back then two Save taps: the loading state stays on while the first new task waits, and a repeated tap returns
    /// the pending task instead of starting another one (review r3-4).
    @Test func BackThenSaveThenSaveIgnoresTheDuplicateTap() async throws {
        let service = MockTripService(states: [Fixtures.State()])
        let gate = CreateTripGate()
        service.whileCreatingTrip = { await gate.wait() }
        let viewModel = MapViewModel(tripService: service, activeTripStorage: FakeActiveTripStorage())
        SetValidRoute(viewModel)

        let firstTask = viewModel.StartCreateTrip(using: service)
        await gate.entered()
        viewModel.CancelCreateTrip()
        viewModel.clearDestinationSearch()
        SetValidRoute(viewModel)

        let secondTask = viewModel.StartCreateTrip(using: service)
        let generationBeforeDuplicate = viewModel.createGeneration
        _ = viewModel.StartCreateTrip(using: service) // Save tapped again while Save shows busy.
        #expect(viewModel.createGeneration == generationBeforeDuplicate)
        #expect(viewModel.isCreatingTrip)
        #expect(!viewModel.canCreateTrip)

        gate.open()
        _ = await firstTask.value
        _ = await secondTask.value

        #expect(viewModel.createdSession?.state.trip.id == Fixtures.tripID)
        #expect(viewModel.isCreatingTrip == false)
    }

    /// Back during the street-name lookup must not let a cancelled task reach the service (review r3-1).
    @Test func BackDuringStartPointNamingDoesNotCreate() async throws {
        let names = GatedStreetNameService()
        var serviceCalls = 0
        let service = MockTripService(states: [Fixtures.State()])
        service.whileCreatingTrip = { serviceCalls += 1 }
        let storage = FakeActiveTripStorage()
        let viewModel = MapViewModel(
            tripService: service,
            activeTripStorage: storage,
            profileStorage: FakeProfileStorage(),
            streetNameService: names
        )
        SetValidRoute(viewModel)
        let start = RoutePoint(
            name: String(localized: .waypointCurrentLocation),
            subtitle: "",
            coordinate: Fixtures.startPoint.coordinate.locationCoordinate
        )
        viewModel.startPoint = start
        viewModel.routedPoints = [start] + viewModel.destinations

        let task = viewModel.StartCreateTrip(using: service)
        await names.entered()
        viewModel.CancelCreateTrip()
        names.open()
        _ = await task.value

        #expect(task.isCancelled)
        #expect(serviceCalls == 0)
        #expect(viewModel.createdSession == nil)
        #expect(storage.storedSummary == nil)
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.isCreatingTrip == false)
    }

    /// Back can clear `routeLegs` while the service answers; the summary must keep the metrics of the saved plan
    /// (review r3-5).
    @Test func CommittedTripKeepsTheMetricsOfThePlannedRoute() async throws {
        let service = MockTripService(states: [Fixtures.State()])
        let gate = CreateTripGate()
        service.whileCreatingTrip = { await gate.wait() }
        let storage = FakeActiveTripStorage()
        let viewModel = MapViewModel(tripService: service, activeTripStorage: storage)
        SetValidRoute(viewModel)

        let plannedDuration = viewModel.totalDuration
        let task = viewModel.StartCreateTrip(using: service)
        await gate.entered()
        viewModel.clearDestinationSearch() // Back clears the route while the service still holds the plan.
        gate.open()
        let session = await task.value

        #expect(session != nil)
        let saved = try #require(storage.storedSummary)
        #expect(plannedDuration > 0)
        #expect(saved.estimatedDuration == plannedDuration)
        #expect(saved.distanceText == "1.2 km")
    }
}

/// Holds a street-name lookup at a gate, so Back can cancel while `CreateTrip` is suspended on it.
@MainActor
private final class GatedStreetNameService: StreetNameService {
    private let (enteredStream, enteredContinuation) = AsyncStream<Void>.makeStream()
    private let (stream, continuation) = AsyncStream<Void>.makeStream()
    private var isEntered = false
    private var isOpen = false

    /// Waits until the lookup actually reached the gate.
    func entered() async {
        guard !isEntered else { return }
        for await _ in enteredStream { break }
    }

    func open() {
        isOpen = true
        continuation.yield()
        continuation.finish()
    }

    func StreetName(at coordinate: Coordinate) async throws -> String? {
        if isEntered == false {
            isEntered = true
            enteredContinuation.yield()
            enteredContinuation.finish()
        }
        if isOpen == false {
            for await _ in stream { break }
        }
        return "A Street"
    }
}

//
//  DraftTripViewModelEndedTests.swift
//  LezgoTests
//
//  Created by Rizal Pratama on 27/10/26.
//

import Testing
@testable import Lezgo

/// Live-end notice tests for the saved-trip prompt, kept in the `DraftTripViewModelTests` suite.
@MainActor
extension DraftTripViewModelTests {

    @Test("Listening tells the leader when another phone ends the trip")
    func ListeningNotifiesLeaderWhenTripEnds() async throws {
        let initialState = SampleTrip.State()
        let store = InMemoryTripStore(trips: [initialState])
        let leaderService = InMemoryTripService(store: store, userRecordID: "_agus")
        let otherPhone = InMemoryTripService(store: store, userRecordID: "_agus-other")
        let session = TripSession(myParticipantID: SampleTrip.agusID, state: initialState)
        let summary = ActiveTripSummary.From(session: session)
        let storage = FakeActiveTripStorage(initial: summary)
        let viewModel = DraftTripViewModel(summary: summary, tripService: leaderService, storage: storage)
        viewModel.TapNewTrip()
        let listeningTask = Task { await viewModel.Listen() }
        defer { listeningTask.cancel() }
        await Task.yield()
        try await otherPhone.EndTrip(tripID: SampleTrip.tripID, by: SampleTrip.agusID)
        for _ in 0..<10 where !viewModel.wasEndedWhileListening { await Task.yield() }
        #expect(viewModel.wasEndedWhileListening == true && viewModel.isConfirmingNewTrip == false)
        #expect(viewModel.summary.status == .cancelled)
        #expect(viewModel.endedTitle == "Your last trip has ended.")
        #expect(viewModel.endedTitle != "The leader ended the trip.")
        #expect(storage.storedSummary == nil)
    }

    @Test("Listening tells the leader when another phone ends an in-progress trip")
    func ListeningNotifiesLeaderWhenInTripEnds() async throws {
        let initialState = SampleTrip.State(status: .inTrip)
        let store = InMemoryTripStore(trips: [initialState])
        let leaderService = InMemoryTripService(store: store, userRecordID: "_agus")
        let otherPhone = InMemoryTripService(store: store, userRecordID: "_agus-other")
        let session = TripSession(myParticipantID: SampleTrip.agusID, state: initialState)
        let summary = ActiveTripSummary.From(session: session)
        let storage = FakeActiveTripStorage(initial: summary)
        let viewModel = DraftTripViewModel(summary: summary, tripService: leaderService, storage: storage)
        viewModel.TapNewTrip()

        let listeningTask = Task { await viewModel.Listen() }
        defer { listeningTask.cancel() }
        await Task.yield()
        try await otherPhone.EndTrip(tripID: SampleTrip.tripID, by: SampleTrip.agusID)
        for _ in 0..<10 where !viewModel.wasEndedWhileListening { await Task.yield() }

        #expect(viewModel.wasEndedWhileListening == true)
        #expect(viewModel.isConfirmingNewTrip == false)
        #expect(viewModel.summary.status == .ended)
        #expect(storage.storedSummary == nil)
    }

    @Test("A trip already ended on launch does not show the ended dialog")
    func ListeningDoesNotNotifyLeaderWhenTripWasAlreadyEnded() async throws {
        let endedState = SampleTrip.State(status: .ended)
        let store = InMemoryTripStore(trips: [endedState])
        let leaderService = InMemoryTripService(store: store, userRecordID: "_agus")
        let session = TripSession(myParticipantID: SampleTrip.agusID, state: endedState)
        let summary = ActiveTripSummary.From(session: session)
        let storage = FakeActiveTripStorage(initial: summary)
        let viewModel = DraftTripViewModel(summary: summary, tripService: leaderService, storage: storage)

        let listeningTask = Task { await viewModel.Listen() }
        defer { listeningTask.cancel() }
        for _ in 0..<10 where storage.storedSummary != nil { await Task.yield() }

        #expect(viewModel.wasEndedWhileListening == false)
        #expect(viewModel.summary.status == .ended)
        #expect(storage.storedSummary == nil)
    }
}

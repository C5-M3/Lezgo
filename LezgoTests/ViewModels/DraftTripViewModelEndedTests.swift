//
//  DraftTripViewModelEndedTests.swift
//  LezgoTests
//
//  Created by Oky Faishal on 29/11/26.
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

    /// The listener's first observation is terminal because the trip ended before it subscribed (review finding r2-1).
    @Test("Listening tells the leader even when its first update is already terminal")
    func ListeningNotifiesLeaderWhenFirstUpdateIsTerminal() async throws {
        let initialState = SampleTrip.State()
        let store = InMemoryTripStore(trips: [initialState])
        let leaderService = InMemoryTripService(store: store, userRecordID: "_agus")
        let otherPhone = InMemoryTripService(store: store, userRecordID: "_agus-other")
        let session = TripSession(myParticipantID: SampleTrip.agusID, state: initialState)
        let summary = ActiveTripSummary.From(session: session)
        let storage = FakeActiveTripStorage(initial: summary)
        let viewModel = DraftTripViewModel(summary: summary, tripService: leaderService, storage: storage)

        try await otherPhone.EndTrip(tripID: SampleTrip.tripID, by: SampleTrip.agusID)

        let listeningTask = Task { await viewModel.Listen() }
        defer { listeningTask.cancel() }
        for _ in 0..<10 where !viewModel.wasEndedWhileListening { await Task.yield() }

        #expect(viewModel.wasEndedWhileListening == true)
        #expect(viewModel.summary.status == .cancelled)
        #expect(storage.storedSummary == nil)
    }

    /// A member's cancelled notice must not depend on the listener seeing an open state first (review finding r2-1).
    @Test("Listening tells a member even when its first update is already terminal")
    func ListeningNotifiesMemberWhenFirstUpdateIsTerminal() async throws {
        let initialState = SampleTrip.State()
        let store = InMemoryTripStore(trips: [initialState])
        let memberService = InMemoryTripService(store: store, userRecordID: "_budi")
        let leaderService = InMemoryTripService(store: store, userRecordID: "_agus")
        let session = TripSession(myParticipantID: SampleTrip.budiID, state: initialState)
        let summary = ActiveTripSummary.From(session: session)
        let storage = FakeActiveTripStorage(initial: summary)
        let viewModel = DraftTripViewModel(summary: summary, tripService: memberService, storage: storage)

        try await leaderService.EndTrip(tripID: SampleTrip.tripID, by: SampleTrip.agusID)

        let listeningTask = Task { await viewModel.Listen() }
        defer { listeningTask.cancel() }
        for _ in 0..<10 where !viewModel.wasCancelledByLeader { await Task.yield() }

        #expect(viewModel.wasCancelledByLeader == true)
        #expect(viewModel.wasEndedWhileListening == false)
        #expect(storage.storedSummary == nil)
    }

    /// The status check can finish before the listener's next poll (review finding r2-2). The dialog must still be
    /// raised by the check itself, instead of the card being removed with no notice.
    @Test("CheckServerStatus shows the ended dialog for a leader whose card started open")
    func CheckServerStatusNotifiesLeaderWhenCardStartedOpen() async {
        let state = SampleTrip.State()
        let session = TripSession(myParticipantID: SampleTrip.agusID, state: state)
        let summary = ActiveTripSummary.From(session: session)
        let service = SampleTrip.Service(status: .cancelled, me: SampleTrip.agusID)
        let storage = FakeActiveTripStorage(initial: summary)
        let viewModel = DraftTripViewModel(summary: summary, tripService: service, storage: storage)

        let isOpen = await viewModel.CheckServerStatus()

        #expect(isOpen == false)
        #expect(viewModel.wasEndedWhileListening == true)
        #expect(viewModel.wasCancelledByLeader == false)
        #expect(storage.storedSummary == nil)
    }

    /// The catch path has no state to read; it must still announce the end for a leader whose card started open
    /// (review finding r3-3).
    @Test("CheckServerStatus shows the ended dialog when the trip is not found in iCloud")
    func CheckServerStatusNotifiesLeaderWhenTripIsNotFound() async {
        let state = SampleTrip.State()
        let session = TripSession(myParticipantID: SampleTrip.agusID, state: state)
        let summary = ActiveTripSummary.From(session: session)
        let service = MockTripService(states: [])
        let storage = FakeActiveTripStorage(initial: summary)
        let viewModel = DraftTripViewModel(summary: summary, tripService: service, storage: storage)

        let isOpen = await viewModel.CheckServerStatus()

        #expect(isOpen == false)
        #expect(viewModel.wasEndedWhileListening == true)
        #expect(viewModel.wasCancelledByLeader == false)
        #expect(storage.storedSummary == nil)
    }

    @Test("CheckServerStatus stays silent for a leader whose card was already ended on launch")
    func CheckServerStatusDoesNotNotifyLeaderWhenCardWasAlreadyEnded() async {
        let state = SampleTrip.State(status: .ended)
        let session = TripSession(myParticipantID: SampleTrip.agusID, state: state)
        let summary = ActiveTripSummary.From(session: session)
        let service = SampleTrip.Service(status: .ended, me: SampleTrip.agusID)
        let storage = FakeActiveTripStorage(initial: summary)
        let viewModel = DraftTripViewModel(summary: summary, tripService: service, storage: storage)

        let isOpen = await viewModel.CheckServerStatus()

        #expect(isOpen == false)
        #expect(viewModel.wasEndedWhileListening == false)
        #expect(viewModel.wasCancelledByLeader == false)
        #expect(storage.storedSummary == nil)
    }
}

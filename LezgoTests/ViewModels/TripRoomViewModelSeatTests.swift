//
//  TripRoomViewModelSeatTests.swift
//  LezgoTests
//
//  Created by Oky Faishal on 16/11/26.
//

import Foundation
import Testing
@testable import Lezgo

/// The Trip Room when another phone of the same iCloud account takes this phone's place (ADR 0031).
@MainActor
struct TripRoomViewModelSeatTests {
    private let store = InMemoryTripStore()
    private let gps = MockLocationProvider()

    private func MakePhone() -> InMemoryTripService {
        InMemoryTripService(store: store, userRecordID: "_agus0001")
    }

    private func WaitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where condition() == false {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func RoomTellsThePersonWhenAnotherPhoneTakesTheirPlace() async throws {
        let first = MakePhone()
        let second = MakePhone()
        let session = try await first.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let storage = FakeActiveTripStorage(initial: ActiveTripSummary.From(session: session))
        let sharer = LocationSharer(
            tripService: first,
            locationProvider: gps,
            tripID: session.state.trip.id,
            participantID: session.myParticipantID
        )
        let viewModel = TripRoomViewModel(
            tripService: first,
            tripID: session.state.trip.id,
            myParticipantID: session.myParticipantID,
            initialState: session.state,
            activeTripStorage: storage,
            locationSharer: sharer
        )
        let listening = Task { await viewModel.Listen() }
        try await Task.sleep(for: .milliseconds(50))
        #expect(viewModel.wasTakenOver == false)

        _ = try await second.JoinTrip(roomCode: session.state.trip.roomCode, profile: nil)
        try await WaitUntil { viewModel.wasTakenOver }
        listening.cancel()

        #expect(viewModel.wasTakenOver)
        #expect(storage.LoadActiveTrip() == nil)
        #expect(sharer.isStopped)
    }

    @Test func RoomKeepsWorkingWhenNobodyTakesThePlace() async throws {
        let first = MakePhone()
        let session = try await first.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let viewModel = TripRoomViewModel(
            tripService: first,
            tripID: session.state.trip.id,
            myParticipantID: session.myParticipantID,
            initialState: session.state,
            activeTripStorage: FakeActiveTripStorage(initial: ActiveTripSummary.From(session: session))
        )

        let listening = Task { await viewModel.Listen() }
        try await Task.sleep(for: .milliseconds(150))
        listening.cancel()

        #expect(viewModel.wasTakenOver == false)
    }

    /// After the seat is taken over, later snapshots must not stack a removal or end dialog over the takeover dialog.
    @Test func TakeoverStopsTripUpdatesAndKeepsRemovalDialogsHidden() async throws {
        let first = MakePhone()
        let second = MakePhone()
        let memberPhone = InMemoryTripService(store: store, userRecordID: "_another-account")
        let session = try await first.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let memberSession = try await memberPhone.JoinTrip(roomCode: session.state.trip.roomCode, profile: nil)
        let viewModel = TripRoomViewModel(
            tripService: first,
            tripID: session.state.trip.id,
            myParticipantID: session.myParticipantID,
            initialState: session.state,
            activeTripStorage: FakeActiveTripStorage()
        )
        let listening = Task { await viewModel.Listen() }
        try await Task.sleep(for: .milliseconds(50))

        _ = try await second.JoinTrip(roomCode: session.state.trip.roomCode, profile: nil)
        try await WaitUntil { viewModel.wasTakenOver }

        // The new phone keeps using the trip: those snapshots must not reach the phone that lost the seat.
        try await second.StartTrip(tripID: session.state.trip.id, by: session.myParticipantID)
        try await second.SetLeader(
            memberSession.myParticipantID, tripID: session.state.trip.id, replacing: session.myParticipantID
        )
        try await second.RemoveParticipants(
            [session.myParticipantID], tripID: session.state.trip.id, by: memberSession.myParticipantID
        )
        try await second.EndTrip(tripID: session.state.trip.id, by: memberSession.myParticipantID)
        try await Task.sleep(for: .milliseconds(150))
        listening.cancel()

        #expect(viewModel.wasTakenOver)
        #expect(viewModel.wasRemovedFromTrip == false)
        #expect(viewModel.wasEndedByLeader == false)
        #expect(viewModel.hasTripStarted == false)
    }

    /// A lost seat ends `Listen` by itself, even when nobody changes the trip afterwards. A listener still waiting
    /// on the stream would keep CloudKit polling behind the takeover dialog (ADR 0031).
    @Test func TakeoverStopsListeningWithoutAnotherSnapshot() async throws {
        let first = MakePhone()
        let second = MakePhone()
        let session = try await first.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let viewModel = TripRoomViewModel(
            tripService: first,
            tripID: session.state.trip.id,
            myParticipantID: session.myParticipantID,
            initialState: session.state,
            activeTripStorage: FakeActiveTripStorage()
        )
        let listening = Task { await viewModel.Listen() }
        try await WaitUntil { viewModel.state != nil }

        _ = try await second.JoinTrip(roomCode: session.state.trip.roomCode, profile: nil)
        try await WaitUntil { viewModel.wasTakenOver }

        // No further trip changes from here: only the seat loss can end the listener.
        var didFinish = false
        let observer = Task {
            await listening.value
            didFinish = true
        }
        try await WaitUntil { didFinish }
        let stoppedOnTakeover = didFinish
        listening.cancel()
        _ = await observer.value

        #expect(stoppedOnTakeover)
    }
}

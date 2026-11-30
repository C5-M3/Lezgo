//
//  JoinTripViewModelTest.swift
//  LezgoTests
//
//  Created by Rizal Pratama on 26/10/26.
//

import Foundation
import Testing
@testable import Lezgo

@Suite("JoinTripViewModel Tests")
@MainActor
struct JoinTripViewModelTest {

    @Test("Initial state should be empty and invalid")
    func initialState() {
        let viewModel = JoinTripViewModel()
        #expect(viewModel.roomCode.isEmpty)
        #expect(viewModel.isValidCode == false)
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.isSubmitting == false)
        #expect(viewModel.joinedSession == nil)
    }

    @Test("Room code should truncate to maximum of 6 digits")
    func roomCodeLengthLimitation() {
        let viewModel = JoinTripViewModel()
        viewModel.roomCode = "12345678"
        #expect(viewModel.roomCode == "123456")
        #expect(viewModel.isValidCode == true)
    }

    @Test("Room code should only allow numeric characters and filter out non-numbers")
    func roomCodeNumbersOnly() {
        let viewModel = JoinTripViewModel()
        viewModel.roomCode = "12a3b4"
        #expect(viewModel.roomCode == "1234")
        #expect(viewModel.isValidCode == false)

        viewModel.roomCode = "ABCDEF"
        #expect(viewModel.roomCode.isEmpty)
        #expect(viewModel.isValidCode == false)

        viewModel.roomCode = "987-654"
        #expect(viewModel.roomCode == "987654")
        #expect(viewModel.isValidCode == true)
    }

    @Test("Validation should succeed only for 6 digits")
    func codeValidation() {
        let viewModel = JoinTripViewModel()

        viewModel.roomCode = "123"
        #expect(viewModel.isValidCode == false)

        viewModel.roomCode = "654321"
        #expect(viewModel.isValidCode == true)
    }

    @Test("Non-ASCII digits are filtered out and never validate")
    func NonPlainDigitsAreRejected() {
        let viewModel = JoinTripViewModel()
        viewModel.roomCode = "٨٩٧٦٥٤"
        #expect(viewModel.roomCode.isEmpty)
        #expect(viewModel.isValidCode == false)

        viewModel.roomCode = "８９７６５４"
        #expect(viewModel.roomCode.isEmpty)
        #expect(viewModel.isValidCode == false)

        viewModel.roomCode = "abc987-654xyz"
        #expect(viewModel.roomCode == "987654")
        #expect(viewModel.isValidCode == true)
    }

    @Test("The initializer filters non-ASCII digits too")
    func InitialRoomCodeUsesTheSharedFilter() {
        let viewModel = JoinTripViewModel(roomCode: "٨٩٧٦٥٤")
        #expect(viewModel.roomCode.isEmpty)
        #expect(viewModel.isValidCode == false)
    }

    @Test("Submit code with invalid format (< 6 digits) should fail and set error message")
    func submitInvalidCodeFormat() async {
        let viewModel = JoinTripViewModel()
        viewModel.roomCode = "123"

        let success = await viewModel.submitCode()
        #expect(success == false)
        #expect(viewModel.errorMessage != nil)
        #expect(viewModel.joinedSession == nil)
    }

    @Test("Submit code when trip does not exist in database should display not found error")
    func submitNonExistentCode() async {
        let service = SampleTrip.Service(status: .lobby)
        let viewModel = JoinTripViewModel(roomCode: "000000", tripService: service)

        let success = await viewModel.submitCode()
        #expect(success == false)
        #expect(viewModel.errorMessage == "No trip found with this code.")
        #expect(viewModel.joinedSession == nil)
    }

    @Test("A late member joins a trip that already started and stays in it, ready for the map (US-02)")
    func submitCodeWhenTripAlreadyBegun() async throws {
        let service = SampleTrip.Service(status: .inTrip, me: UUID())
        let storage = FakeActiveTripStorage()
        // A fake profile, so a name this phone saved in an earlier run cannot clash with the sample group.
        let viewModel = JoinTripViewModel(
            roomCode: SampleTrip.roomCode,
            tripService: service,
            storage: storage,
            profileStorage: FakeProfileStorage()
        )

        let success = await viewModel.submitCode()

        #expect(success == true)
        #expect(viewModel.errorMessage == nil)
        let session = try #require(viewModel.joinedSession)
        #expect(session.state.trip.status == .inTrip)
        let state = try await service.FetchTrip(tripID: SampleTrip.tripID)
        #expect(state.participants.contains { $0.id == session.myParticipantID })
        #expect(storage.storedSummary?.status == .inTrip)
    }

    @Test("Joining shows the group the name saved on this phone (US-04)")
    func submitCodeUsesSavedName() async throws {
        let service = SampleTrip.Service(status: .lobby, me: UUID())
        let viewModel = JoinTripViewModel(
            roomCode: SampleTrip.roomCode,
            tripService: service,
            storage: FakeActiveTripStorage(),
            profileStorage: FakeProfileStorage(ParticipantProfile(displayName: "Oky", carDescription: "Black Brio"))
        )

        await viewModel.submitCode()

        let session = try #require(viewModel.joinedSession)
        let me = session.state.participants.first { $0.id == session.myParticipantID }
        #expect(me?.displayName == "Oky")
        #expect(me?.carDescription == "Black Brio")
    }

    @Test("Submit code when trip has already ended should display already ended error")
    func submitCodeWhenTripEnded() async {
        let service = SampleTrip.Service(status: .ended)
        let viewModel = JoinTripViewModel(roomCode: SampleTrip.roomCode, tripService: service)

        let success = await viewModel.submitCode()
        #expect(success == false)
        #expect(viewModel.errorMessage == "This trip has already ended.")
        #expect(viewModel.joinedSession == nil)
    }

    @Test("Submit code while the iCloud account is in another trip should say so (ADR 0031)")
    func submitCodeWhileInAnotherTrip() async throws {
        let store = InMemoryTripStore()
        let me = InMemoryTripService(store: store, userRecordID: "_me")
        let other = InMemoryTripService(store: store, userRecordID: "_other")
        _ = try await me.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let otherTrip = try await other.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let viewModel = JoinTripViewModel(roomCode: otherTrip.state.trip.roomCode, tripService: me)

        let success = await viewModel.submitCode()

        #expect(success == false)
        #expect(viewModel.errorMessage == String(localized: TripServiceError.alreadyInTrip.message))
        #expect(viewModel.joinedSession == nil)
    }

    @Test("A duplicate room code explains the code is shared instead of asking for a retry (r1-3)")
    func duplicateRoomCodeUsesTheContextualCopy() async throws {
        let store = InMemoryTripStore()
        let leader = InMemoryTripService(
            store: store, userRecordID: "_agus0001", clock: { TripFixtures.now }, makeRoomCode: { "111111" }
        )
        let created = try await leader.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let original = created.state.trip
        var duplicate = created.state
        duplicate.trip = Trip(
            id: UUID(),
            roomCode: original.roomCode,
            status: original.status,
            leaderParticipantID: original.leaderParticipantID,
            currentWaypointIndex: original.currentWaypointIndex,
            routeVersion: original.routeVersion,
            createdAt: original.createdAt,
            startedAt: original.startedAt,
            endedAt: original.endedAt
        )
        store.Save(duplicate)
        let joiner = InMemoryTripService(store: store, userRecordID: "_budi7F3A", clock: { TripFixtures.now })
        let viewModel = JoinTripViewModel(roomCode: "111111", tripService: joiner)

        let success = await viewModel.submitCode()

        #expect(success == false)
        #expect(viewModel.errorMessage == String(localized: .tripServiceErrorDuplicateCode))
        #expect(viewModel.joinedSession == nil)
    }

    /// r2-1: a lost seat race is not a duplicated code. The code is fine and a retry may work, so Siri and the join
    /// dialog must not tell the driver to ask for a new one.
    @Test("A seat race uses the generic retry copy instead of the duplicate-code copy")
    func seatConflictUsesTheGenericCopy() async {
        let service = InMemoryTripService(store: InMemoryTripStore(), userRecordID: "_budi7F3A")
        service.simulatedFailure = .seatConflict
        let viewModel = JoinTripViewModel(roomCode: "123456", tripService: service)

        let success = await viewModel.submitCode()

        #expect(success == false)
        #expect(viewModel.errorMessage == String(localized: .tripServiceErrorConflict))
        #expect(viewModel.errorMessage != String(localized: .tripServiceErrorDuplicateCode))
        #expect(viewModel.joinedSession == nil)
    }

    @Test("Submit code with valid code in lobby should succeed and prepare session for Trip Room")
    func submitValidCodeInLobby() async {
        let service = SampleTrip.Service(status: .lobby)
        let viewModel = JoinTripViewModel(roomCode: SampleTrip.roomCode, tripService: service)

        let success = await viewModel.submitCode()
        #expect(success == true)
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.joinedSession != nil)
        #expect(viewModel.joinedSession?.state.trip.status == .lobby)
        #expect(viewModel.joinedSession?.state.trip.roomCode == SampleTrip.roomCode)
    }

    @Test("Editing room code clears any existing error message")
    func editingRoomCodeClearsError() async {
        let viewModel = JoinTripViewModel()
        viewModel.roomCode = "123"
        _ = await viewModel.submitCode()
        #expect(viewModel.errorMessage != nil)

        viewModel.roomCode = "1234"
        #expect(viewModel.errorMessage == nil)
    }

    @Test("Reset should clear all states")
    func resetState() {
        let viewModel = JoinTripViewModel()
        viewModel.roomCode = "123456"
        viewModel.errorMessage = "Error"

        viewModel.reset()
        #expect(viewModel.roomCode.isEmpty)
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.isSubmitting == false)
        #expect(viewModel.joinedSession == nil)
    }
}

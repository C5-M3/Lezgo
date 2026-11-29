//
//  TripServiceRemoveParticipantsTests.swift
//  LezgoTests
//

import Testing
@testable import Lezgo

/// Removal edge cases kept with the group suite so its selectors still run them: a lagging query index and an ID
/// from another trip (#386, #445).
extension TripServiceGroupTests {
    /// A member who joined after the query index froze is still removed by ID (#386).
    @Test(arguments: TripPhones.Kind.allCases)
    func NewlyJoinedMemberIsRemovedEvenWhenTheQueryIndexLags(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let created = try await phones.agus.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon,
            profile: nil
        )
        phones.server?.FreezeQueryIndex()
        let joined = try await phones.budi.JoinTrip(
            roomCode: created.state.trip.roomCode,
            profile: nil
        )
        try await phones.agus.RemoveParticipants(
            [joined.myParticipantID], tripID: created.state.trip.id, by: created.myParticipantID
        )
        // The frozen index hides Budi from the assertion too; catch up to read what was actually deleted.
        phones.server?.CatchUpQueryIndex()
        let state = try await phones.agus.FetchTrip(tripID: created.state.trip.id)
        #expect(state.participants.contains { $0.id == joined.myParticipantID } == false)
    }

    /// A leader may only remove cars of their own trip: an ID belonging to another trip is not deleted (#445).
    @Test(arguments: TripPhones.Kind.allCases)
    func LeaderCannotRemoveAParticipantOfAnotherTrip(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let mine = try await phones.agus.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon,
            profile: TripPlanFixtures.agusProfile
        )
        let other = try await phones.citra.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon,
            profile: TripPlanFixtures.citraProfile
        )

        try await phones.agus.RemoveParticipants(
            [other.myParticipantID], tripID: mine.state.trip.id, by: mine.myParticipantID
        )

        let otherState = try await phones.citra.FetchTrip(tripID: other.state.trip.id)
        #expect(otherState.participants.map(\.id) == [other.myParticipantID])
    }
}

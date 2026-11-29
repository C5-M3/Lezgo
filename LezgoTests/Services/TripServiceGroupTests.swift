//
//  TripServiceGroupTests.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 26/10/26.
//

import CloudKit
import Foundation
import Testing
@testable import Lezgo

/// Refuses alert-clear saves after it is armed, so a handover can finish with a stale alert (#388).
private final class AlertClearFailureCloudDatabase: CloudDatabase {
    /// One attempted alert clear, recorded so a test can inspect how it was written.
    struct AlertClearSave {
        let savePolicy: CKModifyRecordsOperation.RecordSavePolicy
        let changedKeys: [String]
    }

    private let fake: FakeCloudDatabase
    private var remainingFailures = 0
    private(set) var alertClearAttempts = 0
    private(set) var alertClearSaves: [AlertClearSave] = []

    init(server: FakeCloudServer, userRecordName: String?) {
        fake = FakeCloudDatabase(server: server, userRecordName: userRecordName)
    }

    /// Fail only the next alert-clear save.
    func FailNextAlertClear() { ArmFailures(1) }

    /// Fail every alert-clear save, so all retries are exhausted.
    func FailAllAlertClears() { ArmFailures(Int.max) }

    private func ArmFailures(_ count: Int) {
        remainingFailures = count
        alertClearAttempts = 0
        alertClearSaves = []
    }

    func CurrentUserRecordName() async throws -> String { try await fake.CurrentUserRecordName() }
    func Fetch(_ recordID: CKRecord.ID) async throws -> CKRecord { try await fake.Fetch(recordID) }
    func Fetch(_ recordIDs: [CKRecord.ID]) async throws -> [CKRecord] { try await fake.Fetch(recordIDs) }
    func Query(
        recordType: String,
        matching conditions: [String: any CKRecordValueProtocol]
    ) async throws -> [CKRecord] {
        try await fake.Query(recordType: recordType, matching: conditions)
    }

    func Save(_ records: [CKRecord], savePolicy: CKModifyRecordsOperation.RecordSavePolicy) async throws {
        let isAlertClear = records.contains { record in
            record.recordType == TripRecordMapper.participantType
                && record["alert"] as? String == FormationAlert.none.rawValue
        }
        if isAlertClear {
            alertClearAttempts += 1
            alertClearSaves.append(
                AlertClearSave(
                    savePolicy: savePolicy,
                    changedKeys: records.flatMap { $0.changedKeys() }
                )
            )
            if remainingFailures > 0 {
                remainingFailures -= 1
                throw CKError(.networkUnavailable)
            }
        }
        try await fake.Save(records, savePolicy: savePolicy)
    }

    func Delete(_ recordIDs: [CKRecord.ID]) async throws { try await fake.Delete(recordIDs) }
}

/// How start, group actions, exit and end behave, for both implementations (ADR 0017).
struct TripServiceGroupTests {
    @Test(arguments: TripPhones.Kind.allCases)
    func StartTripPutsEveryoneOnTheRoad(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        try await phones.agus.StartTrip(tripID: group.tripID, by: group.agusID)

        let trip = try await phones.budi.FetchTrip(tripID: group.tripID).trip
        #expect(trip.status == .inTrip)
        #expect(trip.startedAt == TripFixtures.now)
        #expect(trip.currentWaypointIndex == 1)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func MemberCannotStartTheTrip(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        await #expect(throws: TripServiceError.notAllowed) {
            try await phones.budi.StartTrip(tripID: group.tripID, by: group.budiID)
        }
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func LeaderRemovesMembers(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        try await phones.agus.RemoveParticipants([group.budiID, group.citraID], tripID: group.tripID, by: group.agusID)

        let state = try await phones.agus.FetchTrip(tripID: group.tripID)
        #expect(state.participants.map(\.id) == [group.agusID])
    }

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

    @Test(arguments: TripPhones.Kind.allCases)
    func MemberCannotRemoveAnyone(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        await #expect(throws: TripServiceError.notAllowed) {
            try await phones.budi.RemoveParticipants([group.citraID], tripID: group.tripID, by: group.budiID)
        }
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func LeaderCannotRemoveThemselves(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        await #expect(throws: TripServiceError.notAllowed) {
            try await phones.agus.RemoveParticipants([group.agusID], tripID: group.tripID, by: group.agusID)
        }
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func LeaderHandsOverTheLead(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        try await phones.agus.SetLeader(group.budiID, tripID: group.tripID, replacing: group.agusID)

        #expect(try await phones.agus.FetchTrip(tripID: group.tripID).leader?.id == group.budiID)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func SecondPickOfANewLeaderLoses(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        try await phones.budi.SetLeader(group.citraID, tripID: group.tripID, replacing: group.agusID)

        await #expect(throws: TripServiceError.conflict) {
            try await phones.citra.SetLeader(group.budiID, tripID: group.tripID, replacing: group.agusID)
        }
        #expect(try await phones.agus.FetchTrip(tripID: group.tripID).leader?.id == group.citraID)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func NewLeaderMustBeInTheTrip(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        await #expect(throws: TripServiceError.notFound) {
            try await phones.agus.SetLeader(UUID(), tripID: group.tripID, replacing: group.agusID)
        }
    }

    /// A real participant of another trip is not a member here; ID lookup alone is not enough (#385).
    @Test(arguments: TripPhones.Kind.allCases)
    func NewLeaderMustBeInThisTripNotAnother(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let created = try await phones.agus.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon,
            profile: TripPlanFixtures.agusProfile
        )
        _ = try await phones.budi.JoinTrip(
            roomCode: created.state.trip.roomCode,
            profile: TripPlanFixtures.budiProfile
        )
        let other = try await phones.citra.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon,
            profile: TripPlanFixtures.citraProfile
        )

        await #expect(throws: TripServiceError.notFound) {
            try await phones.agus.SetLeader(
                other.myParticipantID,
                tripID: created.state.trip.id,
                replacing: created.myParticipantID
            )
        }
        let state = try await phones.agus.FetchTrip(tripID: created.state.trip.id)
        #expect(state.trip.leaderParticipantID == created.myParticipantID)
    }

    /// A member who joined after the query index froze is still in the trip, read by record ID (#385).
    @Test(arguments: TripPhones.Kind.allCases)
    func SetLeaderFindsAMemberWhoJoinedAfterTheQueryIndexFroze(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let created = try await phones.agus.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon,
            profile: TripPlanFixtures.agusProfile
        )
        phones.server?.FreezeQueryIndex()
        let joined = try await phones.budi.JoinTrip(
            roomCode: created.state.trip.roomCode,
            profile: TripPlanFixtures.budiProfile
        )

        try await phones.agus.SetLeader(
            joined.myParticipantID,
            tripID: created.state.trip.id,
            replacing: created.myParticipantID
        )

        // `TripState.leader` comes from the participant query, which is frozen here; the trip record is not.
        let state = try await phones.agus.FetchTrip(tripID: created.state.trip.id)
        #expect(state.trip.leaderParticipantID == joined.myParticipantID)
    }

    /// The conditional trip save already committed the handover; a failed alert clear must not undo its success.
    @Test func HandoverSucceedsWhenTheFirstAlertClearFails() async throws {
        let server = FakeCloudServer()
        let database = AlertClearFailureCloudDatabase(server: server, userRecordName: "_agus0001")
        let agus = LiveTripService(database: database, clock: { TripFixtures.now })
        let budi = LiveTripService(
            database: FakeCloudDatabase(server: server, userRecordName: "_budi7F3A"),
            clock: { TripFixtures.now }
        )
        let created = try await agus.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon,
            profile: TripPlanFixtures.agusProfile
        )
        let joined = try await budi.JoinTrip(
            roomCode: created.state.trip.roomCode,
            profile: TripPlanFixtures.budiProfile
        )
        try await budi.SetAlert(.offRoute, participantID: joined.myParticipantID, tripID: created.state.trip.id)
        database.FailNextAlertClear()

        try await agus.SetLeader(
            joined.myParticipantID,
            tripID: created.state.trip.id,
            replacing: created.myParticipantID
        )

        let state = try await agus.FetchTrip(tripID: created.state.trip.id)
        #expect(state.trip.leaderParticipantID == joined.myParticipantID)
        #expect(state.participants.first { $0.id == joined.myParticipantID }?.alert == FormationAlert.none)
        #expect(database.alertClearAttempts == 2)
    }

    /// Exhausting every clear leaves the committed handover and the leader's stale alert intact (#388, #387).
    @Test func HandoverSurvivesEveryAlertClearFailing() async throws {
        let server = FakeCloudServer()
        let database = AlertClearFailureCloudDatabase(server: server, userRecordName: "_agus0001")
        let agus = LiveTripService(database: database, clock: { TripFixtures.now })
        let budi = LiveTripService(
            database: FakeCloudDatabase(server: server, userRecordName: "_budi7F3A"),
            clock: { TripFixtures.now }
        )
        let created = try await agus.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon,
            profile: TripPlanFixtures.agusProfile
        )
        let joined = try await budi.JoinTrip(
            roomCode: created.state.trip.roomCode,
            profile: TripPlanFixtures.budiProfile
        )
        try await budi.SetAlert(.offRoute, participantID: joined.myParticipantID, tripID: created.state.trip.id)
        database.FailAllAlertClears()

        try await agus.SetLeader(
            joined.myParticipantID,
            tripID: created.state.trip.id,
            replacing: created.myParticipantID
        )

        let state = try await agus.FetchTrip(tripID: created.state.trip.id)
        #expect(state.trip.leaderParticipantID == joined.myParticipantID)
        #expect(state.participants.first { $0.id == joined.myParticipantID }?.alert == FormationAlert.offRoute)
        #expect(database.alertClearAttempts == 3)
        #expect(database.alertClearSaves.count == 3)
        #expect(database.alertClearSaves.allSatisfy { save in
            save.savePolicy == .changedKeys && save.changedKeys == ["alert"]
        })
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func MemberExitsAndDisappearsFromTheTrip(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        try await phones.budi.ExitTrip(tripID: group.tripID, participantID: group.budiID)

        let state = try await phones.agus.FetchTrip(tripID: group.tripID)
        #expect(state.participants.contains { $0.id == group.budiID } == false)
        #expect(state.trip.status == .lobby)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func LeaderCannotExitWithoutEndingOrHandingOver(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        await #expect(throws: TripServiceError.notAllowed) {
            try await phones.agus.ExitTrip(tripID: group.tripID, participantID: group.agusID)
        }
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func LeaderEndingTheTripRoomCancelsIt(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        try await phones.agus.EndTrip(tripID: group.tripID, by: group.agusID)

        let trip = try await phones.budi.FetchTrip(tripID: group.tripID).trip
        #expect(trip.status == .cancelled)
        #expect(trip.endedAt == TripFixtures.now)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func LeaderEndingTheTripOnTheRoadEndsIt(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroupOnTheRoad()

        try await phones.agus.EndTrip(tripID: group.tripID, by: group.agusID)

        #expect(try await phones.budi.FetchTrip(tripID: group.tripID).trip.status == .ended)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func EndingAnEndedTripChangesNothing(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()
        try await phones.agus.EndTrip(tripID: group.tripID, by: group.agusID)

        try await phones.agus.EndTrip(tripID: group.tripID, by: group.agusID)

        #expect(try await phones.budi.FetchTrip(tripID: group.tripID).trip.status == .cancelled)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func MemberCannotEndTheTrip(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        await #expect(throws: TripServiceError.notAllowed) {
            try await phones.budi.EndTrip(tripID: group.tripID, by: group.budiID)
        }
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func EndedTripCannotBeChanged(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()
        try await phones.agus.EndTrip(tripID: group.tripID, by: group.agusID)

        await #expect(throws: TripServiceError.tripEnded) {
            try await phones.agus.StartTrip(tripID: group.tripID, by: group.agusID)
        }
    }
}

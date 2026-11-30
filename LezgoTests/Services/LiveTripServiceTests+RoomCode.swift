//
//  LiveTripServiceTests+RoomCode.swift
//  LezgoTests
//

import CloudKit
import Testing
@testable import Lezgo

/// Room-code races only `LiveTripService` has; the shared join rules are in `TripServiceJoinTests`.
extension LiveTripServiceTests {
    /// Forwards every save, but answers the first one holding a `Trip` with a CloudKit conflict (#391).
    private final class ConflictingFirstTripSave: CloudDatabase {
        private let fake: FakeCloudDatabase
        private var didConflict = false

        init(fake: FakeCloudDatabase) { self.fake = fake }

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
            try await fake.Save(records, savePolicy: savePolicy)
            if didConflict == false, records.contains(where: { $0.recordType == TripRecordMapper.tripType }) {
                didConflict = true
                throw CKError(.serverRecordChanged)
            }
        }

        func Delete(_ recordIDs: [CKRecord.ID]) async throws { try await fake.Delete(recordIDs) }
    }

    /// Two open trips with one code must not let a member into an arbitrary group (#391).
    @Test func TwoOpenTripsWithTheSameRoomCodeRefuseJoining() async throws {
        let first = try await Phone("_agus0001", makeRoomCode: { "111111" })
            .CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let original = first.state.trip
        let duplicate = Trip(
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
        try server.Save(TripRecordMapper.MakeRecord(duplicate), savePolicy: .allKeys)

        await #expect(throws: TripServiceError.conflict) {
            try await Phone("_citra42C").JoinTrip(roomCode: "111111", profile: nil)
        }
    }

    /// LIMITATION (#391): `.ifServerRecordUnchanged` guards a record by ID only, so it cannot make `roomCode`
    /// unique, and CloudKit's query index can lag behind a save. A duplicate open trip that landed after the index
    /// snapshot is invisible to `JoinTrip`, which joins the one trip it can see instead of reporting `.conflict`.
    /// This pins the current behaviour: the race is mitigated at join time, not closed at create time.
    @Test func JoinSeesOneOpenTripWhileADuplicateIsNotYetIndexed() async throws {
        let first = try await Phone("_agus0001", makeRoomCode: { "111111" })
            .CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let original = first.state.trip

        server.FreezeQueryIndex()
        let duplicate = Trip(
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
        try server.Save(TripRecordMapper.MakeRecord(duplicate), savePolicy: .allKeys)

        // The join query sees only the first trip, so it joins that group rather than refusing an ambiguous code.
        let joined = try await Phone("_citra42C").JoinTrip(roomCode: "111111", profile: nil)
        #expect(joined.state.trip.id == original.id)

        // Once the index catches up, both open trips are visible and the same code is correctly refused.
        server.CatchUpQueryIndex()
        await #expect(throws: TripServiceError.conflict) {
            try await Phone("_budi7F3A").JoinTrip(roomCode: "111111", profile: nil)
        }
    }

    /// A conflicting code claim must not leave the losing trip behind (#391).
    @Test func CreateTripRegeneratesTheCodeWhenTheConditionalSaveConflicts() async throws {
        var codes = ["111111", "222222"]
        let database = ConflictingFirstTripSave(
            fake: FakeCloudDatabase(server: server, userRecordName: "_agus0001")
        )
        let session = try await LiveTripService(
            database: database, clock: { TripFixtures.now }, makeRoomCode: { codes.removeFirst() }
        ).CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)

        #expect(session.state.trip.roomCode == "222222")
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.tripType }.count == 1)
    }
}

//
//  LiveTripServiceTests+RoomCode.swift
//  LezgoTests
//

import CloudKit
import Testing
@testable import Lezgo

/// Room-code races only `LiveTripService` has; the shared join rules are in `TripServiceJoinTests`.
extension LiveTripServiceTests {
    /// Forwards every save and delete to the fake server, but answers the first `conflictCount` saves holding a
    /// `Trip` with a CloudKit conflict (#391). Logs each operation and save policy so a test can check exactly what
    /// a losing attempt wrote, in what order, and can fail every delete to exercise rollback errors (r2-3).
    private final class ConflictingTripSaveDatabase: CloudDatabase {
        private let fake: FakeCloudDatabase
        private let conflictCount: Int
        private let failDeletes: Bool
        private(set) var conflictingSaves = 0
        private(set) var log: [String] = []
        private(set) var savePolicies: [CKModifyRecordsOperation.RecordSavePolicy] = []

        init(fake: FakeCloudDatabase, conflictCount: Int = 1, failDeletes: Bool = false) {
            self.fake = fake
            self.conflictCount = conflictCount
            self.failDeletes = failDeletes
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
            log.append("save:" + records.map(\.recordType).joined(separator: ","))
            savePolicies.append(savePolicy)
            try await fake.Save(records, savePolicy: savePolicy)
            let isTripSave = records.contains { $0.recordType == TripRecordMapper.tripType }
            if conflictingSaves < conflictCount, isTripSave {
                conflictingSaves += 1
                throw CKError(.serverRecordChanged)
            }
        }

        func Delete(_ recordIDs: [CKRecord.ID]) async throws {
            log.append("delete:\(recordIDs.count)")
            if failDeletes { throw CKError(.networkUnavailable) }
            try await fake.Delete(recordIDs)
        }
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

        let recordsBefore = Set(server.records.keys)
        let participantsBefore = ParticipantCount(in: server)
        await #expect(throws: TripServiceError.conflict) {
            try await Phone("_citra42C").JoinTrip(roomCode: "111111", profile: nil)
        }

        // Refusal happens before a car or a seat is written, so nobody is half-joined into either group (r2-3).
        #expect(Set(server.records.keys) == recordsBefore)
        #expect(ParticipantCount(in: server) == participantsBefore)
        #expect(server.records[TripRecordMapper.SeatRecordID(forAccount: "_citra42C")] == nil)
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

    /// A conflicting code save must not leave the losing trip behind (#391).
    @Test func CreateTripRegeneratesTheCodeWhenTheConditionalSaveConflicts() async throws {
        var codes = ["111111", "222222"]
        let database = ConflictingTripSaveDatabase(
            fake: FakeCloudDatabase(server: server, userRecordName: "_agus0001")
        )
        let session = try await LiveTripService(
            database: database, clock: { TripFixtures.now }, makeRoomCode: { codes.removeFirst() }
        ).CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)

        #expect(session.state.trip.roomCode == "222222")
        // The losing attempt is gone: only the retry's trip, stops, leader, route and seat remain.
        let types = server.records.values.map(\.recordType).sorted()
        #expect(types == ["Participant", "Route", "Trail", "Trip", "Waypoint", "Waypoint", "Waypoint"])
        let trip = try #require(server.records[TripRecordMapper.RecordID(session.state.trip.id)])
        #expect(trip["roomCode"] as? String == "222222")
        let seat = try #require(server.records[TripRecordMapper.SeatRecordID(forAccount: "_agus0001")])
        let storedSeat = try #require(TripRecordMapper.MakeSeat(from: seat))
        #expect(storedSeat.tripID == session.state.trip.id)
        #expect(storedSeat.participantID == session.myParticipantID)

        // Losing save, rollback, retry, seat: all three saves are conditional (r2-3).
        let tripSave = "save:" + TripSaveLog()
        #expect(database.log == [tripSave, "delete:6", tripSave, "save:" + TripRecordMapper.trailType])
        #expect(database.savePolicies == Array(repeating: .ifServerRecordUnchanged, count: 3))
        #expect(database.conflictingSaves == 1)
    }

    /// After every attempt conflicts, the caller gets `.conflict` and no orphan records are left behind (r2-3).
    @Test func CreateTripExhaustsItsSaveAttemptsWithoutLeavingRecords() async throws {
        var codes = ["111111", "222222", "333333"]
        let database = ConflictingTripSaveDatabase(
            fake: FakeCloudDatabase(server: server, userRecordName: "_agus0001"), conflictCount: 3
        )
        let service = LiveTripService(
            database: database, clock: { TripFixtures.now }, makeRoomCode: { codes.removeFirst() }
        )

        await #expect(throws: TripServiceError.conflict) {
            try await service.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        }

        #expect(database.conflictingSaves == 3)
        let tripSave = "save:" + TripSaveLog()
        #expect(database.log == [tripSave, "delete:6", tripSave, "delete:6", tripSave, "delete:6"])
        #expect(server.records.isEmpty)
    }

    /// A rollback that never succeeds must be reported, not swallowed after the last retry (r2-3).
    @Test func CreateTripReportsAFailedRollback() async throws {
        var codes = ["111111", "222222"]
        let database = ConflictingTripSaveDatabase(
            fake: FakeCloudDatabase(server: server, userRecordName: "_agus0001"), failDeletes: true
        )
        let service = LiveTripService(
            database: database, clock: { TripFixtures.now }, makeRoomCode: { codes.removeFirst() }
        )

        await #expect(throws: TripServiceError.noNetwork) {
            try await service.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        }

        let tripSave = "save:" + TripSaveLog()
        #expect(database.log == [tripSave, "delete:6", "delete:6", "delete:6"])
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.tripType }.count == 1)
        #expect(codes == ["222222"])
    }

    /// r2-1: a valid code whose seat saves all conflict must reach the caller as `.seatConflict`, not the
    /// duplicated-code `.conflict`, so the join dialog and Siri do not ask for a new code.
    @Test func SeatRaceWhileJoiningIsNotReportedAsADuplicateCode() async throws {
        let created = try await Phone("_agus0001", makeRoomCode: { "111111" })
            .CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let database = ConflictingSeatSaveDatabase(
            fake: FakeCloudDatabase(server: server, userRecordName: "_citra42C")
        )
        let joiner = LiveTripService(database: database, clock: { TripFixtures.now })

        await #expect(throws: TripServiceError.seatConflict) {
            _ = try await joiner.JoinTrip(roomCode: created.state.trip.roomCode, profile: nil)
        }
        #expect(database.seatSaveAttempts == 3)
    }
}

/// How many cars the server holds, to prove a refused join wrote none (r2-3).
private func ParticipantCount(in server: FakeCloudServer) -> Int {
    server.records.values.filter { $0.recordType == TripRecordMapper.participantType }.count
}

/// The record types one `CreateTrip` attempt saves, in order: trip, three stops, leader, route.
private func TripSaveLog() -> String {
    [TripRecordMapper.tripType, TripRecordMapper.waypointType, TripRecordMapper.waypointType,
     TripRecordMapper.waypointType, TripRecordMapper.participantType, TripRecordMapper.routeType]
        .joined(separator: ",")
}

/// A phone whose seat saves always lose to another phone, to pin the failed-join error (r2-1).
private final class ConflictingSeatSaveDatabase: CloudDatabase {
    private let fake: FakeCloudDatabase
    private(set) var seatSaveAttempts = 0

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
        let accountSeat = TripRecordMapper.SeatRecordID(forAccount: "_citra42C")
        if records.contains(where: { $0.recordID == accountSeat }) {
            seatSaveAttempts += 1
            throw CKError(.serverRecordChanged)
        }
        try await fake.Save(records, savePolicy: savePolicy)
    }

    func Delete(_ recordIDs: [CKRecord.ID]) async throws { try await fake.Delete(recordIDs) }
}

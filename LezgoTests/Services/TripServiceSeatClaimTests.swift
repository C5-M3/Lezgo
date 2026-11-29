//
//  TripServiceSeatClaimTests.swift
//  LezgoTests
//
//  Created by Oky Faishal on 29/11/26.
//

import CloudKit
import Foundation
import Testing
@testable import Lezgo

extension TripServiceSeatTests {
    /// #382: both phones save one deterministic member record before claiming. A phone whose claim fails must not
    /// roll that record back when the other phone's live seat already points at it.
    @Test
    func FailedSeatClaimKeepsTheOtherPhonesCar() async throws {
        let phones = SeatPhones(.live)
        let server = try #require(phones.server)
        let plan = TripPlanFixtures.tunjunganToPakuwon
        let created = try await phones.other.CreateTrip(plan: plan, profile: nil)
        let roomCode = created.state.trip.roomCode
        // Neither phone sees a participant by query yet, so both save the same deterministic member record.
        server.FreezeQueryIndex()
        let joined = try await phones.first.JoinTrip(roomCode: roomCode, profile: nil)

        let failing = LiveTripService(
            database: FailingSeatDatabase(server: server, userRecordName: SeatPhones.accountName),
            clock: { TripFixtures.now }
        )
        await #expect(throws: TripServiceError.noNetwork) {
            _ = try await failing.JoinTrip(roomCode: roomCode, profile: nil)
        }

        server.CatchUpQueryIndex()
        let state = try await phones.other.FetchTrip(tripID: created.state.trip.id)
        #expect(state.participants.contains { $0.id == joined.myParticipantID })
        let mine = try #require(try await phones.first.MyTrip())
        #expect(mine.myParticipantID == joined.myParticipantID)
    }

    /// #382 round 2: hold the winner after it saved the member record but before it stored its seat. A phone whose
    /// seat save fails with a write error must not roll that record back while the live seat is still missing.
    @Test
    func FailedSeatClaimBeforeTheWinnerStoresItsSeatKeepsTheCar() async throws {
        let phones = SeatPhones(.live)
        let server = try #require(phones.server)
        let created = try await phones.other.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        let roomCode = created.state.trip.roomCode
        server.FreezeQueryIndex()

        let gate = GatedSeatSave(server: server)
        let winner = LiveTripService(
            database: gate,
            clock: { TripFixtures.now },
            pollInterval: .milliseconds(5)
        )
        let winnerTask = Task { try await winner.JoinTrip(roomCode: roomCode, profile: nil) }
        await gate.WaitForSeatSave()

        let failing = LiveTripService(
            database: FailingSeatDatabase(server: server, userRecordName: SeatPhones.accountName),
            clock: { TripFixtures.now }
        )
        await #expect(throws: TripServiceError.noNetwork) {
            _ = try await failing.JoinTrip(roomCode: roomCode, profile: nil)
        }

        gate.ReleaseSeatSave()
        let joined = try await winnerTask.value
        server.CatchUpQueryIndex()
        let state = try await phones.other.FetchTrip(tripID: tripID)
        #expect(state.participants.contains { $0.id == joined.myParticipantID })
        let mine = try #require(try await winner.MyTrip())
        #expect(mine.myParticipantID == joined.myParticipantID)
    }

    /// #389: when a live seat proves the records are not another phone's car, a failed cleanup delete must be retried
    /// instead of silently leaving an orphan trip that another phone could join.
    @Test
    func RefusedSeatClaimRetriesCleanupAndDeletesTheOrphan() async throws {
        let server = FakeCloudServer()
        let database = CleanupFailureCloudDatabase(
            fake: FakeCloudDatabase(server: server, userRecordName: "_agus0001"), failuresBeforeSuccess: 1
        )
        let phone = LiveTripService(database: database, clock: { TripFixtures.now })
        let created = try await phone.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let orphanID = UUID()
        let orphan = TripRecordMapper.MakeRecord(Participant.Joining(
            id: orphanID, tripID: UUID(), userRecordID: "_agus0001", profile: nil, isLeader: false, at: TripFixtures.now
        ))
        try server.Save(orphan, savePolicy: .allKeys)
        database.FailDeletes()

        await #expect(throws: TripServiceError.alreadyInTrip) {
            try await phone.ClaimSeat(tripID: UUID(), participantID: UUID(), undoingWith: [orphan])
        }
        #expect(database.deleteAttempts == 2)
        #expect(server.records[TripRecordMapper.RecordID(orphanID)] == nil)
        #expect(try await phone.MyTrip()?.state.trip.id == created.state.trip.id)
    }

    /// #389: if every cleanup delete fails, the phone must report that failure rather than pretend the claim was
    /// cleanly rolled back.
    @Test
    func RefusedSeatClaimReportsCleanupFailureAfterRetries() async throws {
        let server = FakeCloudServer()
        let database = CleanupFailureCloudDatabase(
            fake: FakeCloudDatabase(server: server, userRecordName: "_agus0001"), failuresBeforeSuccess: 3
        )
        let phone = LiveTripService(database: database, clock: { TripFixtures.now })
        _ = try await phone.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let orphanID = UUID()
        let orphan = TripRecordMapper.MakeRecord(Participant.Joining(
            id: orphanID, tripID: UUID(), userRecordID: "_agus0001", profile: nil, isLeader: false, at: TripFixtures.now
        ))
        try server.Save(orphan, savePolicy: .allKeys)
        database.FailDeletes()

        await #expect(throws: TripServiceError.noNetwork) {
            try await phone.ClaimSeat(tripID: UUID(), participantID: UUID(), undoingWith: [orphan])
        }
        #expect(database.deleteAttempts == 3)
        #expect(server.records[TripRecordMapper.RecordID(orphanID)] != nil)
    }
}

/// A phone whose cleanup deletes fail a set number of times before succeeding, so the retry in `ClaimSeat` can be
/// tested without a network. Other calls forward to a `FakeCloudDatabase`.
@MainActor
private final class CleanupFailureCloudDatabase: CloudDatabase {
    private let database: FakeCloudDatabase
    private let failuresBeforeSuccess: Int
    private var failuresRemaining = 0
    private(set) var deleteAttempts = 0

    init(fake: FakeCloudDatabase, failuresBeforeSuccess: Int) {
        database = fake
        self.failuresBeforeSuccess = failuresBeforeSuccess
    }

    /// Starts failing the next `failuresBeforeSuccess` deletes.
    func FailDeletes() { failuresRemaining = failuresBeforeSuccess }

    func CurrentUserRecordName() async throws -> String { try await database.CurrentUserRecordName() }
    func Fetch(_ recordID: CKRecord.ID) async throws -> CKRecord { try await database.Fetch(recordID) }
    func Fetch(_ recordIDs: [CKRecord.ID]) async throws -> [CKRecord] { try await database.Fetch(recordIDs) }

    func Query(
        recordType: String,
        matching conditions: [String: any CKRecordValueProtocol]
    ) async throws -> [CKRecord] {
        try await database.Query(recordType: recordType, matching: conditions)
    }

    func Save(_ records: [CKRecord], savePolicy: CKModifyRecordsOperation.RecordSavePolicy) async throws {
        try await database.Save(records, savePolicy: savePolicy)
    }

    func Delete(_ recordIDs: [CKRecord.ID]) async throws {
        deleteAttempts += 1
        if failuresRemaining > 0 {
            failuresRemaining -= 1
            throw CKError(.networkUnavailable)
        }
        try await database.Delete(recordIDs)
    }
}

/// A phone whose seat save waits at a gate, so the test can hold it between saving the member record and claiming
/// the seat. It uses the same continuation pattern as `MockDirectionsService`.
@MainActor
private final class GatedSeatSave: CloudDatabase {
    private let database: FakeCloudDatabase
    private var holdsSeatSave = true
    private var didReachSeatSave = false
    private var reachedSave: CheckedContinuation<Void, Never>?
    private var heldSaves: [CheckedContinuation<Void, Never>] = []

    init(server: FakeCloudServer) {
        database = FakeCloudDatabase(server: server, userRecordName: SeatPhones.accountName)
    }

    /// Waits until the seat save is held, or returns at once when it already is.
    func WaitForSeatSave() async {
        if didReachSeatSave { return }
        await withCheckedContinuation { reachedSave = $0 }
    }

    func ReleaseSeatSave() {
        holdsSeatSave = false
        heldSaves.forEach { $0.resume() }
        heldSaves = []
    }

    func CurrentUserRecordName() async throws -> String { try await database.CurrentUserRecordName() }
    func Fetch(_ recordID: CKRecord.ID) async throws -> CKRecord { try await database.Fetch(recordID) }
    func Fetch(_ recordIDs: [CKRecord.ID]) async throws -> [CKRecord] { try await database.Fetch(recordIDs) }

    func Query(
        recordType: String,
        matching conditions: [String: any CKRecordValueProtocol]
    ) async throws -> [CKRecord] {
        try await database.Query(recordType: recordType, matching: conditions)
    }

    func Save(_ records: [CKRecord], savePolicy: CKModifyRecordsOperation.RecordSavePolicy) async throws {
        if holdsSeatSave, records.contains(where: { $0.recordID == SeatPhones.seatRecordID }) {
            didReachSeatSave = true
            reachedSave?.resume()
            reachedSave = nil
            await withCheckedContinuation { heldSaves.append($0) }
        }
        try await database.Save(records, savePolicy: savePolicy)
    }

    func Delete(_ recordIDs: [CKRecord.ID]) async throws { try await database.Delete(recordIDs) }
}

/// A phone with a brief outage: its first seat read is stale and its seat save fails, but later reads see the seat
/// the other phone claimed.
@MainActor
private final class FailingSeatDatabase: CloudDatabase {
    private let database: FakeCloudDatabase
    private var hasReadSeat = false

    init(server: FakeCloudServer, userRecordName: String) {
        database = FakeCloudDatabase(server: server, userRecordName: userRecordName)
    }

    func CurrentUserRecordName() async throws -> String { try await database.CurrentUserRecordName() }
    func Fetch(_ recordID: CKRecord.ID) async throws -> CKRecord { try await database.Fetch(recordID) }

    func Fetch(_ recordIDs: [CKRecord.ID]) async throws -> [CKRecord] {
        if recordIDs == [SeatPhones.seatRecordID], hasReadSeat == false {
            hasReadSeat = true
            return []
        }
        return try await database.Fetch(recordIDs)
    }

    func Query(
        recordType: String,
        matching conditions: [String: any CKRecordValueProtocol]
    ) async throws -> [CKRecord] {
        try await database.Query(recordType: recordType, matching: conditions)
    }

    func Save(_ records: [CKRecord], savePolicy: CKModifyRecordsOperation.RecordSavePolicy) async throws {
        if records.first?.recordID == SeatPhones.seatRecordID { throw CKError(.networkUnavailable) }
        try await database.Save(records, savePolicy: savePolicy)
    }

    func Delete(_ recordIDs: [CKRecord.ID]) async throws { try await database.Delete(recordIDs) }
}

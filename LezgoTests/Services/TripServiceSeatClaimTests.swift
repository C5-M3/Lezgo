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

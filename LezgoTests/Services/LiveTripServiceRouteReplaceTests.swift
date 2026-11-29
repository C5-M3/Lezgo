//
//  LiveTripServiceRouteReplaceTests.swift
//  LezgoTests
//

import CloudKit
import Foundation
import Testing
@testable import Lezgo

/// A route replacement that loses the trip save must not leave the records it saved behind (#383).
struct LiveTripServiceRouteReplaceTests {
    let server = FakeCloudServer()

    /// Once enabled, answers the next `conflicts` conditional Trip saves with `serverRecordChanged`, as if another
    /// phone saved the trip just before them. Setup calls happen before `Enable`, so they are not affected.
    private final class ConflictingTripSaveDatabase: CloudDatabase {
        private let fake: FakeCloudDatabase
        private var conflictsRemaining = 0

        init(server: FakeCloudServer) {
            fake = FakeCloudDatabase(server: server, userRecordName: "_agus0001")
        }

        func Enable(_ conflicts: Int) { conflictsRemaining = conflicts }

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
            if conflictsRemaining > 0,
               savePolicy == .ifServerRecordUnchanged,
               let trip = records.first(where: { $0.recordType == TripRecordMapper.tripType }) {
                conflictsRemaining -= 1
                throw CKError(.serverRecordChanged, userInfo: [CKRecordChangedErrorServerRecordKey: trip])
            }
            try await fake.Save(records, savePolicy: savePolicy)
        }

        func Delete(_ recordIDs: [CKRecord.ID]) async throws { try await fake.Delete(recordIDs) }
    }

    private func ConflictingPhone() -> (phone: LiveTripService, database: ConflictingTripSaveDatabase) {
        let database = ConflictingTripSaveDatabase(server: server)
        let phone = LiveTripService(
            database: database,
            clock: { TripFixtures.now },
            pollInterval: .milliseconds(5)
        )
        return (phone, database)
    }

    /// A conflict on the first attempt must drop its candidate records before the retry saves its own, so the group
    /// ends up with one route version and one set of waypoints.
    @Test func RouteReplaceAfterOneConflictKeepsOneRoute() async throws {
        let (agus, database) = ConflictingPhone()
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        try await agus.StartTrip(tripID: tripID, by: created.myParticipantID)
        database.Enable(1)

        try await agus.StartNewDestination(
            TripPlanFixtures.ciputraToPakuwonCity,
            tripID: tripID,
            by: created.myParticipantID
        )

        let state = try await agus.FetchTrip(tripID: tripID)
        #expect(state.trip.routeVersion == 2)
        #expect(state.route?.version == 2)
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.routeType }.count == 1)
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.waypointType }.count == 2)
    }

    /// When every attempt conflicts, the last candidates are cleaned up too and the caller gets `.conflict`.
    @Test func RouteReplaceAfterThreeConflictsLeavesNoOrphans() async throws {
        let (agus, database) = ConflictingPhone()
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        try await agus.StartTrip(tripID: tripID, by: created.myParticipantID)
        database.Enable(3)

        await #expect(throws: TripServiceError.conflict) {
            try await agus.StartNewDestination(
                TripPlanFixtures.ciputraToPakuwonCity,
                tripID: tripID,
                by: created.myParticipantID
            )
        }

        let state = try await agus.FetchTrip(tripID: tripID)
        #expect(state.trip.routeVersion == 1)
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.routeType }.count == 1)
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.waypointType }.count == 3)
    }
}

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

    /// One phone whose conditional Trip saves, Deletes or save replies can fail on demand. Setup calls happen
    /// before any failure is enabled, so they are not affected.
    private final class ConflictingTripSaveDatabase: CloudDatabase {
        private let fake: FakeCloudDatabase
        private var conflictsRemaining = 0
        private var deleteFailuresRemaining = 0
        private var networkErrorAfterTripSave = false
        private var beforeTripSave: (() async throws -> Void)?
        private(set) var conditionalTripSaves = 0

        init(server: FakeCloudServer) {
            fake = FakeCloudDatabase(server: server, userRecordName: "_agus0001")
        }

        func Enable(_ conflicts: Int) { conflictsRemaining = conflicts }
        func FailDeletes(_ count: Int) { deleteFailuresRemaining = count }
        func FailNextTripSaveWithNetworkAfterSaving() { networkErrorAfterTripSave = true }
        /// Runs just before a conditional trip save, so a test can end the trip from another phone mid-race.
        func BeforeTripSave(_ action: @escaping () async throws -> Void) { beforeTripSave = action }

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
            let isTripSave = savePolicy == .ifServerRecordUnchanged
                && records.contains(where: { $0.recordType == TripRecordMapper.tripType })
            if isTripSave { try await beforeTripSave?() }
            if conflictsRemaining > 0, isTripSave,
               let trip = records.first(where: { $0.recordType == TripRecordMapper.tripType }) {
                conflictsRemaining -= 1
                conditionalTripSaves += 1
                throw CKError(.serverRecordChanged, userInfo: [CKRecordChangedErrorServerRecordKey: trip])
            }
            try await fake.Save(records, savePolicy: savePolicy)
            // The server may accept a save and then lose the reply. That is not proof the trip refused this version.
            if isTripSave, networkErrorAfterTripSave {
                networkErrorAfterTripSave = false
                conditionalTripSaves += 1
                throw CKError(.networkUnavailable)
            }
        }

        func Delete(_ recordIDs: [CKRecord.ID]) async throws {
            if deleteFailuresRemaining > 0 {
                deleteFailuresRemaining -= 1
                throw CKError(.networkUnavailable)
            }
            try await fake.Delete(recordIDs)
        }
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

    /// A trip save that succeeds but reports a network error may have been accepted: deleting this attempt's records
    /// would leave `routeVersion` pointing at a route nobody can read.
    @Test func AmbiguousTripSaveFailureKeepsTheNewRoute() async throws {
        let (agus, database) = ConflictingPhone()
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        try await agus.StartTrip(tripID: tripID, by: created.myParticipantID)
        database.FailNextTripSaveWithNetworkAfterSaving()

        await #expect(throws: TripServiceError.noNetwork) {
            try await agus.StartNewDestination(
                TripPlanFixtures.ciputraToPakuwonCity,
                tripID: tripID,
                by: created.myParticipantID
            )
        }

        let state = try await agus.FetchTrip(tripID: tripID)
        #expect(state.trip.routeVersion == 2)
        #expect(state.route?.version == 2)
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.routeType }.count == 2)
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.waypointType }.count == 5)
    }

    /// A failed cleanup delete is retried before the replacement runs again, so every abandoned attempt leaves the
    /// server exactly as it found it even when none of them wins the trip save.
    @Test func RouteReplaceRetriesAFailedCleanupDelete() async throws {
        let (agus, database) = ConflictingPhone()
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        try await agus.StartTrip(tripID: tripID, by: created.myParticipantID)
        database.Enable(3)
        database.FailDeletes(1)

        await #expect(throws: TripServiceError.conflict) {
            try await agus.StartNewDestination(
                TripPlanFixtures.ciputraToPakuwonCity,
                tripID: tripID,
                by: created.myParticipantID
            )
        }

        #expect(database.conditionalTripSaves == 3)
        let state = try await agus.FetchTrip(tripID: tripID)
        #expect(state.trip.routeVersion == 1)
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.routeType }.count == 1)
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.waypointType }.count == 3)
    }

    /// When cleanup keeps failing, the caller hears the cleanup error and the operation stops: retrying would pile
    /// up orphan records while pretending the attempt was clean.
    @Test func RouteReplaceStopsWhenCleanupKeepsFailing() async throws {
        let (agus, database) = ConflictingPhone()
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        try await agus.StartTrip(tripID: tripID, by: created.myParticipantID)
        database.Enable(3)
        database.FailDeletes(Int.max)

        await #expect(throws: TripServiceError.noNetwork) {
            try await agus.StartNewDestination(
                TripPlanFixtures.ciputraToPakuwonCity,
                tripID: tripID,
                by: created.myParticipantID
            )
        }

        #expect(database.conditionalTripSaves == 1)
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.routeType }.count == 2)
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.waypointType }.count == 5)
    }

    /// A retained destination must keep the stamp of the route readers still see when every attempt loses the trip
    /// save. Re-saving it in an abandoned attempt stamps it with the lost route's time and makes
    /// `TripRecordReader.CurrentWaypoints` drop it from the route the group still has (#439).
    @Test func AbandonedReplaceAfterThreeConflictsKeepsTheRetainedDestination() async throws {
        let (agus, database) = ConflictingPhone()
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        let leaderID = created.myParticipantID
        let destinationID = try #require(created.state.waypoints.last?.id)
        try await agus.StartTrip(tripID: tripID, by: leaderID)
        server.AdvanceClock(by: 10)
        database.Enable(3)

        await #expect(throws: TripServiceError.conflict) {
            try await agus.SaveRoute(
                TripPlanFixtures.ciputraToPakuwonCity,
                tripID: tripID,
                by: leaderID
            )
        }

        let state = try await agus.FetchTrip(tripID: tripID)
        #expect(state.waypoints.count == 3)
        #expect(state.destination?.id == destinationID)
    }

    /// A cleanup that keeps failing cannot roll the attempt back, so its re-saved destination would be the only
    /// trace of the lost route and would fall outside the reader's two-second window (#439).
    @Test func AbandonedReplaceWithFailedCleanupKeepsTheRetainedDestination() async throws {
        let (agus, database) = ConflictingPhone()
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        let leaderID = created.myParticipantID
        let destinationID = try #require(created.state.waypoints.last?.id)
        try await agus.StartTrip(tripID: tripID, by: leaderID)
        server.AdvanceClock(by: 10)
        database.Enable(1)
        database.FailDeletes(Int.max)

        await #expect(throws: TripServiceError.noNetwork) {
            try await agus.SaveRoute(
                TripPlanFixtures.ciputraToPakuwonCity,
                tripID: tripID,
                by: leaderID
            )
        }

        let state = try await agus.FetchTrip(tripID: tripID)
        #expect(state.waypoints.count == 3)
        #expect(state.destination?.id == destinationID)
    }

    /// When another phone ends the trip during the conditional save, the abandoned attempt must leave the
    /// destination as it was, so the recap still shows it (#439).
    @Test func AbandonedReplaceWhenTripEndsKeepsTheRetainedDestination() async throws {
        let (agus, database) = ConflictingPhone()
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        let leaderID = created.myParticipantID
        let destinationID = try #require(created.state.waypoints.last?.id)
        try await agus.StartTrip(tripID: tripID, by: leaderID)
        let other = LiveTripService(
            database: FakeCloudDatabase(server: server, userRecordName: "_citra1234"),
            clock: { TripFixtures.now }
        )
        server.AdvanceClock(by: 10)
        database.BeforeTripSave {
            try await other.EndTrip(tripID: tripID, by: leaderID)
        }

        await #expect(throws: TripServiceError.tripEnded) {
            try await agus.SaveRoute(
                TripPlanFixtures.ciputraToPakuwonCity,
                tripID: tripID,
                by: leaderID
            )
        }

        let state = try await agus.FetchTrip(tripID: tripID)
        #expect(state.waypoints.count == 3)
        #expect(state.destination?.id == destinationID)
    }

    /// The accepted attempt does stamp the retained destination, so readers bind it to the new route even when the
    /// two saves are seconds apart. Guards against fixing the race by never saving the kept record at all.
    @Test func AcceptedReplaceStampsTheRetainedDestination() async throws {
        let (agus, _) = ConflictingPhone()
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        let leaderID = created.myParticipantID
        let destinationID = try #require(created.state.waypoints.last?.id)
        try await agus.StartTrip(tripID: tripID, by: leaderID)
        server.AdvanceClock(by: 10)

        try await agus.SaveRoute(TripPlanFixtures.ciputraToPakuwonCity, tripID: tripID, by: leaderID)

        let state = try await agus.FetchTrip(tripID: tripID)
        #expect(state.trip.routeVersion == 2)
        #expect(state.waypoints.count == 2)
        #expect(state.waypoints.last?.id == destinationID)
    }
}

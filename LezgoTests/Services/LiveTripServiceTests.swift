//
//  LiveTripServiceTests.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 26/10/26.
//

import CloudKit
import Foundation
import Testing
@testable import Lezgo

/// Rules only `LiveTripService` has: CloudKit records, errors and polling. The shared rules are in the
/// `TripService*Tests` suites.
struct LiveTripServiceTests {
    let server = FakeCloudServer()

    /// Stops the first Trip save until the test releases it, so two calls can hold the same stale record at once.
    private actor TripSaveGate {
        private var isEnabled = false
        private var didPause = false
        private var isReleased = false
        private var pauseWaiters: [CheckedContinuation<Void, Never>] = []
        private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

        func Enable() { isEnabled = true }

        func PauseFirstSave() async {
            guard isEnabled, didPause == false else { return }
            didPause = true
            let waiters = pauseWaiters
            pauseWaiters = []
            for waiter in waiters { waiter.resume() }
            guard isReleased == false else { return }
            await withCheckedContinuation { releaseWaiters.append($0) }
        }

        func WaitUntilFirstSavePaused() async {
            guard didPause == false else { return }
            await withCheckedContinuation { pauseWaiters.append($0) }
        }

        func ReleaseFirstSave() {
            isReleased = true
            let waiters = releaseWaiters
            releaseWaiters = []
            for waiter in waiters { waiter.resume() }
        }
    }

    /// Forwards every request to the fake, except that the first Trip save waits on the gate.
    private final class GatedCloudDatabase: CloudDatabase {
        private let fake: FakeCloudDatabase
        private let gate: TripSaveGate

        init(server: FakeCloudServer, userRecordName: String?, gate: TripSaveGate) {
            fake = FakeCloudDatabase(server: server, userRecordName: userRecordName)
            self.gate = gate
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
            if records.contains(where: { $0.recordType == TripRecordMapper.tripType }) {
                await gate.PauseFirstSave()
            }
            try await fake.Save(records, savePolicy: savePolicy)
        }

        func Delete(_ recordIDs: [CKRecord.ID]) async throws { try await fake.Delete(recordIDs) }
    }

    private func GatedPhone(_ gate: TripSaveGate) -> LiveTripService {
        LiveTripService(
            database: GatedCloudDatabase(server: server, userRecordName: "_agus0001", gate: gate),
            clock: { TripFixtures.now },
            pollInterval: .milliseconds(5)
        )
    }

    /// Hands a phone a trip record read earlier, so its write lands after another phone changed the trip.
    private final class StaleTripReadDatabase: CloudDatabase {
        private let fake: FakeCloudDatabase
        private let staleTrip: CKRecord

        init(server: FakeCloudServer, userRecordName: String?, staleTrip: CKRecord) {
            fake = FakeCloudDatabase(server: server, userRecordName: userRecordName)
            self.staleTrip = staleTrip
        }

        func CurrentUserRecordName() async throws -> String { try await fake.CurrentUserRecordName() }
        func Fetch(_ recordID: CKRecord.ID) async throws -> CKRecord {
            if recordID == staleTrip.recordID { return staleTrip }
            return try await fake.Fetch(recordID)
        }
        func Fetch(_ recordIDs: [CKRecord.ID]) async throws -> [CKRecord] { try await fake.Fetch(recordIDs) }
        func Query(
            recordType: String,
            matching conditions: [String: any CKRecordValueProtocol]
        ) async throws -> [CKRecord] {
            try await fake.Query(recordType: recordType, matching: conditions)
        }
        func Save(_ records: [CKRecord], savePolicy: CKModifyRecordsOperation.RecordSavePolicy) async throws {
            try await fake.Save(records, savePolicy: savePolicy)
        }
        func Delete(_ recordIDs: [CKRecord.ID]) async throws { try await fake.Delete(recordIDs) }
    }

    private func Phone(
        _ userRecordName: String?,
        makeRoomCode: @escaping () -> String = { "897654" }
    ) -> LiveTripService {
        LiveTripService(
            database: FakeCloudDatabase(server: server, userRecordName: userRecordName),
            clock: { TripFixtures.now },
            pollInterval: .milliseconds(5),
            makeRoomCode: makeRoomCode
        )
    }

    @Test func RoomCodeInUseIsNotGivenTwice() async throws {
        var codes = ["111111", "111111", "222222"]
        let makeRoomCode = { codes.removeFirst() }

        let first = try await Phone("_one", makeRoomCode: makeRoomCode)
            .CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let second = try await Phone("_two", makeRoomCode: makeRoomCode)
            .CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)

        #expect(first.state.trip.roomCode == "111111")
        #expect(second.state.trip.roomCode == "222222")
    }

    @Test func CreatedTripIsStoredAsCloudKitRecords() async throws {
        let session = try await Phone("_agus0001").CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)

        let types = server.records.values.map(\.recordType).sorted()
        // The "Trail" is the account's seat (ADR 0031), not a footprint: the footprint is saved when the leader drives.
        #expect(types == ["Participant", "Route", "Trail", "Trip", "Waypoint", "Waypoint", "Waypoint"])
        let seat = try #require(server.records[TripRecordMapper.SeatRecordID(forAccount: "_agus0001")])
        #expect(TripRecordMapper.MakeSeat(from: seat)?.tripID == session.state.trip.id)
        let trip = try #require(server.records[TripRecordMapper.RecordID(session.state.trip.id)])
        #expect(trip["roomCode"] as? String == "897654")
    }

    @Test func PhoneWithoutICloudCannotCreateATrip() async {
        await #expect(throws: TripServiceError.notSignedInToICloud) {
            try await Phone(nil).CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        }
    }

    @Test func PhoneWithoutICloudCannotJoin() async throws {
        let created = try await Phone("_agus0001").CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)

        await #expect(throws: TripServiceError.notSignedInToICloud) {
            try await Phone(nil).JoinTrip(roomCode: created.state.trip.roomCode, profile: nil)
        }
    }

    @Test func NoNetworkIsReportedClearly() async throws {
        let created = try await Phone("_agus0001").CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        server.failure = CKError(.networkUnavailable)

        await #expect(throws: TripServiceError.noNetwork) {
            try await Phone("_budi7F3A").JoinTrip(roomCode: created.state.trip.roomCode, profile: nil)
        }
    }

    @Test func UpdatesKeepGoingWhileTheNetworkIsDown() async throws {
        let agus = Phone("_agus0001")
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        var updates = Phone("_budi7F3A").TripUpdates(tripID: tripID).makeAsyncIterator()
        let first = await updates.next()

        server.failure = CKError(.networkUnavailable)
        try await Task.sleep(for: .milliseconds(30))
        server.failure = nil
        try await agus.StartTrip(tripID: tripID, by: created.myParticipantID)
        let second = await updates.next()

        #expect(first?.trip.status == .lobby)
        #expect(second?.trip.status == .inTrip)
    }

    @Test func UpdatesDoNotRepeatAnUnchangedTrip() async throws {
        let agus = Phone("_agus0001")
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        var updates = Phone("_budi7F3A").TripUpdates(tripID: tripID).makeAsyncIterator()

        _ = await updates.next()
        try await Task.sleep(for: .milliseconds(30))
        try await agus.StartTrip(tripID: tripID, by: created.myParticipantID)
        let next = await updates.next()

        #expect(next?.trip.status == .inTrip)
    }

    @Test func LocationIsSavedWithOneRequest() async throws {
        let agus = Phone("_agus0001")
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let reads = server.handOutCount
        let saves = server.saveCount
        let update = LocationUpdate(
            coordinate: TripFixtures.ciputraWorld,
            speedKmh: 40,
            motionState: .driving,
            recordedAt: TripFixtures.now
        )

        try await agus.UpdateLocation(update, participantID: created.myParticipantID, tripID: created.state.trip.id)

        #expect(server.handOutCount == reads)
        #expect(server.saveCount == saves + 1)
        let me = try await agus.FetchTrip(tripID: created.state.trip.id).participants.first
        #expect(me?.coordinate == TripFixtures.ciputraWorld)
        #expect(me?.displayName.isEmpty == true)
    }

    /// A route change saved while a checkpoint holds a stale trip must not put the old route version back.
    @Test func ConcurrentCheckpointAndRouteChangeKeepTheNewRouteVersion() async throws {
        let gate = TripSaveGate()
        let agus = GatedPhone(gate)
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        try await agus.StartTrip(tripID: tripID, by: created.myParticipantID)
        await gate.Enable()

        // The checkpoint reads the trip and stops at its save. The route change then reads the same trip, saves
        // Route v2 and wins the trip save while the checkpoint is still holding the older record.
        let checkpoint = Task {
            try await agus.AdvanceCheckpoint(to: 2, tripID: tripID, by: created.myParticipantID)
        }
        await gate.WaitUntilFirstSavePaused()
        try await agus.SaveRoute(TripPlanFixtures.ciputraToPakuwonCity, tripID: tripID, by: created.myParticipantID)
        await gate.ReleaseFirstSave()
        try await checkpoint.value

        let state = try await agus.FetchTrip(tripID: tripID)
        #expect(state.trip.routeVersion == 2)
        #expect(state.route?.version == 2)
    }

    /// A route change holding a stale trip must not reopen a trip that ended while it was saving.
    @Test func RouteChangeAfterEndTripDoesNotReopenTheTrip() async throws {
        let gate = TripSaveGate()
        let agus = GatedPhone(gate)
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        try await agus.StartTrip(tripID: tripID, by: created.myParticipantID)
        await gate.Enable()

        // The route change saves the new Route and stops at the Trip save. EndTrip ends the trip in between.
        let routeChange = Task {
            try await agus.SaveRoute(TripPlanFixtures.ciputraToPakuwonCity, tripID: tripID, by: created.myParticipantID)
        }
        await gate.WaitUntilFirstSavePaused()
        try await agus.EndTrip(tripID: tripID, by: created.myParticipantID)
        await gate.ReleaseFirstSave()

        await #expect(throws: TripServiceError.tripEnded) {
            try await routeChange.value
        }

        let state = try await agus.FetchTrip(tripID: tripID)
        #expect(state.trip.status == .ended)
        // The abandoned attempt's new start and route must go, or FetchTrip and the recap see duplicates (#383).
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.waypointType }.count == 3)
        #expect(server.records.values.filter { $0.recordType == TripRecordMapper.routeType }.count == 1)
    }

    /// Ending from a trip read before a route change must not write the old route version back over the new route.
    @Test func EndTripAfterAConcurrentRouteChangeKeepsTheNewRoute() async throws {
        let agus = Phone("_agus0001")
        let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let tripID = created.state.trip.id
        try await agus.StartTrip(tripID: tripID, by: created.myParticipantID)
        let staleTrip = try await FakeCloudDatabase(server: server, userRecordName: "_agus0001")
            .Fetch(TripRecordMapper.RecordID(tripID))
        let stalePhone = LiveTripService(
            database: StaleTripReadDatabase(
                server: server, userRecordName: "_agus0001", staleTrip: staleTrip
            ),
            clock: { TripFixtures.now }
        )

        // The route change publishes v2 and removes v1 before the stale reader ends the trip from its v1 copy.
        try await agus.StartNewDestination(
            TripPlanFixtures.ciputraToPakuwonCity,
            tripID: tripID,
            by: created.myParticipantID
        )
        try await stalePhone.EndTrip(tripID: tripID, by: created.myParticipantID)

        let state = try await agus.FetchTrip(tripID: tripID)
        #expect(state.trip.status == .ended)
        #expect(state.trip.routeVersion == 2)
        #expect(state.route?.version == 2)
        #expect(state.waypoints.count == 2)
    }
}

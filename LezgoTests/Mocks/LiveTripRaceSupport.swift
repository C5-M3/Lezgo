//
//  LiveTripRaceSupport.swift
//  LezgoTests
//

import CloudKit
import Foundation
import Testing
@testable import Lezgo

/// A live group whose server a test can hook into between a participant fetch and its save (SYNC-06, #387).
enum LiveTripRaceSupport {
    private static let budiRecordName = "_budi7F3A"

    struct Group {
        let server: FakeCloudServer
        let agus: LiveTripService
        let tripID: UUID
        let budiID: UUID
    }

    /// A live group on the road with its server exposed, so a test can hook into the fetch/save gap.
    static func MakeGroup() async throws -> Group {
        let server = FakeCloudServer()
        func Phone(_ name: String) -> LiveTripService {
            LiveTripService(
                database: FakeCloudDatabase(server: server, userRecordName: name),
                clock: { TripFixtures.now },
                pollInterval: .milliseconds(5)
            )
        }
        let agus = Phone("_agus0001")
        let budi = Phone(budiRecordName)
        let created = try await agus.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon, profile: TripPlanFixtures.agusProfile
        )
        let joined = try await budi.JoinTrip(
            roomCode: created.state.trip.roomCode, profile: TripPlanFixtures.budiProfile
        )
        try await agus.StartTrip(tripID: created.state.trip.id, by: created.myParticipantID)
        return Group(server: server, agus: agus, tripID: created.state.trip.id, budiID: joined.myParticipantID)
    }

    /// Budi's participant as Agus's phone sees it.
    static func SavedBudi(in group: Group) async throws -> Participant {
        try #require(try await group.agus.FetchTrip(tripID: group.tripID).participants.first {
            $0.id == group.budiID
        })
    }

    /// Budi's phone with a database that saves a fresh location during the fetch a field save makes.
    static func SavingBudi(in group: Group, update: LocationUpdate) -> LiveTripService {
        LiveTripService(
            database: LocationBetweenFetchAndSaveDatabase(
                fake: FakeCloudDatabase(server: group.server, userRecordName: budiRecordName),
                participantID: group.budiID,
                update: update
            ),
            clock: { TripFixtures.now }
        )
    }

    /// Saves a fresh location for one participant during the fetch a field save makes, reproducing a GPS update
    /// landing between that fetch and the save (SYNC-06, #387).
    final class LocationBetweenFetchAndSaveDatabase: CloudDatabase {
        private let fake: FakeCloudDatabase
        private let participantRecordID: CKRecord.ID
        private let update: LocationUpdate
        private var injected = false

        init(fake: FakeCloudDatabase, participantID: UUID, update: LocationUpdate) {
            self.fake = fake
            self.participantRecordID = TripRecordMapper.RecordID(participantID)
            self.update = update
        }

        func CurrentUserRecordName() async throws -> String {
            try await fake.CurrentUserRecordName()
        }

        func Fetch(_ recordID: CKRecord.ID) async throws -> CKRecord {
            let record = try await fake.Fetch(recordID)
            if recordID == participantRecordID, injected == false {
                injected = true
                var location = CKRecord(recordType: TripRecordMapper.participantType, recordID: recordID)
                TripRecordMapper.WriteLocation(update, into: location)
                try await fake.Save([location], savePolicy: .changedKeys)
            }
            return record
        }

        func Fetch(_ recordIDs: [CKRecord.ID]) async throws -> [CKRecord] {
            try await fake.Fetch(recordIDs)
        }

        func Query(
            recordType: String,
            matching conditions: [String: any CKRecordValueProtocol]
        ) async throws -> [CKRecord] {
            try await fake.Query(recordType: recordType, matching: conditions)
        }

        func Save(_ records: [CKRecord], savePolicy: CKModifyRecordsOperation.RecordSavePolicy) async throws {
            try await fake.Save(records, savePolicy: savePolicy)
        }

        func Delete(_ recordIDs: [CKRecord.ID]) async throws {
            try await fake.Delete(recordIDs)
        }
    }
}

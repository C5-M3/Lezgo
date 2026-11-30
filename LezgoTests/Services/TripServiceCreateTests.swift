//
//  TripServiceCreateTests.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 26/10/26.
//

import CloudKit
import Foundation
import Testing
@testable import Lezgo

/// How `TripService.CreateTrip` behaves, for both implementations (ADR 0017).
struct TripServiceCreateTests {
    @Test(arguments: TripPhones.Kind.allCases)
    func NewTripWaitsInTheLobbyWithTheCreatorAsLeader(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let session = try await phones.agus.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon,
            profile: TripPlanFixtures.agusProfile
        )
        let state = session.state

        #expect(state.trip.status == .lobby)
        #expect(state.trip.leaderParticipantID == session.myParticipantID)
        #expect(state.trip.currentWaypointIndex == 0)
        #expect(state.trip.routeVersion == 1)
        #expect(state.leader?.displayName == "Agus")
        #expect(state.participants.count == 1)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func LeaderWithoutAChosenAvatarIsYellow(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let session = try await phones.agus.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon,
            profile: TripPlanFixtures.agusProfile
        )

        #expect(session.state.leader?.avatar == .yellow)
    }

    /// #290: the avatar picked in an earlier trip is not carried over; whoever creates a trip starts yellow.
    @Test(arguments: TripPhones.Kind.allCases)
    func LeaderWhoPickedAnotherAvatarBeforeStartsYellow(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        var profile = TripPlanFixtures.agusProfile
        profile.avatar = .pink

        let session = try await phones.agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: profile)

        #expect(session.state.leader?.avatar == .yellow)
    }

    /// #415: the trip and the seat are committed before `CreateTrip` answers. A caller that cancels while waiting
    /// therefore cannot roll back by dropping the returned session; it must keep and show it.
    @Test(arguments: TripPhones.Kind.allCases)
    func CreateTripCommitsBeforeItAnswers(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let session = try await phones.agus.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon,
            profile: TripPlanFixtures.agusProfile
        )

        let mine = try #require(try await phones.agus.MyTrip())
        #expect(mine.state.trip.id == session.state.trip.id)
        #expect(mine.myParticipantID == session.myParticipantID)
        await #expect(throws: TripServiceError.alreadyInTrip) {
            try await phones.agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        }
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func NewTripHasASixDigitRoomCode(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let session = try await phones.agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
        let roomCode = session.state.trip.roomCode

        #expect(roomCode.count == 6)
        #expect(roomCode.allSatisfy { $0.isASCII && $0.isNumber })
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func NewTripKeepsTheWaypointsInOrder(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let session = try await phones.agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)

        #expect(session.state.waypoints.map(\.orderIndex) == [0, 1, 2])
        #expect(session.state.waypoints.map(\.kind) == [.start, .checkpoint, .destination])
        #expect(session.state.destination?.name == "Pakuwon mall")
        #expect(session.state.route?.version == 1)
        #expect(session.state.route?.polyline == TripPlanFixtures.tunjunganToPakuwon.polyline)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func PlanWithoutADestinationIsRejected(kind: TripPhones.Kind) async {
        let phones = TripPhones(kind)
        let plan = TripPlan(waypoints: [TripPlanFixtures.tunjunganToPakuwon.waypoints[0]], polyline: [])

        await #expect(throws: TripServiceError.notAllowed) {
            try await phones.agus.CreateTrip(plan: plan, profile: nil)
        }
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func WithoutANameTheLeaderIsCalledLeader(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let session = try await phones.budi.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)

        // No name is saved, so a name typed later is never mixed up with a made-up one.
        let leader = try #require(session.state.leader)
        #expect(leader.displayName.isEmpty)
        #expect(session.state.DisplayName(of: leader) == "Leader")
    }

    /// A cancellation between the trip save and the seat claim must leave no trip nobody can resume (review r2-3),
    /// and must reach the caller as cancellation rather than "No internet" (review r2-4).
    @Test func CancellationAfterTheTripSaveLeavesNoOrphan() async throws {
        let server = FakeCloudServer()
        let database = FakeCloudDatabase(server: server, userRecordName: "_agus0001")
        let service = LiveTripService(database: database, clock: { TripFixtures.now })
        var creating: Task<TripSession, Error>?
        database.afterSave = {
            guard creating != nil else { return }
            creating?.cancel()
            server.nextFailure = CancellationError()
        }
        // Hold the task until the hook is installed; a plain `Task {}` could start before `creating` is set.
        let (ready, readyContinuation) = AsyncStream<Void>.makeStream()
        let task = Task {
            for await _ in ready { break }
            return try await service.CreateTrip(
                plan: TripPlanFixtures.tunjunganToPakuwon,
                profile: TripPlanFixtures.agusProfile
            )
        }
        creating = task
        readyContinuation.yield()
        readyContinuation.finish()

        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(server.records.isEmpty)
    }

    /// A seat save that landed but reported a failure must be recognised through the live seat. Deleting the trip
    /// records then would erase an active trip and its leader (review r3-3).
    @Test func SeatSavedButItsResponseFailedKeepsTheTrip() async throws {
        let server = FakeCloudServer()
        let database = SeatSaveResponseFailedDatabase(
            fake: FakeCloudDatabase(server: server, userRecordName: SeatPhones.accountName)
        )
        let service = LiveTripService(database: database, clock: { TripFixtures.now })

        let session = try await service.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon,
            profile: TripPlanFixtures.agusProfile
        )

        #expect(database.didFailSeatSave)
        let mine = try #require(try await service.MyTrip())
        #expect(mine.state.trip.id == session.state.trip.id)
        let state = try await service.FetchTrip(tripID: session.state.trip.id)
        #expect(state.participants.count == 1)
        #expect(state.participants.first?.id == session.myParticipantID)
    }
}

/// Fails the first seat save after the fake server already stored it, like a dropped CloudKit response.
@MainActor
private final class SeatSaveResponseFailedDatabase: CloudDatabase {
    private let database: FakeCloudDatabase
    private(set) var didFailSeatSave = false

    init(fake: FakeCloudDatabase) {
        database = fake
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
        try await database.Save(records, savePolicy: savePolicy)
        if didFailSeatSave == false, records.contains(where: { $0.recordID == SeatPhones.seatRecordID }) {
            didFailSeatSave = true
            throw CKError(.networkUnavailable)
        }
    }

    func Delete(_ recordIDs: [CKRecord.ID]) async throws { try await database.Delete(recordIDs) }
}

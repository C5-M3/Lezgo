//
//  TripServiceRoadTests.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 26/10/26.
//

import CloudKit
import Foundation
import Testing
@testable import Lezgo

/// How location, alerts, checkpoints, routes and profiles behave, for both implementations (ADR 0017).
struct TripServiceRoadTests {
    private func Update(at coordinate: Coordinate, speedKmh: Double, secondsLater: TimeInterval) -> LocationUpdate {
        LocationUpdate(
            coordinate: coordinate,
            speedKmh: speedKmh,
            motionState: speedKmh > 0 ? .driving : .stopped,
            recordedAt: TripFixtures.now.addingTimeInterval(secondsLater)
        )
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func LocationUpdateSavesTheHeading(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroupOnTheRoad()
        var update = Update(at: TripFixtures.ciputraWorld, speedKmh: 52, secondsLater: 5)
        update.course = 270

        try await phones.budi.UpdateLocation(update, participantID: group.budiID, tripID: group.tripID)

        #expect(try await phones.Budi(in: group)?.course == 270)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func LocationUpdateMovesMyCar(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroupOnTheRoad()
        let update = Update(at: TripFixtures.ciputraWorld, speedKmh: 52, secondsLater: 5)

        try await phones.budi.UpdateLocation(update, participantID: group.budiID, tripID: group.tripID)

        let budi = try #require(try await phones.Budi(in: group))
        #expect(budi.coordinate == TripFixtures.ciputraWorld)
        #expect(budi.speedKmh == 52)
        #expect(budi.motionState == .driving)
        #expect(budi.lastSeenAt == update.recordedAt)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func LocationOfAMemberWhoLeftDoesNotBringThemBack(kind: TripPhones.Kind) async throws {
        // Saving a position takes one request, so a removed member's phone may send one more before it notices.
        // That last position must not add the member back to the trip.
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroupOnTheRoad()
        try await phones.budi.ExitTrip(tripID: group.tripID, participantID: group.budiID)
        let update = Update(at: TripFixtures.ciputraWorld, speedKmh: 0, secondsLater: 1)

        try await phones.budi.UpdateLocation(update, participantID: group.budiID, tripID: group.tripID)

        #expect(try await phones.Budi(in: group) == nil)
        #expect(try await phones.agus.FetchTrip(tripID: group.tripID).participants.count == 2)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func MemberAlertIsSaved(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroupOnTheRoad()

        try await phones.budi.SetAlert(.offRoute, participantID: group.budiID, tripID: group.tripID)

        #expect(try await phones.Budi(in: group)?.alert == .offRoute)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func NewLeaderLosesTheirAlert(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroupOnTheRoad()
        try await phones.budi.SetAlert(.aheadOfLeader, participantID: group.budiID, tripID: group.tripID)

        try await phones.agus.SetLeader(group.budiID, tripID: group.tripID, replacing: group.agusID)

        #expect(try await phones.Budi(in: group)?.alert == FormationAlert.none)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func LeaderNeverHasAnAlert(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroupOnTheRoad()

        await #expect(throws: TripServiceError.notAllowed) {
            try await phones.agus.SetAlert(.offRoute, participantID: group.agusID, tripID: group.tripID)
        }
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func CheckpointsOnlyMoveForward(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroupOnTheRoad()

        try await phones.agus.AdvanceCheckpoint(to: 2, tripID: group.tripID, by: group.agusID)
        try await phones.agus.AdvanceCheckpoint(to: 1, tripID: group.tripID, by: group.agusID)

        #expect(try await phones.budi.FetchTrip(tripID: group.tripID).trip.currentWaypointIndex == 2)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func MemberCannotAdvanceACheckpoint(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroupOnTheRoad()

        await #expect(throws: TripServiceError.notAllowed) {
            try await phones.budi.AdvanceCheckpoint(to: 2, tripID: group.tripID, by: group.budiID)
        }
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func NewRouteOnTheRoadIsTheNextVersion(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroupOnTheRoad()
        try await phones.agus.AdvanceCheckpoint(to: 2, tripID: group.tripID, by: group.agusID)

        try await phones.agus.SaveRoute(TripPlanFixtures.ciputraToPakuwonCity, tripID: group.tripID, by: group.agusID)

        let state = try await phones.budi.FetchTrip(tripID: group.tripID)
        #expect(state.trip.routeVersion == 2)
        #expect(state.route?.version == 2)
        #expect(state.trip.currentWaypointIndex == 1)
        #expect(state.trip.status == .inTrip)
        #expect(state.destination?.name == "Pakuwon city mall")
    }

    /// Edit in the Trip Room (US-04): the route changes while the trip stays in the lobby, so nobody has "passed" a
    /// checkpoint and the first stop to reach stays the start.
    @Test(arguments: TripPhones.Kind.allCases)
    func NewRouteInTheTripRoomIsTheNextVersionAndTheTripStaysInTheLobby(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        try await phones.agus.SaveRoute(TripPlanFixtures.ciputraToPakuwonCity, tripID: group.tripID, by: group.agusID)

        let state = try await phones.budi.FetchTrip(tripID: group.tripID)
        #expect(state.trip.status == .lobby)
        #expect(state.trip.routeVersion == 2)
        #expect(state.route?.version == 2)
        #expect(state.trip.currentWaypointIndex == 0)
        #expect(state.destination?.name == "Pakuwon city mall")
        #expect(state.participants.count == 3)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func MemberCannotChangeTheRouteInTheTripRoom(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()

        await #expect(throws: TripServiceError.notAllowed) {
            try await phones.budi.SaveRoute(
                TripPlanFixtures.ciputraToPakuwonCity,
                tripID: group.tripID,
                by: group.budiID
            )
        }
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func RouteCannotChangeOnceTheTripHasEnded(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()
        try await phones.agus.EndTrip(tripID: group.tripID, by: group.agusID)

        await #expect(throws: TripServiceError.self) {
            try await phones.agus.SaveRoute(
                TripPlanFixtures.ciputraToPakuwonCity,
                tripID: group.tripID,
                by: group.agusID
            )
        }
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func NewDestinationGoesBackToTheTripRoom(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroupOnTheRoad()

        try await phones.agus.StartNewDestination(
            TripPlanFixtures.ciputraToPakuwonCity,
            tripID: group.tripID,
            by: group.agusID
        )

        let state = try await phones.budi.FetchTrip(tripID: group.tripID)
        #expect(state.trip.status == .lobby)
        #expect(state.trip.currentWaypointIndex == 0)
        #expect(state.trip.routeVersion == 2)
        #expect(state.trip.roomCode == group.roomCode)
        #expect(state.participants.count == 3)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func ProfileChangeShowsToEveryone(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()
        let profile = ParticipantProfile(displayName: "Budi Santoso", carDescription: "Silver Brio")

        try await phones.budi.UpdateProfile(profile, participantID: group.budiID, tripID: group.tripID)

        let budi = try #require(try await phones.Budi(in: group))
        #expect(budi.displayName == "Budi Santoso")
        #expect(budi.carDescription == "Silver Brio")
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func AvatarChangeShowsToEveryone(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()
        let profile = ParticipantProfile(displayName: "Budi", carDescription: "White Brio", avatar: .purple)

        try await phones.budi.UpdateProfile(profile, participantID: group.budiID, tripID: group.tripID)

        let budi = try #require(try await phones.Budi(in: group))
        #expect(budi.avatar == .purple)
    }

    @Test(arguments: TripPhones.Kind.allCases)
    func ProfileWithoutAnAvatarKeepsTheCurrentAvatar(kind: TripPhones.Kind) async throws {
        let phones = TripPhones(kind)
        let group = try await phones.MakeGroup()
        let before = try #require(try await phones.Budi(in: group)).avatar
        let profile = ParticipantProfile(displayName: "Budi Santoso", carDescription: "Silver Brio")

        try await phones.budi.UpdateProfile(profile, participantID: group.budiID, tripID: group.tripID)

        #expect(try #require(try await phones.Budi(in: group)).avatar == before)
    }

    /// Saves a fresh location for one participant during the fetch a field save makes, reproducing a GPS update
    /// landing between that fetch and the save (SYNC-06, #387).
    private final class LocationBetweenFetchAndSaveDatabase: CloudDatabase {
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

    private struct LiveGroup {
        let server: FakeCloudServer
        let agus: LiveTripService
        let tripID: UUID
        let budiID: UUID
    }

    /// A live group on the road with its server exposed, so a test can hook into the fetch/save gap.
    private func MakeLiveGroup() async throws -> LiveGroup {
        let server = FakeCloudServer()
        func Phone(_ name: String) -> LiveTripService {
            LiveTripService(
                database: FakeCloudDatabase(server: server, userRecordName: name),
                clock: { TripFixtures.now },
                pollInterval: .milliseconds(5)
            )
        }
        let agus = Phone("_agus0001")
        let budi = Phone("_budi7F3A")
        let created = try await agus.CreateTrip(
            plan: TripPlanFixtures.tunjunganToPakuwon, profile: TripPlanFixtures.agusProfile
        )
        let joined = try await budi.JoinTrip(
            roomCode: created.state.trip.roomCode, profile: TripPlanFixtures.budiProfile
        )
        try await agus.StartTrip(tripID: created.state.trip.id, by: created.myParticipantID)
        return LiveGroup(server: server, agus: agus, tripID: created.state.trip.id, budiID: joined.myParticipantID)
    }

    private func SavedBudi(in group: LiveGroup) async throws -> Participant {
        try #require(try await group.agus.FetchTrip(tripID: group.tripID).participants.first {
            $0.id == group.budiID
        })
    }

    private func SavingBudi(in group: LiveGroup, update: LocationUpdate) -> LiveTripService {
        LiveTripService(
            database: LocationBetweenFetchAndSaveDatabase(
                fake: FakeCloudDatabase(server: group.server, userRecordName: "_budi7F3A"),
                participantID: group.budiID,
                update: update
            ),
            clock: { TripFixtures.now }
        )
    }

    @Test func ProfileSaveKeepsALocationThatArrivedDuringItsFetch() async throws {
        let group = try await MakeLiveGroup()
        let update = Update(at: TripFixtures.ciputraWorld, speedKmh: 62, secondsLater: 7)

        try await SavingBudi(in: group, update: update).UpdateProfile(
            ParticipantProfile(displayName: "Budi Baru", carDescription: "Silver Brio"),
            participantID: group.budiID,
            tripID: group.tripID
        )

        let saved = try await SavedBudi(in: group)
        #expect(saved.displayName == "Budi Baru")
        #expect(saved.coordinate == update.coordinate)
        #expect(saved.speedKmh == update.speedKmh)
    }

    @Test func AlertSaveKeepsALocationThatArrivedDuringItsFetch() async throws {
        let group = try await MakeLiveGroup()
        let update = Update(at: TripFixtures.ciputraWorld, speedKmh: 62, secondsLater: 7)

        try await SavingBudi(in: group, update: update).SetAlert(
            .offRoute, participantID: group.budiID, tripID: group.tripID
        )

        let saved = try await SavedBudi(in: group)
        #expect(saved.alert == .offRoute)
        #expect(saved.coordinate == update.coordinate)
        #expect(saved.speedKmh == update.speedKmh)
    }

    @Test func WayBackSaveKeepsALocationThatArrivedDuringItsFetch() async throws {
        let group = try await MakeLiveGroup()
        let update = Update(at: TripFixtures.ciputraWorld, speedKmh: 62, secondsLater: 7)
        let wayBack = [
            Coordinate(latitude: -7.2620, longitude: 112.7380),
            Coordinate(latitude: -7.2640, longitude: 112.7370)
        ]

        try await SavingBudi(in: group, update: update).SetWayBack(
            wayBack, participantID: group.budiID, tripID: group.tripID
        )

        let saved = try await SavedBudi(in: group)
        #expect(saved.wayBack == wayBack)
        #expect(saved.coordinate == update.coordinate)
        #expect(saved.speedKmh == update.speedKmh)
    }

    @Test func ArrivedSaveKeepsALocationThatArrivedDuringItsFetch() async throws {
        let group = try await MakeLiveGroup()
        let update = Update(at: TripFixtures.ciputraWorld, speedKmh: 62, secondsLater: 7)
        let destinationID = try #require(try await group.agus.FetchTrip(tripID: group.tripID).destination?.id)

        try await SavingBudi(in: group, update: update).MarkArrived(
            at: destinationID, participantID: group.budiID, tripID: group.tripID
        )

        let saved = try await SavedBudi(in: group)
        #expect(saved.arrivedAtWaypointID == destinationID)
        #expect(saved.coordinate == update.coordinate)
        #expect(saved.speedKmh == update.speedKmh)
    }
}

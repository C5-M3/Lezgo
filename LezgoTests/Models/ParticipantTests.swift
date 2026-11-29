//
//  ParticipantTests.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 26/10/26.
//

import Foundation
import Testing
@testable import Lezgo

struct ParticipantTests {
    @Test func LeaderIsTheParticipantNamedOnTheTrip() {
        let agus = TripFixtures.Participant(id: TripFixtures.agusID)
        let budi = TripFixtures.Participant(id: TripFixtures.budiID)
        let trip = TripFixtures.Trip()

        #expect(agus.IsLeader(in: trip))
        #expect(budi.IsLeader(in: trip) == false)
    }

    @Test func LeaderChangesWithTheTrip() {
        let budi = TripFixtures.Participant(id: TripFixtures.budiID)
        var trip = TripFixtures.Trip()

        trip.leaderParticipantID = TripFixtures.budiID

        #expect(budi.IsLeader(in: trip))
    }

    @Test(arguments: [
        (secondsAgo: 0.0, isOnline: true),
        (secondsAgo: 119.0, isOnline: true),
        (secondsAgo: 120.0, isOnline: true),
        (secondsAgo: 121.0, isOnline: false),
        (secondsAgo: 300.0, isOnline: false)
    ])
    func ParticipantIsOfflineOnlyAfterTwoMinutes(secondsAgo: TimeInterval, isOnline: Bool) {
        let budi = TripFixtures.Participant(lastSeenSecondsAgo: secondsAgo)

        #expect(budi.IsOnline(at: TripFixtures.now) == isOnline)
    }

    @Test func LastSeenSlightlyInTheFutureIsOnline() {
        // Phone clocks drift, so another phone's timestamp can be ahead of ours.
        let budi = TripFixtures.Participant(lastSeenSecondsAgo: -5)

        #expect(budi.IsOnline(at: TripFixtures.now))
    }

    @Test func MemberIDIsStablePerAccountAndTrip() {
        let tripID = UUID()
        let id = Participant.MemberID(forAccount: "_agus0001", in: tripID)

        #expect(id == Participant.MemberID(forAccount: "_agus0001", in: tripID))
        #expect(id != Participant.MemberID(forAccount: "_budi7F3A", in: tripID))
        #expect(id != Participant.MemberID(forAccount: "_agus0001", in: UUID()))
    }

    /// A golden value for the CloudKit record name of this account's member in this trip (ADR 0031).
    @Test func MemberIDIsTheCloudKitRecordName() throws {
        let tripID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))

        #expect(
            Participant.MemberID(forAccount: "_agus0001", in: tripID).uuidString
                == "F47BEDF9-8B82-13AA-E627-A9F72995FD2D"
        )
    }

    @Test func JoiningDerivesTheMemberIDWhenNoneIsGiven() {
        let tripID = UUID()
        let member = Participant.Joining(
            tripID: tripID, userRecordID: "_agus0001", profile: nil, isLeader: false, at: TripFixtures.now
        )
        let leader = Participant.Joining(
            tripID: tripID, userRecordID: "_agus0001", profile: nil, isLeader: true, at: TripFixtures.now
        )
        let explicitID = UUID()
        let explicit = Participant.Joining(
            id: explicitID, tripID: tripID, userRecordID: "_agus0001", profile: nil,
            isLeader: false, at: TripFixtures.now
        )

        #expect(member.id == Participant.MemberID(forAccount: "_agus0001", in: tripID))
        #expect(leader.id != member.id)
        #expect(explicit.id == explicitID)
    }
}

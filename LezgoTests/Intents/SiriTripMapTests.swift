//
//  SiriTripMapTests.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 12/11/26.
//

import Testing
@testable import Lezgo

/// "Join a trip" and "Create a trip" from Siri change nothing while this phone already has a trip
/// (`specs/UserStories.md` → US-08).
@MainActor
struct SiriTripMapTests {
    @Test func NoTripOnThePhoneLetsSiriPlanOne() {
        #expect(SiriTripMap.HasTripOnThisPhone(
            activeTripMap: ActiveTripMap(),
            storage: FakeActiveTripStorage()
        ) == false)
    }

    @Test func SavedTripOrDraftCounts() {
        let session = TripSession(myParticipantID: TripFixtures.budiID, state: TripMapFixtures.State())
        let storage = FakeActiveTripStorage(initial: .From(session: session))

        #expect(SiriTripMap.HasTripOnThisPhone(activeTripMap: ActiveTripMap(), storage: storage))
    }

    @Test func OpenTripMapCounts() {
        let activeTripMap = ActiveTripMap()
        activeTripMap.Show(TripMapViewModel(
            tripID: TripMapFixtures.tripID,
            myParticipantID: TripMapFixtures.budiID,
            tripService: MockTripService(states: []),
            navigator: MockTripMapNavigator(results: []),
            streetNameService: MockStreetNameService()
        ))

        #expect(SiriTripMap.HasTripOnThisPhone(activeTripMap: activeTripMap, storage: FakeActiveTripStorage()))
    }

    /// A closed map still on screen must not make Siri answer "You're already in a trip" (CAR-08, #410): a removed
    /// member keeps the map open although storage has been cleared, and `.exited`/`.ended` only auto-close the view.
    @Test func ClosedTripMapDoesNotBlockSiri() {
        for closeReason in [TripMapViewModel.CloseReason.exited, .ended, .removed] {
            let activeTripMap = ActiveTripMap()
            let tripMap = TripMapViewModel(
                tripID: TripMapFixtures.tripID,
                myParticipantID: TripMapFixtures.budiID,
                tripService: MockTripService(states: []),
                navigator: MockTripMapNavigator(results: []),
                streetNameService: MockStreetNameService()
            )
            tripMap.closeReason = closeReason
            activeTripMap.Show(tripMap)

            #expect(SiriTripMap.HasTripOnThisPhone(
                activeTripMap: activeTripMap,
                storage: FakeActiveTripStorage()
            ) == false)
        }
    }
}

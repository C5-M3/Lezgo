//
//  HomeViewModelInviteLinkTests.swift
//  LezgoTests
//
//  Created by Oky Faishal on 19/11/26.
//

import Foundation
import Testing
@testable import Lezgo

/// An invite link tapped while a trip is open on screen must not open Join Trip behind the trip
/// (`specs/UserStories.md` → US-02, US-03).
@MainActor
struct HomeViewModelInviteLinkTests {
    private func MakeViewModel() -> HomeViewModel {
        HomeViewModel(
            mapService: MockMapService(),
            searchService: MockLocationSearchService(),
            activeTripStorage: FakeActiveTripStorage()
        )
    }

    private func MakeSession() -> TripSession {
        TripSession(myParticipantID: TripFixtures.budiID, state: TripMapFixtures.State())
    }

    @Test func InviteLinkIsIgnoredWhileTheTripRoomIsOpen() throws {
        let viewModel = MakeViewModel()
        viewModel.activeTripSession = MakeSession()
        let url = try #require(URL(string: "lezgo://join?code=897654"))

        viewModel.OpenInviteLink(url)

        #expect(viewModel.inviteRoomCode == nil)
    }

    @Test func InviteLinkIsIgnoredWhileTheTripMapIsOpen() throws {
        let viewModel = MakeViewModel()
        viewModel.activeMapSession = MakeSession()
        let url = try #require(URL(string: "lezgo://join?code=897654"))

        viewModel.OpenInviteLink(url)

        #expect(viewModel.inviteRoomCode == nil)
    }

    @Test func InviteLinkStillOpensJoinTripWithNoTripOpen() throws {
        let viewModel = MakeViewModel()
        let url = try #require(URL(string: "lezgo://join?code=897654"))

        viewModel.OpenInviteLink(url)

        #expect(viewModel.inviteRoomCode == "897654")
    }

    @Test func InviteLinkIsIgnoredWhileADraftTripCoversHome() throws {
        let session = TripSession(myParticipantID: TripFixtures.budiID, state: TripMapFixtures.State())
        let viewModel = HomeViewModel(
            mapService: MockMapService(),
            searchService: MockLocationSearchService(),
            activeTripStorage: FakeActiveTripStorage(initial: .From(session: session))
        )
        let url = try #require(URL(string: "lezgo://join?code=897654"))

        viewModel.OpenInviteLink(url)

        #expect(viewModel.activeDraftTrip != nil)
        #expect(viewModel.inviteRoomCode == nil)
    }

    /// On a cold start the URL can be handled before iCloud answers with the account's draft trip. The draft then
    /// covers Home, so the join opened by the link must be dropped instead of waiting behind it (review r1-1).
    @Test func DraftTripFoundAfterAnInviteLinkCancelsTheJoin() async throws {
        let service = MockTripService(states: [])
        service.myTrip = TripSession(
            myParticipantID: TripFixtures.budiID,
            state: TripMapFixtures.State(status: .lobby)
        )
        let viewModel = MakeViewModel()
        let url = try #require(URL(string: "lezgo://join?code=897654"))

        viewModel.OpenInviteLink(url)
        viewModel.ShowSplitDestination(.join)
        await viewModel.RefreshActiveTrip(tripService: service)

        #expect(viewModel.activeDraftTrip != nil)
        #expect(viewModel.inviteRoomCode == nil)
        #expect(viewModel.splitDestination == nil)
    }

    /// The same races the other way: the URL arrives while `MyTrip` is still on its way.
    @Test func InviteLinkArrivingWhileTheDraftIsFoundIsCancelled() async throws {
        let service = MockTripService(states: [])
        service.myTrip = TripSession(
            myParticipantID: TripFixtures.budiID,
            state: TripMapFixtures.State(status: .lobby)
        )
        let viewModel = MakeViewModel()
        let url = try #require(URL(string: "lezgo://join?code=897654"))
        service.whileFindingMyTrip = {
            viewModel.OpenInviteLink(url)
            viewModel.ShowSplitDestination(.join)
        }

        await viewModel.RefreshActiveTrip(tripService: service)

        #expect(viewModel.activeDraftTrip != nil)
        #expect(viewModel.inviteRoomCode == nil)
        #expect(viewModel.splitDestination == nil)
    }

    /// For 300 ms while a cover moves both sessions are nil, so the old checks let a link in; it then opens behind
    /// the new cover and reappears after the map closes (review r3-1).
    @Test func InviteLinkIsIgnoredWhileMovingToTheMap() throws {
        let viewModel = MakeViewModel()
        viewModel.onTripStartedFromRoom(session: MakeSession())
        let url = try #require(URL(string: "lezgo://join?code=897654"))

        viewModel.OpenInviteLink(url)

        #expect(viewModel.inviteRoomCode == nil)
    }

    @Test func InviteLinkIsIgnoredWhileReturningToTheTripRoom() throws {
        let viewModel = MakeViewModel()
        viewModel.onReturnedToTripRoom(MakeSession())
        let url = try #require(URL(string: "lezgo://join?code=897654"))

        viewModel.OpenInviteLink(url)

        #expect(viewModel.inviteRoomCode == nil)
    }
}

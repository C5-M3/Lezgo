//
//  HomeViewModelPlanLinkTests.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 12/11/26.
//

import Foundation
import Testing
@testable import Lezgo

/// "Create a trip" from Siri opens Home with `lezgo://plan?to=Malang` (`specs/UserStories.md` → US-08).
@MainActor
struct HomeViewModelPlanLinkTests {
    private func MakeViewModel() -> HomeViewModel {
        // An empty storage: the simulator's saved draft from another test must not count as a trip here.
        HomeViewModel(
            mapService: MockMapService(),
            searchService: MockLocationSearchService(),
            activeTripStorage: FakeActiveTripStorage()
        )
    }

    /// Wires Home to Set Route the same way `HomeView` does, so a test can see what the planner holds (review r2-1).
    private func MakeViewModel(wiredTo planner: MapViewModel) -> HomeViewModel {
        var viewModel = MakeViewModel()
        viewModel.planLinkSearch = { destination in
            if let destination {
                planner.onAppear(searchingFor: destination)
            } else {
                planner.closeSearch()
            }
        }
        return viewModel
    }

    @Test func PlanLinkAsksToPlanATripToThePlace() throws {
        let viewModel = MakeViewModel()
        let url = try #require(URL(string: "lezgo://plan?to=Malang"))

        viewModel.OpenPlanLink(url)

        #expect(viewModel.plannedDestination == "Malang")
    }

    @Test func PlanLinkIsIgnoredWhileATripIsOpen() throws {
        let viewModel = MakeViewModel()
        viewModel.activeTripSession = TripSession(myParticipantID: TripFixtures.budiID, state: TripMapFixtures.State())
        let url = try #require(URL(string: "lezgo://plan?to=Malang"))

        viewModel.OpenPlanLink(url)

        #expect(viewModel.plannedDestination == nil)
    }

    @Test func PlanLinkIsIgnoredWithADraftTrip() throws {
        let session = TripSession(myParticipantID: TripFixtures.budiID, state: TripMapFixtures.State())
        let viewModel = HomeViewModel(
            mapService: MockMapService(),
            searchService: MockLocationSearchService(),
            activeTripStorage: FakeActiveTripStorage(initial: .From(session: session))
        )
        let url = try #require(URL(string: "lezgo://plan?to=Malang"))

        viewModel.OpenPlanLink(url)

        #expect(viewModel.plannedDestination == nil)
    }

    @Test func InviteLinkPlansNothing() throws {
        let viewModel = MakeViewModel()
        let url = try #require(URL(string: "lezgo://join?code=897654"))

        viewModel.OpenPlanLink(url)

        #expect(viewModel.plannedDestination == nil)
    }

    /// A plan link can also arrive before iCloud answers with the draft trip: Set Route from the link must not stay
    /// open behind the draft card or come back when the draft is cleared (review r1-1).
    @Test func DraftTripFoundAfterAPlanLinkCancelsTheDestination() async throws {
        let service = MockTripService(states: [])
        service.myTrip = TripSession(
            myParticipantID: TripFixtures.budiID,
            state: TripMapFixtures.State(status: .lobby)
        )
        let viewModel = MakeViewModel()
        let url = try #require(URL(string: "lezgo://plan?to=Malang"))

        viewModel.OpenPlanLink(url)
        viewModel.ShowSplitDestination(.lead)
        await viewModel.RefreshActiveTrip(tripService: service)

        #expect(viewModel.activeDraftTrip != nil)
        #expect(viewModel.plannedDestination == nil)
        #expect(viewModel.splitDestination == nil)
    }

    /// A link consumed before iCloud answers can already have put its place in Set Route's search. When the draft
    /// then covers Home that search must go, or the planner reopens showing the destination the draft replaced
    /// (review r2-1). A running trip (`MyTrip` answered in trip) takes Home over the same way.
    @Test(arguments: [TripStatus.lobby, .inTrip])
    func PlanLinkConsumedBeforeMyTripAnswersLeavesNoPlannerSearch(status: TripStatus) async throws {
        let service = MockTripService(states: [])
        service.myTrip = TripSession(
            myParticipantID: TripFixtures.budiID,
            state: TripMapFixtures.State(status: status)
        )
        let planner = MapViewModel()
        let viewModel = MakeViewModel(wiredTo: planner)
        let url = try #require(URL(string: "lezgo://plan?to=Malang"))

        viewModel.OpenPlanLink(url)
        viewModel.ConsumePlanLink()
        #expect(planner.searchQuery == "Malang")
        #expect(planner.activeSelectionSheet == .destination(index: 0))

        await viewModel.RefreshActiveTrip(tripService: service)

        #expect(viewModel.activeDraftTrip != nil)
        #expect(planner.searchQuery.isEmpty)
        #expect(planner.activeSelectionSheet == nil)

        planner.onAppear()
        #expect(planner.searchQuery.isEmpty)
        // The sheet is now only the plain "pick a destination" prompt, not a search filled with "Malang".
        #expect(planner.activeSelectionSheet == .destination(index: 0))
    }

    /// The other order: the link is consumed while `MyTrip` is still on its way, so the answer finds a planner that
    /// already holds the link's place and must cancel it (review r2-1).
    @Test func PlanLinkConsumedWhileMyTripIsFetchedIsCancelled() async throws {
        let service = MockTripService(states: [])
        service.myTrip = TripSession(
            myParticipantID: TripFixtures.budiID,
            state: TripMapFixtures.State(status: .lobby)
        )
        let planner = MapViewModel()
        let viewModel = MakeViewModel(wiredTo: planner)
        let url = try #require(URL(string: "lezgo://plan?to=Malang"))
        service.whileFindingMyTrip = {
            viewModel.OpenPlanLink(url)
            viewModel.ConsumePlanLink()
        }

        await viewModel.RefreshActiveTrip(tripService: service)

        #expect(viewModel.activeDraftTrip != nil)
        #expect(planner.searchQuery.isEmpty)
        #expect(planner.activeSelectionSheet == nil)
    }

    /// A link that arrives while a trip is actually running is dropped before it can reach the planner at all.
    @Test func PlanLinkWhileATripIsRunningLeavesThePlannerEmpty() throws {
        let planner = MapViewModel()
        let viewModel = MakeViewModel(wiredTo: planner)
        viewModel.activeMapSession = TripSession(
            myParticipantID: TripFixtures.budiID,
            state: TripMapFixtures.State(status: .inTrip)
        )
        let url = try #require(URL(string: "lezgo://plan?to=Malang"))

        viewModel.OpenPlanLink(url)
        viewModel.ConsumePlanLink()

        #expect(viewModel.plannedDestination == nil)
        #expect(planner.searchQuery.isEmpty)
        #expect(planner.activeSelectionSheet == nil)
    }

    /// Both sessions are nil for 300 ms while a cover changes, but the trip still owns Home: a link accepted then
    /// reappears after the map closes (review r3-1).
    @Test func PlanLinkIsIgnoredWhileMovingToTheMap() throws {
        let viewModel = MakeViewModel()
        let session = TripSession(myParticipantID: TripFixtures.budiID, state: TripMapFixtures.State())
        viewModel.onTripStartedFromRoom(session: session)
        let url = try #require(URL(string: "lezgo://plan?to=Malang"))

        viewModel.OpenPlanLink(url)

        #expect(viewModel.plannedDestination == nil)
    }

    @Test func PlanLinkIsIgnoredWhileReturningToTheTripRoom() throws {
        let viewModel = MakeViewModel()
        let session = TripSession(myParticipantID: TripFixtures.budiID, state: TripMapFixtures.State())
        viewModel.onReturnedToTripRoom(session)
        let url = try #require(URL(string: "lezgo://plan?to=Malang"))

        viewModel.OpenPlanLink(url)

        #expect(viewModel.plannedDestination == nil)
    }

    /// The re-check also drops a link that was accepted before the cover started moving.
    @Test func PendingPlanLinkIsDroppedWhenTheMapCoverStartsMoving() throws {
        let planner = MapViewModel()
        let viewModel = MakeViewModel(wiredTo: planner)
        let url = try #require(URL(string: "lezgo://plan?to=Malang"))
        viewModel.OpenPlanLink(url)
        let session = TripSession(myParticipantID: TripFixtures.budiID, state: TripMapFixtures.State())
        viewModel.onTripStartedFromRoom(session: session)

        viewModel.ConsumePlanLink()

        #expect(viewModel.plannedDestination == nil)
        #expect(planner.searchQuery.isEmpty)
        #expect(planner.activeSelectionSheet == nil)
    }
}

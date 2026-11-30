//
//  ArrivedIntentTests.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 30/11/26.
//

import Foundation
import Testing
@testable import Lezgo

/// "I've Arrived" by voice (`specs/UserStories.md` → US-08): the arrival card must not say this car arrived when the
/// save failed or another save was still on its way.
@MainActor
struct ArrivedIntentTests {
    private typealias Fixtures = TripMapFixtures

    private func MakeViewModel(
        service: MockTripService? = nil
    ) -> (TripMapViewModel, MockTripService) {
        let service = service ?? MockTripService(states: [Fixtures.State()])
        let viewModel = TripMapViewModel(
            tripID: Fixtures.tripID,
            myParticipantID: Fixtures.budiID,
            tripService: service,
            navigator: MockTripMapNavigator(results: [.success(Fixtures.Guidance())]),
            streetNameService: MockStreetNameService(),
            clock: { Fixtures.now }
        )
        return (viewModel, service)
    }

    private func Confirmation() -> TripMapManualArrival.Confirmation {
        TripMapManualArrival.Confirmation(
            destinationID: Fixtures.destination.id,
            destinationName: "Pakuwon mall",
            distance: Measurement(value: 200, unit: .meters)
        )
    }

    @Test func ASavedArrivalShowsTheCardWithThisCarArrived() async throws {
        let (viewModel, _) = MakeViewModel()
        await viewModel.Start()

        let result = await viewModel.ArriveFromSiri(Confirmation())
        let card = try #require(SiriSnippets.ArrivedCard(for: result, on: viewModel))

        #expect(card.cars.first(where: { $0.id == Fixtures.budiID })?.hasArrived == true)
    }

    @Test func AFailedSaveShowsNoArrivalCard() async {
        let (viewModel, service) = MakeViewModel()
        service.nextMarkArrivedFailure = .noNetwork
        await viewModel.Start()

        let result = await viewModel.ArriveFromSiri(Confirmation())

        #expect(result.sentence == TripAnswers.arrivalFailed)
        #expect(SiriSnippets.ArrivedCard(for: result, on: viewModel) == nil)
    }

    /// A second command while the first save is on its way is spoken as a failure, so no card may claim success.
    @Test func ABusySaveShowsNoArrivalCard() async throws {
        let (viewModel, service) = MakeViewModel()
        await viewModel.Start()
        let confirmation = Confirmation()
        let gate = AlertSaveGate()
        service.onMarkArrivedStarted = {}
        service.whileMarkingArrival = { await gate.Hold() }

        let first = Task { await viewModel.ArriveFromSiri(confirmation) }
        await gate.WaitForSave()
        let second = await viewModel.ArriveFromSiri(confirmation)
        gate.Release()
        _ = await first.value

        #expect(second.sentence == TripAnswers.arrivalFailed)
        #expect(SiriSnippets.ArrivedCard(for: second, on: viewModel) == nil)
    }
}

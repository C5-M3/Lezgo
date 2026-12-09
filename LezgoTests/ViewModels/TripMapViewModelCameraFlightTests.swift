//
//  TripMapViewModelCameraFlightTests.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 09/12/26.
//

import Foundation
import Testing
@testable import Lezgo

/// While the camera flies to what the camera button or a tapped car chose, GPS readings must not send it after the
/// car again: each new target restarts the flight from where it is, and the camera only crept to the car.
struct TripMapViewModelCameraFlightTests {
    private typealias Fixtures = TripMapFixtures

    private func MakeViewModel(clock: @escaping () -> Date = { Fixtures.now }) -> TripMapViewModel {
        TripMapViewModel(
            tripID: Fixtures.tripID,
            myParticipantID: Fixtures.budiID,
            tripService: MockTripService(states: []),
            navigator: MockTripMapNavigator(results: [.success(Fixtures.Guidance())]),
            streetNameService: MockStreetNameService(),
            clock: clock
        )
    }

    @Test func CameraIsNotFlyingBeforeAnyButtonTap() {
        let viewModel = MakeViewModel()

        #expect(viewModel.IsCameraFlying() == false)
    }

    @Test func CameraButtonSendsTheCameraFlyingForAMoment() {
        var now = Fixtures.now
        let viewModel = MakeViewModel(clock: { now })

        viewModel.ToggleCamera()
        now += 1

        #expect(viewModel.IsCameraFlying())
    }

    @Test func CameraLandsOnceTheFlightHasHadTime() {
        var now = Fixtures.now
        let viewModel = MakeViewModel(clock: { now })

        viewModel.ToggleCamera()
        now += TripMapCamera.buttonMoveTime

        #expect(viewModel.IsCameraFlying() == false)
    }

    @Test func TappingACarSendsTheCameraFlying() {
        let viewModel = MakeViewModel()

        viewModel.SelectCar(Fixtures.agusID)

        #expect(viewModel.IsCameraFlying())
    }

    @Test func ClosingACarCardSendsTheCameraFlyingBack() {
        var now = Fixtures.now
        let viewModel = MakeViewModel(clock: { now })
        viewModel.SelectCar(Fixtures.agusID)
        now += TripMapCamera.buttonMoveTime

        viewModel.SelectCar(nil)

        #expect(viewModel.IsCameraFlying())
    }

    @Test func DraggingTheMapEndsTheFlight() {
        let viewModel = MakeViewModel()
        viewModel.ToggleCamera()

        viewModel.MovedMapByHand()

        #expect(viewModel.IsCameraFlying() == false)
    }

    @Test func ZoomingDoesNotStopTheCameraFollowingMyCar() {
        let viewModel = MakeViewModel()

        viewModel.ZoomIn()

        #expect(viewModel.IsCameraFlying() == false)
    }
}

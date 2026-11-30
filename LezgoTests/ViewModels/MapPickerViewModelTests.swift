//
//  MapPickerViewModelTests.swift
//  LezgoTests
//

import CoreLocation
import Foundation
import MapKit
import SwiftUI
import Testing
@testable import Lezgo

@MainActor
struct MapPickerViewModelTests {
    private let start = Coordinate(latitude: -7.2900, longitude: 112.7340)
    /// About 22 m north of `start`.
    private let nearStart = Coordinate(latitude: -7.2898, longitude: 112.7340)
    /// About 550 m north of `start`.
    private let farFromStart = Coordinate(latitude: -7.2850, longitude: 112.7340)
    private let darmo = PlaceAddress(street: "Jl. Raya Darmo", area: "Surabaya")
    private let tunjungan = NearbyPlace(
        name: "Tunjungan Plaza",
        subtitle: "Jl. Basuki Rahmat",
        coordinate: Coordinate(latitude: -7.2620, longitude: 112.7380)
    )

    private func MakeViewModel(
        selection: ActivePointSelection = .start,
        service: any PlaceLookupService = MockPlaceLookupService(),
        debounce: Duration = .zero
    ) -> MapPickerViewModel {
        MapPickerViewModel(selection: selection, startingAt: start, lookupService: service, debounce: debounce)
    }

    @Test func TheStartIsPickedUnderTheStartingPointTitleAndTheHouse() {
        let viewModel = MakeViewModel(selection: .start)

        #expect(String(localized: viewModel.title) == "Set Starting Point")
        #expect(viewModel.pointSymbol == "house.fill")
    }

    @Test(arguments: [0, 2])
    func ACheckpointOrTheDestinationIsPickedUnderTheDestinationTitleAndTheFlag(index: Int) {
        let viewModel = MakeViewModel(selection: .destination(index: index))

        #expect(String(localized: viewModel.title) == "Set Destination")
        #expect(viewModel.pointSymbol == "flag.checkered")
    }

    @Test func TheCardShowsThePlaceNameWhenThereIsOne() async {
        let royalPlaza = PlaceAddress(street: "Jl. Yos Sudarso No. 1", area: "Surabaya", placeName: "Royal Plaza")
        let viewModel = MakeViewModel(service: MockPlaceLookupService(addressResults: [.success(royalPlaza)]))

        viewModel.Start()
        await viewModel.lookupTask?.value

        #expect(viewModel.shownName == "Royal Plaza")
    }

    @Test func TheCardShowsTheStreetWithoutAPlaceName() async {
        let viewModel = MakeViewModel(service: MockPlaceLookupService(addressResults: [.success(darmo)]))

        viewModel.Start()
        await viewModel.lookupTask?.value

        #expect(viewModel.shownName == "Jl. Raya Darmo")
    }

    @Test func TheCardShowsNoNameWhenNoAddressIsFound() async {
        let viewModel = MakeViewModel(service: MockPlaceLookupService(addressResults: [.success(nil)]))

        viewModel.Start()
        await viewModel.lookupTask?.value

        #expect(viewModel.shownName == nil)
    }

    @Test func TheCardShowsTheNameOfASnappedPlace() {
        let viewModel = MakeViewModel()

        viewModel.Snap(to: tunjungan)

        #expect(viewModel.shownName == "Tunjungan Plaza")
    }

    /// The card shows the place name, but the route keeps the street and the area as before.
    @Test func ThePointForTheRouteKeepsTheStreetAndTheArea() async {
        let royalPlaza = PlaceAddress(street: "Jl. Yos Sudarso No. 1", area: "Surabaya", placeName: "Royal Plaza")
        let viewModel = MakeViewModel(service: MockPlaceLookupService(addressResults: [.success(royalPlaza)]))

        viewModel.Start()
        await viewModel.lookupTask?.value
        let point = viewModel.MakePoint()

        #expect(point.name == "Jl. Yos Sudarso No. 1")
        #expect(point.subtitle == "Surabaya")
    }

    @Test func NearbyPlacesAreLoadingUntilTheSearchEnds() async {
        let viewModel = MakeViewModel(service: MockPlaceLookupService(nearbyResult: .success([tunjungan])))

        viewModel.Start()
        #expect(viewModel.isLoadingNearby)

        await viewModel.lookupTask?.value
        #expect(viewModel.isLoadingNearby == false)
    }

    @Test func AFailedNearbySearchStopsLoading() async {
        let service = MockPlaceLookupService(nearbyResult: .failure(MockPlaceLookupService.LookupFailed()))
        let viewModel = MakeViewModel(service: service)

        viewModel.Start()
        await viewModel.lookupTask?.value

        #expect(viewModel.isLoadingNearby == false)
    }

    /// A short move keeps the nearby places, so nothing is loading.
    @Test func ASmallMoveDoesNotLoadNearbyPlaces() async {
        let viewModel = MakeViewModel()
        viewModel.Start()
        await viewModel.lookupTask?.value

        viewModel.CameraMoved(to: nearStart)

        #expect(viewModel.isLoadingNearby == false)
    }

    @Test func ChoosingANearbyPlaceStopsLoading() {
        let viewModel = MakeViewModel(debounce: .seconds(10))
        viewModel.CameraMoved(to: farFromStart)
        #expect(viewModel.isLoadingNearby)

        viewModel.Snap(to: tunjungan)

        #expect(viewModel.isLoadingNearby == false)
    }

    @Test func StartLooksUpTheAddressAndNearbyPlacesAtTheStartingPoint() async {
        let service = MockPlaceLookupService(nearbyResult: .success([tunjungan]))
        let viewModel = MakeViewModel(service: service)

        viewModel.Start()
        await viewModel.lookupTask?.value

        #expect(viewModel.address == darmo)
        #expect(viewModel.nearbyPlaces == [tunjungan])
        #expect(service.requestedAddresses == [start])
        #expect(!viewModel.isLoadingAddress)
    }

    @Test func TheAddressIsLoadingUntilTheLookupEnds() async {
        let viewModel = MakeViewModel()

        viewModel.CameraMoved(to: farFromStart)
        #expect(viewModel.isLoadingAddress)

        await viewModel.lookupTask?.value
        #expect(!viewModel.isLoadingAddress)
    }

    @Test func MovingTheMapUpdatesTheCenterAndTheAddress() async {
        let service = MockPlaceLookupService(addressResults: [.success(darmo)])
        let viewModel = MakeViewModel(service: service)

        viewModel.CameraMoved(to: farFromStart)
        await viewModel.lookupTask?.value

        #expect(viewModel.center == farFromStart)
        #expect(viewModel.address == darmo)
    }

    /// The card changes height while the address loads, which makes the map settle again on the same point and
    /// report the same center; looking up again would cancel the lookup before it ends, so the address never shows.
    @Test func TheSameCenterReportedAgainIsNotLookedUpAgain() async {
        let service = MockPlaceLookupService()
        let viewModel = MakeViewModel(service: service)
        viewModel.Start()
        await viewModel.lookupTask?.value

        viewModel.CameraMoved(to: start)
        await viewModel.lookupTask?.value

        #expect(service.requestedAddresses == [start])
        #expect(viewModel.address == darmo)
    }

    @Test func OnlyTheLastOfQuickMovesIsLookedUp() async {
        let service = MockPlaceLookupService()
        let viewModel = MakeViewModel(service: service, debounce: .milliseconds(50))

        viewModel.CameraMoved(to: nearStart)
        viewModel.CameraMoved(to: farFromStart)
        await viewModel.lookupTask?.value

        #expect(service.requestedAddresses == [farFromStart])
    }

    @Test func AFailedLookupLeavesNoOldAddress() async {
        let service = MockPlaceLookupService(addressResults: [.success(darmo), .failure(.init())])
        let viewModel = MakeViewModel(service: service)
        viewModel.Start()
        await viewModel.lookupTask?.value

        viewModel.CameraMoved(to: farFromStart)
        await viewModel.lookupTask?.value

        #expect(viewModel.address == nil)
        #expect(viewModel.addressNotFound)
        #expect(!viewModel.isLoadingAddress)
    }

    @Test func NearbyPlacesAreNotAskedAgainForASmallMove() async {
        let service = MockPlaceLookupService()
        let viewModel = MakeViewModel(service: service)
        viewModel.Start()
        await viewModel.lookupTask?.value

        viewModel.CameraMoved(to: nearStart)
        await viewModel.lookupTask?.value

        #expect(service.requestedAddresses.count == 2)
        #expect(service.requestedNearby.count == 1)
    }

    @Test func NearbyPlacesAreAskedAgainForABigMove() async {
        let service = MockPlaceLookupService()
        let viewModel = MakeViewModel(service: service)
        viewModel.Start()
        await viewModel.lookupTask?.value

        viewModel.CameraMoved(to: farFromStart)
        await viewModel.lookupTask?.value

        #expect(service.requestedNearby.count == 2)
    }

    /// MapKit reports "nothing found" as an error, so an empty place and a failed search look the same to the caller.
    @Test func AFailedNearbySearchAtANewPlaceClearsThePlacesOfThePreviousOne() async {
        let service = MockPlaceLookupService(nearbyResult: .success([tunjungan]))
        let viewModel = MakeViewModel(service: service)
        viewModel.Start()
        await viewModel.lookupTask?.value
        #expect(viewModel.nearbyPlaces == [tunjungan])

        service.nearbyResult = .failure(MockPlaceLookupService.LookupFailed())
        viewModel.CameraMoved(to: farFromStart)
        await viewModel.lookupTask?.value

        #expect(viewModel.nearbyPlaces.isEmpty)
        #expect(viewModel.isLoadingNearby == false)
    }

    @Test func ANewPlaceWithNothingAroundItClearsThePlacesOfThePreviousOne() async {
        let service = MockPlaceLookupService(nearbyResult: .success([tunjungan]))
        let viewModel = MakeViewModel(service: service)
        viewModel.Start()
        await viewModel.lookupTask?.value

        service.nearbyResult = .success([])
        viewModel.CameraMoved(to: farFromStart)
        await viewModel.lookupTask?.value

        #expect(viewModel.nearbyPlaces.isEmpty)
    }

    @Test func ChoosingANearbyPlaceMovesThePinToItAndKeepsItsName() {
        let viewModel = MakeViewModel()

        viewModel.Snap(to: tunjungan)

        #expect(viewModel.center == tunjungan.coordinate)
        #expect(viewModel.address == PlaceAddress(street: "Tunjungan Plaza", area: "Jl. Basuki Rahmat"))
    }

    /// The camera move that follows a snap ends a few metres from the place; it must not rename the place.
    @Test func TheMapSettlingOnASnappedPlaceDoesNotLookItUpAgain() async {
        let service = MockPlaceLookupService()
        let viewModel = MakeViewModel(service: service)
        viewModel.Snap(to: tunjungan)

        viewModel.CameraMoved(to: Coordinate(latitude: -7.26201, longitude: 112.73801))
        await viewModel.lookupTask?.value

        #expect(service.requestedAddresses.isEmpty)
        #expect(viewModel.address?.street == "Tunjungan Plaza")
    }

    @Test func MovingAwayFromASnappedPlaceLooksUpTheNewAddress() async {
        let service = MockPlaceLookupService()
        let viewModel = MakeViewModel(service: service)
        viewModel.Snap(to: tunjungan)

        viewModel.CameraMoved(to: farFromStart)
        await viewModel.lookupTask?.value

        #expect(service.requestedAddresses == [farFromStart])
        #expect(viewModel.address == darmo)
    }

    @Test func ThePinLiftsWhileTheMapMovesAndDropsWhenItStops() {
        let viewModel = MakeViewModel()

        viewModel.CameraIsMoving()
        #expect(viewModel.isMoving)

        viewModel.CameraMoved(to: farFromStart)
        #expect(!viewModel.isMoving)
    }

    @Test func TheConfirmedPointCarriesTheAddressAndTheCenter() async {
        let viewModel = MakeViewModel()
        viewModel.CameraMoved(to: farFromStart)
        await viewModel.lookupTask?.value

        let point = viewModel.MakePoint()

        #expect(point.name == "Jl. Raya Darmo")
        #expect(point.subtitle == "Surabaya")
        #expect(point.coordinate.latitude == farFromStart.latitude)
        #expect(point.coordinate.longitude == farFromStart.longitude)
    }

    @Test func TheConfirmedPointHasAFallbackNameWithoutAnAddress() {
        let viewModel = MakeViewModel()

        let point = viewModel.MakePoint()

        #expect(point.name == String(localized: "Pinned location"))
    }
}

/// Closing the picker must stop the in-flight lookup, whether the user confirms or cancels.
extension MapPickerViewModelTests {
    /// Gated requests let the test get past the debounce and close the picker while MapKit is actually answering.
    private func MakeInFlightPicker(
        address: GatedPlaceLookupRequest,
        nearby: GatedPlaceLookupRequest
    ) async -> MapPickerViewModel {
        let service = LivePlaceLookupService(
            makeAddressRequest: { _ in address },
            makeNearbyRequest: { _ in nearby }
        )
        let picker = MakeViewModel(service: service, debounce: .milliseconds(1))
        picker.CameraMoved(to: farFromStart)
        await address.WaitUntilStarted()
        return picker
    }

    @Test func ClosingThePickerCancelsTheInFlightLookup() async {
        let address = GatedPlaceLookupRequest()
        let nearby = GatedPlaceLookupRequest()
        let picker = await MakeInFlightPicker(address: address, nearby: nearby)
        let map = MapViewModel()
        map.mapPicker = picker
        let task = picker.lookupTask

        map.CancelMapPick()
        await task?.value

        #expect(map.mapPicker == nil)
        #expect(task?.isCancelled == true)
        #expect(address.isCancelled)
        #expect(nearby.started == false)
        #expect(picker.address == nil)
        #expect(picker.isLoadingAddress == false)
    }

    @Test func ConfirmingThePickerCancelsTheInFlightLookup() async {
        let address = GatedPlaceLookupRequest()
        let nearby = GatedPlaceLookupRequest()
        let picker = await MakeInFlightPicker(address: address, nearby: nearby)
        let map = MapViewModel()
        map.activeSelectionSheet = nil
        map.mapPicker = picker
        let task = picker.lookupTask

        map.ConfirmMapPick()
        await task?.value

        #expect(map.mapPicker == nil)
        #expect(task?.isCancelled == true)
        #expect(address.isCancelled)
        #expect(nearby.started == false)
        #expect(picker.address == nil)
        #expect(picker.isLoadingAddress == false)
    }
}

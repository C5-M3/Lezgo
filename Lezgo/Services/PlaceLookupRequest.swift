//
//  PlaceLookupRequest.swift
//  Lezgo
//

import MapKit

/// A MapKit lookup the live service awaits and can stop. The real requests conform here; tests supply a gated fake
/// so closing the picker can be checked without a network call.
protocol PlaceLookupRequest: AnyObject {
    func MapItems() async throws -> [MKMapItem]
    func Cancel()
}

extension MKReverseGeocodingRequest: PlaceLookupRequest {
    func MapItems() async throws -> [MKMapItem] {
        try await mapItems
    }

    func Cancel() {
        cancel()
    }
}

extension MKLocalSearch: PlaceLookupRequest {
    func MapItems() async throws -> [MKMapItem] {
        try await start().mapItems
    }

    func Cancel() {
        cancel()
    }
}

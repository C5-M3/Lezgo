//
//  TripMapAttributionInsetTests.swift
//  LezgoTests
//
//  Created by Oky Faishal on 30/11/26.
//

import CoreGraphics
import Testing
@testable import Lezgo

struct TripMapAttributionInsetTests {
    @Test func SpacerHeightClearsTheSheetThatOverlapsTheMap() {
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: 800, sheetTop: 700) == 100)
    }

    @Test func SpacerHeightNeverGoesNegativeWhenTheSheetIsBelowTheMap() {
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: 800, sheetTop: 900) == 0)
    }

    @Test func SpacerHeightKeepsFractionalPoints() {
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: 812.5, sheetTop: 700.25) == 112.25)
    }

    @Test func SpacerHeightWaitsForBothMeasurements() {
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: 0, sheetTop: 700) == 128)
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: 800, sheetTop: nil) == 128)
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: 800, sheetTop: 700) == 100)
    }

    @Test func SpacerHeightIsNeverCappedBehindATallSheet() {
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: 800, sheetTop: 100) == 700)
    }

    @Test func MaxSheetHeightLeavesRoomForTopClearanceAndAttribution() {
        #expect(TripMapView.AttributionInset.MaxSheetHeight(mapHeight: 0) == nil)
        #expect(TripMapView.AttributionInset.MaxSheetHeight(mapHeight: 800) == 579)
        #expect(TripMapView.AttributionInset.MaxSheetHeight(mapHeight: 100) == 0)
    }
}

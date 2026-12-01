//
//  TripMapAttributionInsetTests.swift
//  LezgoTests
//

import CoreGraphics
import Testing
@testable import Lezgo

struct TripMapAttributionInsetTests {
    @Test func InsetClearsTheSheetThatOverlapsTheMap() {
        #expect(TripMapView.AttributionInset.Inset(mapBottom: 800, sheetTop: 700) == 112)
    }

    @Test func InsetNeverGoesNegativeWhenTheSheetIsBelowTheMap() {
        #expect(TripMapView.AttributionInset.Inset(mapBottom: 800, sheetTop: 900) == 12)
    }

    @Test func InsetKeepsFractionalPoints() {
        #expect(TripMapView.AttributionInset.Inset(mapBottom: 812.5, sheetTop: 700.25) == 124.25)
    }

    @Test func InsetWaitsForBothMeasurements() {
        #expect(TripMapView.AttributionInset.Inset(mapBottom: 0, sheetTop: 700) == 140)
        #expect(TripMapView.AttributionInset.Inset(mapBottom: 800, sheetTop: nil) == 140)
        #expect(TripMapView.AttributionInset.Inset(mapBottom: 800, sheetTop: 700) == 112)
    }

    @Test func InsetIsCappedBelowTheTopClearance() {
        #expect(TripMapView.AttributionInset.Inset(mapBottom: 800, sheetTop: 100) == 648)
    }
}

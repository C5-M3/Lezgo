//
//  TripMapAttributionInsetTests.swift
//  LezgoTests
//

import CoreGraphics
import Testing
@testable import Lezgo

struct TripMapAttributionInsetTests {
    @Test func InsetClearsTheSheetThatOverlapsTheMap() {
        #expect(TripMapView.AttributionInset.Make(mapBottom: 800, sheetTop: 700, gap: 12) == 112)
    }

    @Test func InsetNeverGoesNegativeWhenTheSheetIsBelowTheMap() {
        #expect(TripMapView.AttributionInset.Make(mapBottom: 800, sheetTop: 900, gap: 12) == 12)
    }

    @Test func InsetKeepsFractionalPoints() {
        #expect(TripMapView.AttributionInset.Make(mapBottom: 812.5, sheetTop: 700.25, gap: 12) == 124.25)
    }

    @Test func InsetWaitsForBothMeasurements() {
        #expect(TripMapView.AttributionInset.Inset(mapBottom: 0, sheetTop: 700, gap: 12) == 140)
        #expect(TripMapView.AttributionInset.Inset(mapBottom: 800, sheetTop: nil, gap: 12) == 140)
        #expect(TripMapView.AttributionInset.Inset(mapBottom: 800, sheetTop: 700, gap: 12) == 112)
    }
}

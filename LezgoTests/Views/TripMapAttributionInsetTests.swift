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

    @Test func MaxSheetHeightWaitsForMapAndBottomEdge() {
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: .zero, topCardsBottom: nil, bottomEdge: 852
            ) == nil
        )
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: CGRect(x: 0, y: 59, width: 393, height: 759), topCardsBottom: nil, bottomEdge: 0
            ) == nil
        )
    }

    @Test func MaxSheetHeightFallsBackToTopClearanceWhenTopCardsAreUnknownOrHigher() {
        let mapFrame = CGRect(x: 0, y: 59, width: 393, height: 759)
        // topEdge = 59 + 140 = 199; sheetBottom = 852 - 25 = 827; available = 827 - (199 + 44 + 12) = 572
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: mapFrame, topCardsBottom: nil, bottomEdge: 852
            ) == 572
        )
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: mapFrame, topCardsBottom: 170, bottomEdge: 852
            ) == 572
        )
    }

    @Test func MaxSheetHeightUsesDynamicTopCardsBottomWhenTallerThanTopClearance() {
        let mapFrame = CGRect(x: 0, y: 59, width: 393, height: 759)
        // topEdge = 390; sheetBottom = 852 - 25 = 827; available = 827 - (390 + 44 + 12) = 381
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: mapFrame, topCardsBottom: 390, bottomEdge: 852
            ) == 381
        )
    }

    @Test func MaxSheetHeightNeverShrinksBelowCollapsedFloor() {
        let mapFrame = CGRect(x: 0, y: 59, width: 393, height: 300)
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: mapFrame, topCardsBottom: 350, bottomEdge: 380
            ) == TripMapView.AttributionInset.minSheetHeight
        )
    }
}

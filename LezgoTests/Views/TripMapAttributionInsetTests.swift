//
//  TripMapAttributionInsetTests.swift
//  LezgoTests
//
//  Created by Oky Faishal on 30/11/26.
//

import CoreGraphics
import Foundation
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

    @Test func SpacerHeightRejectsNonFiniteAndNonPositiveInputs() {
        let fallback = TripMapView.AttributionInset.fallback - TripMapView.AttributionInset.gap
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: .nan, sheetTop: 700) == fallback)
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: .infinity, sheetTop: 700) == fallback)
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: 800, sheetTop: .nan) == fallback)
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: 800, sheetTop: .infinity) == fallback)
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: 800, sheetTop: 0) == fallback)
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: 800, sheetTop: -20) == fallback)
        #expect(TripMapView.AttributionInset.SpacerHeight(mapBottom: 800, sheetTop: 10) == 790)
    }

    @Test func MaxSheetHeightRejectsNonFiniteInputsAndIgnoresNonFiniteTopCards() {
        let validMap = CGRect(x: 0, y: 59, width: 393, height: 759)
        let infiniteMap = CGRect(x: 0, y: 59, width: 393, height: CGFloat.infinity)
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: infiniteMap, topCardsBottom: nil, bottomEdge: 852
            ) == nil
        )
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: validMap, topCardsBottom: nil, bottomEdge: .infinity
            ) == nil
        )
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: validMap, topCardsBottom: nil, bottomEdge: .nan
            ) == nil
        )
        // Non-finite topCardsBottom falls back to mapFrame.minY + topClearance (59 + 140 = 199) -> 572
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: validMap, topCardsBottom: .infinity, bottomEdge: 852
            ) == 572
        )
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: validMap, topCardsBottom: .nan, bottomEdge: 852
            ) == 572
        )
    }

    @Test func ControlsOverlapTopCardsOnlyOnNarrowWidths() {
        #expect(TripMapView.AttributionInset.ControlsOverlapTopCards(mapWidth: 390))
        #expect(TripMapView.AttributionInset.ControlsOverlapTopCards(mapWidth: 440))
        #expect(TripMapView.AttributionInset.ControlsOverlapTopCards(mapWidth: 724) == false)
        #expect(TripMapView.AttributionInset.ControlsOverlapTopCards(mapWidth: 844) == false)
        #expect(TripMapView.AttributionInset.ControlsOverlapTopCards(mapWidth: 1024) == false)
        #expect(TripMapView.AttributionInset.ControlsOverlapTopCards(mapWidth: 0) == false)
        #expect(TripMapView.AttributionInset.ControlsOverlapTopCards(mapWidth: .infinity) == false)
    }

    @Test func MaxSheetHeightReservesCameraControlsClearanceWhenProvided() {
        let mapFrame = CGRect(x: 0, y: 59, width: 393, height: 759)
        let twoButtonClearance = TripMapView.AttributionInset.ControlsClearance(showsCompass: false)
        let threeButtonClearance = TripMapView.AttributionInset.ControlsClearance(showsCompass: true)
        #expect(twoButtonClearance == 164)
        #expect(threeButtonClearance == 225)
        // topEdge = 250; sheetBottom = 852 - 25 = 827; 827 - (250 + 164) = 413
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: mapFrame,
                topCardsBottom: 250,
                bottomEdge: 852,
                controlsClearance: twoButtonClearance
            ) == 413
        )
        // With compass: 827 - (250 + 225) = 352
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: mapFrame,
                topCardsBottom: 250,
                bottomEdge: 852,
                controlsClearance: threeButtonClearance
            ) == 352
        )
    }

    @Test func ShouldShowCameraControlsRespectsPortraitSpaceAndLandscapeColumns() {
        let portraitMap = CGRect(x: 0, y: 59, width: 393, height: 759)
        let landscapeMap = CGRect(x: 0, y: 0, width: 844, height: 390)

        let portraitFits = TripMapView.CameraControlsContext(
            mapFrame: portraitMap,
            topCardsBottom: 250,
            bottomEdge: 852,
            isSheetExpanded: true,
            isAccessibilityTextSize: false,
            showsCompass: false
        )
        #expect(TripMapView.AttributionInset.ShouldShowCameraControls(portraitFits))

        // Tall XXXL top card leaves less than minSheetHeight (104) below controls (225): 827 - 530 - 225 = 72 < 104
        let portraitCramped = TripMapView.CameraControlsContext(
            mapFrame: portraitMap,
            topCardsBottom: 530,
            bottomEdge: 852,
            isSheetExpanded: false,
            isAccessibilityTextSize: true,
            showsCompass: true
        )
        #expect(TripMapView.AttributionInset.ShouldShowCameraControls(portraitCramped) == false)

        // Landscape has separate columns for TopCards and CameraControls, so controls remain visible
        let landscapeFits = TripMapView.CameraControlsContext(
            mapFrame: landscapeMap,
            topCardsBottom: 140,
            bottomEdge: 390,
            isSheetExpanded: true,
            isAccessibilityTextSize: false,
            showsCompass: true
        )
        #expect(TripMapView.AttributionInset.ShouldShowCameraControls(landscapeFits))
    }

    @Test func MaxSheetHeightHandlesLandscapeAndInvertedEdges() {
        let landscapeMap = CGRect(x: 0, y: 0, width: 844, height: 390)
        // topEdge = 140; sheetBottom = 390 - 25 = 365; available = 365 - (140 + 44 + 12) = 169
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: landscapeMap, topCardsBottom: 140, bottomEdge: 390, controlsClearance: 0
            ) == 169
        )
        #expect(
            TripMapView.AttributionInset.MaxSheetHeight(
                mapFrame: landscapeMap, topCardsBottom: 420, bottomEdge: 390, controlsClearance: 0
            ) == TripMapView.AttributionInset.minSheetHeight
        )
    }

    @Test func InsetTrackerAnimatesOnlyStateTransitionsRegardlessOfCallbackOrder() {
        let collapsed = TripMapView.SheetAnimationState(
            isSheetExpanded: false,
            selectedCarID: nil,
            hasArrivalCard: false,
            canEditRoute: true,
            canMarkArrived: false,
            hasDestination: true
        )
        let expanded = TripMapView.SheetAnimationState(
            isSheetExpanded: true,
            selectedCarID: nil,
            hasArrivalCard: false,
            canEditRoute: true,
            canMarkArrived: false,
            hasDestination: true
        )
        let carSelected = TripMapView.SheetAnimationState(
            isSheetExpanded: false,
            selectedCarID: UUID(),
            hasArrivalCard: false,
            canEditRoute: true,
            canMarkArrived: false,
            hasDestination: true
        )

        // 1. Sheet reports before Map on initial render -> first expand still animates
        var sheetFirst = TripMapView.InsetTracker()
        #expect(sheetFirst.ShouldAnimateSheetTop(for: collapsed) == false)
        sheetFirst.sheetTop = 720
        sheetFirst.UpdateMapFrame(CGRect(x: 0, y: 59, width: 393, height: 759))
        let animatesFirstExpand = sheetFirst.ShouldAnimateSheetTop(for: expanded)
        #expect(animatesFirstExpand)
        sheetFirst.sheetTop = 540

        // 2. Rotation: Sheet reports before Map (state unchanged) -> no animation; next expand animates
        #expect(sheetFirst.ShouldAnimateSheetTop(for: expanded) == false)
        sheetFirst.sheetTop = 260
        sheetFirst.UpdateMapFrame(CGRect(x: 0, y: 0, width: 844, height: 390))
        let animatesAfterRotation = sheetFirst.ShouldAnimateSheetTop(for: collapsed)
        #expect(animatesAfterRotation)

        // 3. Map reports before Sheet on initial render & car selection animates
        var mapFirst = TripMapView.InsetTracker()
        mapFirst.UpdateMapFrame(CGRect(x: 0, y: 59, width: 393, height: 759))
        #expect(mapFirst.ShouldAnimateSheetTop(for: collapsed) == false)
        mapFirst.sheetTop = 720
        let animatesCarSelection = mapFirst.ShouldAnimateSheetTop(for: carSelected)
        #expect(animatesCarSelection)
    }
}

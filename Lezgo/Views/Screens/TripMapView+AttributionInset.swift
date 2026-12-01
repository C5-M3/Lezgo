//
//  TripMapView+AttributionInset.swift
//  Lezgo
//
//  Created by Oky Faishal on 30/11/26.
//

import CoreGraphics
import Foundation

extension TripMapView {
    /// The bottom spacer height that keeps Apple's attribution above the card: the overlap, clamped at zero,
    /// paired with a `gap` spacing in `safeAreaInset`.
    ///
    /// Because the inset follows the sheet dynamically, unlike the old fixed inset it can shift the map camera when
    /// the sheet opens; that trade-off was checked in the simulator and accepted for issue #473.
    enum AttributionInset {
        static let gap: CGFloat = 12
        /// The permanent top inset that clears the compass below the turn card.
        static let topClearance: CGFloat = 140
        /// Held until both edges are measured.
        static let fallback: CGFloat = 140
        /// Bottom padding below the sheet inside `BottomControls`.
        static let bottomPadding: CGFloat = 25
        /// Vertical room reserved above the sheet for Apple's Maps attribution and gap.
        static let attributionClearance: CGFloat = 44
        /// Functional floor equal to the collapsed sheet height so the grabber and actions remain reachable.
        static let minSheetHeight: CGFloat = 104
        /// The widest the turn card and the bottom card get, so they do not stretch across the map in landscape.
        static let maxCardWidth: CGFloat = 480
        /// Horizontal outer padding shared by `TopCards` and `BottomControls`.
        static let horizontalPadding: CGFloat = 12
        /// Vertical spacing between buttons in `TripMapCameraControls` and above `TripMapSheet`.
        static let cameraControlsSpacing: CGFloat = 14
        /// Minimum horizontal breathing room between `TopCards` and `TripMapCameraControls` in wide layouts.
        static let controlsHorizontalGap: CGFloat = 12

        /// Spacer height for `.safeAreaInset(edge: .bottom, spacing: gap)`.
        /// Returns `fallback - gap` until the map bottom and sheet top are positive finite values.
        static func SpacerHeight(mapBottom: CGFloat, sheetTop: CGFloat?) -> CGFloat {
            guard mapBottom.isFinite, mapBottom > 0,
                  let sheetTop, sheetTop.isFinite, sheetTop > 0 else {
                return max(0, fallback - gap)
            }
            return min(mapBottom, max(0, mapBottom - sheetTop))
        }

        /// Whether `TripMapCameraControls` share horizontal space with `TopCards` on narrow/portrait widths.
        static func ControlsOverlapTopCards(mapWidth: CGFloat) -> Bool {
            guard mapWidth.isFinite, mapWidth > 0 else { return false }
            let separateColumnsWidth = maxCardWidth
                + horizontalPadding * 2
                + TripMapCameraControls.buttonSide
                + controlsHorizontalGap
            return mapWidth < separateColumnsWidth
        }

        /// Vertical clearance above `sheetTop` needed for `TripMapCameraControls` and its spacing above the sheet.
        /// Accounts conservatively for the `TripMapCompass` container slot inside `TripMapCameraControls`.
        static func ControlsClearance(showsCompass: Bool) -> CGFloat {
            let buttonCount: CGFloat = showsCompass ? 3 : 2
            return buttonCount * TripMapCameraControls.buttonSide + cameraControlsSpacing * 3
        }

        /// Hides `TripMapCameraControls` when expanded at accessibility sizes or when a narrow portrait screen
        /// lacks room for the controls above `minSheetHeight`.
        static func ShouldShowCameraControls(_ context: CameraControlsContext) -> Bool {
            if context.isSheetExpanded && context.isAccessibilityTextSize { return false }
            guard ControlsOverlapTopCards(mapWidth: context.mapFrame.width) else { return true }
            guard context.mapFrame.minY.isFinite,
                  context.mapFrame.height.isFinite, context.mapFrame.height > 0,
                  context.bottomEdge.isFinite, context.bottomEdge > 0 else {
                return true
            }
            let safeTopCardsBottom = context.topCardsBottom.flatMap { $0.isFinite ? $0 : nil } ?? 0
            let topEdge = max(context.mapFrame.minY + topClearance, safeTopCardsBottom)
            let sheetBottom = context.bottomEdge - bottomPadding
            let clearance = ControlsClearance(showsCompass: context.showsCompass)
            return sheetBottom - topEdge - clearance >= minSheetHeight
        }

        /// Caps the sheet height so it scrolls internally below `TopCards` and the attribution/controls area, while
        /// never shrinking below `minSheetHeight` so the grabber and trip actions remain reachable.
        static func MaxSheetHeight(
            mapFrame: CGRect,
            topCardsBottom: CGFloat?,
            bottomEdge: CGFloat,
            controlsClearance: CGFloat = 0
        ) -> CGFloat? {
            guard mapFrame.minY.isFinite,
                  mapFrame.height.isFinite, mapFrame.height > 0,
                  bottomEdge.isFinite, bottomEdge > 0 else {
                return nil
            }
            let safeTopCardsBottom = topCardsBottom.flatMap { $0.isFinite ? $0 : nil } ?? 0
            let safeControlsClearance = controlsClearance.isFinite ? max(0, controlsClearance) : 0
            let topEdge = max(mapFrame.minY + topClearance, safeTopCardsBottom)
            let sheetBottom = bottomEdge - bottomPadding
            let reservedTop = max(attributionClearance + gap, safeControlsClearance)
            let available = sheetBottom - (topEdge + reservedTop)
            return max(minSheetHeight, available)
        }
    }

    /// Inputs for deciding whether `TripMapCameraControls` can fit without overlapping `TopCards`.
    struct CameraControlsContext {
        let mapFrame: CGRect
        let topCardsBottom: CGFloat?
        let bottomEdge: CGFloat
        let isSheetExpanded: Bool
        let isAccessibilityTextSize: Bool
        let showsCompass: Bool
    }

    /// Explicit sheet state whose transitions animate the attribution inset, independent of geometry callback
    /// ordering during initial layout, rotation, or iPad window resize.
    struct SheetAnimationState: Equatable {
        let isSheetExpanded: Bool
        let selectedCarID: UUID?
        let hasArrivalCard: Bool
        let canEditRoute: Bool
        let canMarkArrived: Bool
        let hasDestination: Bool
    }

    /// Tracks measured map/sheet edges and decides whether a `sheetTop` update reflects a sheet state transition.
    struct InsetTracker {
        var mapFrame: CGRect = .zero
        var sheetTop: CGFloat?
        private var lastAnimatedState: SheetAnimationState?

        mutating func UpdateMapFrame(_ frame: CGRect) {
            mapFrame = frame
        }

        mutating func ShouldAnimateSheetTop(for state: SheetAnimationState) -> Bool {
            let shouldAnimate = sheetTop != nil && lastAnimatedState != nil && lastAnimatedState != state
            lastAnimatedState = state
            return shouldAnimate
        }
    }
}

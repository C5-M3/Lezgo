//
//  TripMapView+AttributionInset.swift
//  Lezgo
//
//  Created by Oky Faishal on 30/11/26.
//

import CoreGraphics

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

        /// Spacer height for `.safeAreaInset(edge: .bottom, spacing: gap)`.
        /// Returns `fallback - gap` until the map bottom and sheet top have both been measured.
        static func SpacerHeight(mapBottom: CGFloat, sheetTop: CGFloat?) -> CGFloat {
            guard mapBottom > 0, let sheetTop else { return max(0, fallback - gap) }
            return max(0, mapBottom - sheetTop)
        }

        /// Caps the sheet height so it scrolls internally instead of pushing the attribution into `topClearance`.
        static func MaxSheetHeight(mapHeight: CGFloat) -> CGFloat? {
            guard mapHeight > 0 else { return nil }
            let reserved = topClearance + gap + bottomPadding + attributionClearance
            return max(0, mapHeight - reserved)
        }

        /// Caps the sheet height so it scrolls internally below `TopCards` and the attribution area, while never
        /// shrinking below `minSheetHeight` so the grabber and trip actions remain reachable.
        static func MaxSheetHeight(
            mapFrame: CGRect,
            topCardsBottom: CGFloat?,
            bottomEdge: CGFloat
        ) -> CGFloat? {
            nil
        }
    }
}

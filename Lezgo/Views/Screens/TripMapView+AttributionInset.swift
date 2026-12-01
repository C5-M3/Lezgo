//
//  TripMapView+AttributionInset.swift
//  Lezgo
//

import CoreGraphics

extension TripMapView {
    /// The bottom inset that keeps Apple's attribution above the card: the overlap, clamped at zero, plus a gap,
    /// capped so the attribution never rises above the permanent top clearance.
    ///
    /// The inset is dynamic (it follows the sheet), so unlike the old fixed inset it can move the map camera when the
    /// sheet opens (ADR 0027); that trade-off was checked in the simulator and accepted for issue #473.
    enum AttributionInset {
        static let gap: CGFloat = 12
        /// The permanent top inset that clears the compass below the turn card.
        static let topClearance: CGFloat = 140
        /// Held until both edges are measured.
        static let fallback: CGFloat = 140

        /// `fallback` until the map bottom and sheet top have both been measured.
        static func Inset(mapBottom: CGFloat, sheetTop: CGFloat?) -> CGFloat {
            guard mapBottom > 0, let sheetTop else { return fallback }
            let overlap = max(0, mapBottom - sheetTop)
            let cap = max(gap, mapBottom - topClearance - gap)
            return min(overlap + gap, cap)
        }
    }
}

//
//  TripMapView+AttributionInset.swift
//  Lezgo
//

import SwiftUI

extension TripMapView {
    /// The inset that keeps Apple's attribution above the card: the overlap, plus a gap; clamped at zero.
    enum AttributionInset {
        static let gap: CGFloat = 12
        /// The legacy fixed inset, held until both edges are measured. The separate permanent 140 pt top inset clears
        /// the compass below the turn card; it is not this fallback.
        static let fallback: CGFloat = 140

        static func Make(mapBottom: CGFloat, sheetTop: CGFloat, gap: CGFloat) -> CGFloat {
            max(0, mapBottom - sheetTop) + gap
        }

        /// `fallback` until the map bottom and sheet top have both been measured.
        static func Inset(mapBottom: CGFloat, sheetTop: CGFloat?, gap: CGFloat) -> CGFloat {
            guard mapBottom > 0, let sheetTop else { return fallback }
            return Make(mapBottom: mapBottom, sheetTop: sheetTop, gap: gap)
        }
    }
}

//
//  TripMapView+AttributionInset.swift
//  Lezgo
//

import SwiftUI

extension TripMapView {
    /// The inset that keeps Apple's attribution above the card: the overlap, plus a gap; clamped at zero.
    enum AttributionInset {
        static let gap: CGFloat = 12

        static func Make(mapBottom: CGFloat, sheetTop: CGFloat, gap: CGFloat) -> CGFloat {
            max(0, mapBottom - sheetTop) + gap
        }
    }
}

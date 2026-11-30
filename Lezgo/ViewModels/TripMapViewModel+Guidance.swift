//
//  TripMapViewModel+Guidance.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 30/11/26.
//

import Foundation

/// The next turn on this phone's map (`specs/UserStories.md` → US-06, "Voice guidance"). MapKit only knows the
/// planned roads, so its answer is adjusted here against the road the group actually drove.
extension TripMapViewModel {
    /// Asks for new guidance from my car and keeps MapKit's raw answer. The turn is adjusted and spoken locally by
    /// `ApplyGuidance()`, after this update has found its way back locally. On failure the last answer stays: an
    /// old turn and time are more useful to a driver than an empty card, and the next update tries again.
    func RefreshGuidance() async {
        guard isRefreshingGuidance == false, let state, let myCoordinate else { return }
        isRefreshingGuidance = true
        defer { isRefreshingGuidance = false }
        guard let newGuidance = try? await navigator.Guidance(from: myCoordinate, along: state) else { return }
        rawGuidance = newGuidance
    }

    /// Adjusts the last answer to the road this phone's map draws, with the way back found so far. Local, so it can
    /// run again after `UpdateWayBack()` without a second network request.
    func ApplyGuidance() {
        guard let rawGuidance, let state, let myCoordinate else { return }
        guidance = following.Guidance(adjusting: rawGuidance, from: myCoordinate, in: state) ?? rawGuidance
    }
}

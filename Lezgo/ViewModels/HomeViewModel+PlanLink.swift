//
//  HomeViewModel+PlanLink.swift
//  Lezgo
//
//  Created by Oky Faishal on 29/11/26.
//

import Foundation

extension HomeViewModel {
    /// `true` while a trip owns Home. The 300 ms cover changes leave both sessions nil, so they count too: a link
    /// accepted then opens behind the new cover and reappears after it closes (review r3-1).
    var isHomeTakenByTrip: Bool {
        activeDraftTrip != nil || activeTripSession != nil || activeMapSession != nil
            || isTransitioningToTripMap || isReturningToTripRoom
    }

    /// Applies the pending plan link to Set Route (US-08). Home reads the link and iCloud on separate tasks, so a
    /// trip may have taken Home over while the link was on its way; then the destination is dropped instead of
    /// being shown behind, or after, that trip (review r2-1).
    func ConsumePlanLink() {
        guard let destination = plannedDestination else { return }
        guard !isHomeTakenByTrip else {
            plannedDestination = nil
            return
        }
        planLinkSearch?(destination)
        planLinkIsShown = true
        ShowSplitDestination(.lead)
        plannedDestination = nil
    }

    /// Removes only the search a plan link put in Set Route, leaving a search the person typed themselves alone.
    func CancelPlanLinkSearch() {
        guard planLinkIsShown else { return }
        planLinkSearch?(nil)
        planLinkIsShown = false
    }
}

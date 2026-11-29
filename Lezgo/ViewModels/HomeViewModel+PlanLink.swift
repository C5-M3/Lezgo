//
//  HomeViewModel+PlanLink.swift
//  Lezgo
//
//  Created by Oky Faishal on 29/11/26.
//

import Foundation

extension HomeViewModel {
    /// Applies the pending plan link to Set Route (US-08). Home reads the link and iCloud on separate tasks, so a
    /// trip may have taken Home over while the link was on its way; then the destination is dropped instead of
    /// being shown behind, or after, that trip (review r2-1).
    func ConsumePlanLink() {
        guard let destination = plannedDestination else { return }
        guard activeDraftTrip == nil, activeTripSession == nil, activeMapSession == nil else {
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

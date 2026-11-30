//
//  CarPlayNavigationSession.swift
//  Lezgo
//

import CarPlay

/// The guidance calls the map template makes on `CPNavigationSession`.
///
/// `CPNavigationSession` has no public initializer, so a test cannot create one. The template takes a factory that
/// returns this protocol instead, and a test passes a spy that records the calls (issue #404).
protocol CarPlayNavigationSession: AnyObject {
    func pauseTrip(for reason: CPNavigationSession.PauseReason, description: String?)
    func resumeTrip(updatedRouteInformation: CPRouteInformation)
    var upcomingManeuvers: [CPManeuver] { get set }
    func updateEstimates(_ estimates: CPTravelEstimates, for maneuver: CPManeuver)
    func finishTrip()
    func cancelTrip()
}

extension CPNavigationSession: CarPlayNavigationSession {}

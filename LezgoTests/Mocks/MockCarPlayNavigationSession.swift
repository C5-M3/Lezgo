//
//  MockCarPlayNavigationSession.swift
//  LezgoTests
//

import CarPlay
@testable import Lezgo

/// Records the guidance calls the map template makes, so a test can prove a paused session was resumed.
final class MockCarPlayNavigationSession: CarPlayNavigationSession {
    enum Call: Equatable {
        case pause(CPNavigationSession.PauseReason)
        case resume
        case updateEstimates
        case finish
        case cancel
    }

    private(set) var calls: [Call] = []
    var upcomingManeuvers: [CPManeuver] = []

    func pauseTrip(for reason: CPNavigationSession.PauseReason, description: String?) {
        calls.append(.pause(reason))
    }

    func resumeTrip(updatedRouteInformation: CPRouteInformation) {
        calls.append(.resume)
    }

    func updateEstimates(_ estimates: CPTravelEstimates, for maneuver: CPManeuver) {
        calls.append(.updateEstimates)
    }

    func finishTrip() {
        calls.append(.finish)
    }

    func cancelTrip() {
        calls.append(.cancel)
    }
}

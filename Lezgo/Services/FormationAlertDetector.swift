//
//  FormationAlertDetector.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 28/10/26.
//

import CoreLocation

/// Decides a member's formation alert from each new trip state (`specs/UserStories.md` → US-06, "Formation alerts").
///
/// Off route, past the destination and ahead of the leader must last 5 seconds, so a GPS jump of a few seconds gives
/// no alert, but a wrong turn shows within seconds, as in Apple Maps. Time is read from the car's own `lastSeenAt`, so
/// a slow network does not stretch or shorten the wait.
struct FormationAlertDetector {
    /// Further than this from the route counts as off route.
    static let offRouteDistance: CLLocationDistance = 50
    /// Further than this past the next unvisited checkpoint counts as passing it.
    static let passedCheckpointDistance: CLLocationDistance = 200
    /// Further than this ahead of the leader, along the route, counts as ahead of the leader.
    static let aheadOfLeaderDistance: CLLocationDistance = 100
    /// Further than this past the end of the route counts as passing the destination; closer is parking.
    static let passedDestinationDistance: CLLocationDistance = 100
    /// How long off route, past the destination or ahead of the leader must last before the alert shows.
    static let holdTime: TimeInterval = 5

    /// When the car last went off the route, while it still has no alert for it.
    private var offRouteSince: Date?
    /// When the car last went too far ahead of the leader.
    private var aheadOfLeaderSince: Date?

    /// The alert of `participantID` in this state. Only one shows at a time: passed destination, off route, passed
    /// checkpoint, then ahead of the leader. The leader never has one.
    mutating func Update(_ state: TripState, for participantID: UUID) -> FormationAlert {
        guard let car = state.participants.first(where: { $0.id == participantID }),
              car.IsLeader(in: state.trip) == false,
              let coordinate = car.coordinate,
              let position = RoutePosition.Locate(coordinate, on: Polyline(of: state)) else {
            offRouteSince = nil
            aheadOfLeaderSince = nil
            return .none
        }
        // Past the destination is off the end of the route too; one wait covers both, as only one shows.
        let isOffRoute = HasLasted(
            position.distanceFromRoute > Self.offRouteDistance && IsOnShortcut(car, at: coordinate, in: state) == false,
            since: &offRouteSince,
            at: car.lastSeenAt
        )
        let isAheadOfLeader = HasLasted(
            IsAheadOfLeader(position, in: state, at: car.lastSeenAt),
            since: &aheadOfLeaderSince,
            at: car.lastSeenAt
        )
        if isOffRoute, HasPassedDestination(at: coordinate, in: state) { return .passedDestination }
        // At the end of the road the car is at the destination, not out on the road: let arrival offer "I've Arrived".
        // Only where that button is available; further out there is no arrival path, so the alert must still show.
        if isOffRoute,
           IsPastRouteEnd(at: coordinate, in: state) == false || IsWithinArrivalRadius(coordinate, in: state) == false {
            return .offRoute
        }
        if HasPassedNextCheckpoint(position, in: state) { return .passedCheckpoint }
        if isAheadOfLeader { return .aheadOfLeader }
        return .none
    }

    /// The group's road: the leader's footprint, then the route ahead of the leader (see `TripState.groupPath`). A
    /// member behind the leader is measured against the road the leader actually took, not only the route ahead.
    private func Polyline(of state: TripState) -> [Coordinate] {
        state.groupPath
    }

    /// The route the leader planned, without the footprint: where the destination and its final leg are.
    private func PlannedPolyline(of state: TripState) -> [Coordinate] {
        state.route?.polyline ?? state.waypoints.map(\.coordinate)
    }

    /// Whether "I've Arrived" is available here, so a quiet map leaves the driver a way out. The radius is the same
    /// one the arrival button uses; beyond it a car projecting onto the end is simply off the road.
    private func IsWithinArrivalRadius(_ coordinate: Coordinate, in state: TripState) -> Bool {
        guard let destination = state.destination else { return false }
        return coordinate.Distance(to: destination.coordinate) <= TripMapManualArrival.maxDistance
    }

    /// A member driving the shorter road their phone gave them has not left the route. Such a road starts on the
    /// group's road; a way back after a wrong turn starts where the car already was, off it.
    private func IsOnShortcut(_ car: Participant, at coordinate: Coordinate, in state: TripState) -> Bool {
        guard let start = car.wayBack.first,
              let startPosition = RoutePosition.Locate(start, on: Polyline(of: state)),
              startPosition.distanceFromRoute <= Self.offRouteDistance,
              let position = RoutePosition.Locate(coordinate, on: car.wayBack) else { return false }
        return position.distanceFromRoute <= Self.offRouteDistance
    }

    /// Whether `condition` has held for `holdTime`, keeping in `since` when it started.
    private func HasLasted(_ condition: Bool, since: inout Date?, at date: Date) -> Bool {
        guard condition else {
            since = nil
            return false
        }
        let start = since ?? date
        since = start
        return date.timeIntervalSince(start) >= Self.holdTime
    }

    private func HasPassedNextCheckpoint(_ position: RoutePosition, in state: TripState) -> Bool {
        guard let checkpoint = state.nextCheckpoint,
              let checkpointPosition = RoutePosition.Locate(checkpoint.coordinate, on: Polyline(of: state)) else {
            return false
        }
        return position.distanceAlongRoute - checkpointPosition.distanceAlongRoute > Self.passedCheckpointDistance
    }

    /// The car's nearest point on the planned route is its end: it is at the destination, not somewhere off the
    /// road. The group path cannot answer this: once the leader turns past the destination, a car beside the end
    /// projects onto a footprint leg before the path's end.
    private func IsPastRouteEnd(at coordinate: Coordinate, in state: TripState) -> Bool {
        let planned = PlannedPolyline(of: state)
        guard let end = planned.last,
              let carPosition = RoutePosition.Locate(coordinate, on: planned),
              let endPosition = RoutePosition.Locate(end, on: planned) else { return false }
        return carPosition.distanceAlongRoute >= endPosition.distanceAlongRoute - 1
    }

    /// Every checkpoint is visited and the car has driven more than 100 m beyond the planned route's end on its
    /// final leg. The end and its bearing come from the planned route, not the group path: the leader's footprint
    /// repeats the end or runs past it, which leaves the final leg missing or pointing backwards. The car must
    /// actually project onto that end: on a looping route a car near an earlier leg can still point forward from
    /// the end. Once it does, lateral distance says nothing about passing it; the bearing and straight distance
    /// from the end give the part travelled in the road's direction instead.
    private func HasPassedDestination(at coordinate: Coordinate, in state: TripState) -> Bool {
        let planned = PlannedPolyline(of: state)
        guard state.nextCheckpoint == nil, IsPastRouteEnd(at: coordinate, in: state),
              let end = planned.last,
              let beforeEnd = planned.dropLast().last(where: { $0 != end }) else { return false }
        let roadBearing = PathTurns.Bearing(from: beforeEnd, to: end)
        let bearingToCar = PathTurns.Bearing(from: end, to: coordinate)
        let forward = coordinate.Distance(to: end) * cos((bearingToCar - roadBearing) * .pi / 180)
        return forward > Self.passedDestinationDistance
    }

    /// An offline leader pauses this alert: their last position says nothing about where they are now.
    private func IsAheadOfLeader(_ position: RoutePosition, in state: TripState, at date: Date) -> Bool {
        guard let leader = state.leader,
              leader.IsOnline(at: date),
              let leaderCoordinate = leader.coordinate,
              let leaderPosition = RoutePosition.Locate(leaderCoordinate, on: Polyline(of: state)) else {
            return false
        }
        return position.distanceAlongRoute - leaderPosition.distanceAlongRoute > Self.aheadOfLeaderDistance
    }
}

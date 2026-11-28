//
//  LiveTripService+ReplaceRoute.swift
//  Lezgo
//

import CloudKit
import Foundation

// MARK: - Replacing the route

extension LiveTripService {
    /// Saves the new waypoints and route first and the trip last, so a phone never sees a route version without
    /// its route. The trip save is conditional, so a concurrent change makes the whole replacement run again.
    /// - Parameter keepsDestination: a destination still in the same place keeps its record, and with it every
    ///   "I've Arrived" saved for it.
    func ReplaceRoute(
        _ tripID: UUID,
        with plan: TripPlan,
        by leaderID: UUID,
        allowing allowedStatuses: [TripStatus] = [.inTrip],
        keepsDestination: Bool = false,
        _ change: (inout Trip) -> Void
    ) async throws {
        try await Run {
            guard plan.isValid else { throw TripServiceError.notAllowed }
            for _ in 0..<Self.tripSaveAttempts {
                let (trip, record) = try await reader.OpenTrip(tripID, by: leaderID)
                guard allowedStatuses.contains(trip.status) else { throw TripServiceError.notAllowed }
                let oldWaypoints = try await reader.Children(of: tripID, type: TripRecordMapper.waypointType)
                let oldRoutes = try await reader.Children(of: tripID, type: TripRecordMapper.routeType)
                let oldDestination = keepsDestination
                    ? try oldWaypoints.map(TripRecordMapper.MakeWaypoint).first { $0.kind == .destination }
                    : nil

                var changed = trip
                changed.routeVersion += 1
                change(&changed)
                let waypoints = plan.MakeWaypoints(tripID: tripID, keeping: oldDestination)
                let keptRecordIDs = Set(waypoints.map { TripRecordMapper.RecordID($0.id) })
                let oldRecordIDs = (oldWaypoints + oldRoutes)
                    .map(\.recordID)
                    .filter { keptRecordIDs.contains($0) == false }
                let route = Route(id: UUID(), tripID: tripID, version: changed.routeVersion, polyline: plan.polyline)
                try await database.Save(
                    waypoints.map { TripRecordMapper.MakeRecord($0) } + [TripRecordMapper.MakeRecord(route)],
                    savePolicy: .allKeys
                )
                TripRecordMapper.Write(changed, into: record)
                do {
                    try await database.Save([record], savePolicy: .ifServerRecordUnchanged)
                } catch {
                    guard TripServiceError(cloudKitError: error) == .conflict else { throw error }
                    continue
                }
                try await database.Delete(oldRecordIDs)
                return
            }
            throw TripServiceError.conflict
        }
    }
}

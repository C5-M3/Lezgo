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
    /// An attempt whose trip save fails deletes the records it created, leaving any record it kept untouched.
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
                let candidates = waypoints.map { TripRecordMapper.MakeRecord($0) }
                    + [TripRecordMapper.MakeRecord(route)]
                let existingIDs = Set((oldWaypoints + oldRoutes).map(\.recordID))
                // A kept destination already has a record, so only the new IDs belong to this attempt. Deleting the
                // kept one would lose its "I've Arrived" and leave the trip without a destination.
                let candidateIDs = candidates.map(\.recordID).filter { existingIDs.contains($0) == false }
                try await database.Save(candidates, savePolicy: .allKeys)
                TripRecordMapper.Write(changed, into: record)
                do {
                    try await database.Save([record], savePolicy: .ifServerRecordUnchanged)
                } catch {
                    // The trip did not accept this version. Drop this attempt's records before retrying or giving
                    // up, so a lost race does not leave a route and stops nobody asked for.
                    try? await database.Delete(candidateIDs)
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

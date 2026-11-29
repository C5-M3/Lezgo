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
    /// An attempt that loses the trip save deletes the records it created, leaving any record it kept untouched.
    /// Any other trip save error keeps them, because the save may have reached the server anyway.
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
                let existingIDs = Set((oldWaypoints + oldRoutes).map(\.recordID))
                // A kept destination already has a record. Saving it with this attempt would give it the timestamp
                // of a route nobody accepts when the trip save loses the race, and readers bind stops to a route by
                // a two-second window, so the group would lose its destination. Only new records belong to an
                // attempt; the kept one is stamped once the trip save is accepted or left ambiguous (#439).
                let newRecords = waypoints
                    .filter { existingIDs.contains(TripRecordMapper.RecordID($0.id)) == false }
                    .map { TripRecordMapper.MakeRecord($0) }
                let keptRecords = waypoints
                    .filter { existingIDs.contains(TripRecordMapper.RecordID($0.id)) }
                    .map { TripRecordMapper.MakeRecord($0) }
                let candidates = newRecords + [TripRecordMapper.MakeRecord(route)]
                let candidateIDs = candidates.map(\.recordID)
                try await database.Save(candidates, savePolicy: .allKeys)
                TripRecordMapper.Write(changed, into: record)
                var tripSaveError: (any Error)?
                do {
                    try await database.Save([record], savePolicy: .ifServerRecordUnchanged)
                } catch {
                    tripSaveError = error
                }

                if let tripSaveError, TripServiceError(cloudKitError: tripSaveError) == .conflict {
                    // The lost race left no route, so this attempt's records are safe to remove.
                    try await DeleteCandidates(candidateIDs)
                    continue
                }

                // The trip accepted this version, or the reply was lost and it may have. Either way the route can
                // be live, so stamp the kept destination with this attempt's time before reporting any error.
                if keptRecords.isEmpty == false { try await database.Save(keptRecords, savePolicy: .allKeys) }
                if let tripSaveError { throw tripSaveError }
                try await database.Delete(oldRecordIDs)
                return
            }
            throw TripServiceError.conflict
        }
    }

    /// How many times an abandoned attempt retries deleting the records it created.
    private static let routeCleanupAttempts = 3

    /// A failed rollback must be retried and reported rather than silently leaving orphan records behind.
    private func DeleteCandidates(_ recordIDs: [CKRecord.ID]) async throws {
        var cleanupError: (any Error)?
        for _ in 0..<Self.routeCleanupAttempts {
            do {
                try await database.Delete(recordIDs)
                cleanupError = nil
                break
            } catch {
                cleanupError = error
            }
        }
        if let cleanupError { throw TripServiceError(cloudKitError: cleanupError) }
    }
}

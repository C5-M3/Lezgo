//
//  LiveTripService+CreateTrip.swift
//  Lezgo
//

import CloudKit
import Foundation

extension LiveTripService {
    /// Creates a trip in `LOBBY` with a fresh room code and this phone's account as leader. Each attempt saves with
    /// `.ifServerRecordUnchanged`; a conflicting attempt is deleted before retrying with another code (#391). A
    /// failed seat claim is settled by the live seat so a trip that did commit is kept (review r3-3).
    ///
    /// - Note: This is a mitigation, not a uniqueness rule: the conditional save guards this trip's own record ID,
    ///   not the room code, and the room-code query index can lag behind a save. Two phones creating at the same
    ///   moment can still leave two open trips with the same code. `JoinTrip` refuses an ambiguous code once both
    ///   are indexed; see `CloudKit/TripSync.md`.
    func CreateTrip(plan: TripPlan, profile: ParticipantProfile?) async throws -> TripSession {
        try await Run {
            guard plan.isValid else { throw TripServiceError.notAllowed }
            // Looking first refuses the usual case without writing anything; the claim below settles a race.
            guard try await LiveSeat() == nil else { throw TripServiceError.alreadyInTrip }
            let me = try await UserRecordName()
            for _ in 0..<Self.tripSaveAttempts {
                let tripID = UUID()
                let leader = Participant.Joining(
                    tripID: tripID, userRecordID: me, profile: profile, isLeader: true, at: clock()
                )
                let trip = Trip(
                    id: tripID, roomCode: try await UnusedRoomCode(), status: .lobby,
                    leaderParticipantID: leader.id, currentWaypointIndex: 0, routeVersion: 1,
                    createdAt: clock(), startedAt: nil, endedAt: nil
                )
                let waypoints = plan.MakeWaypoints(tripID: tripID)
                let route = Route(id: UUID(), tripID: tripID, version: 1, polyline: plan.polyline)
                let records = [TripRecordMapper.MakeRecord(trip)]
                    + waypoints.map { TripRecordMapper.MakeRecord($0) }
                    + [TripRecordMapper.MakeRecord(leader), TripRecordMapper.MakeRecord(route)]
                let state = TripState(trip: trip, waypoints: waypoints, participants: [leader], route: route)
                do {
                    try await database.Save(records, savePolicy: .ifServerRecordUnchanged)
                } catch {
                    guard TripServiceError(cloudKitError: error) == .conflict else { throw error }
                    // The save may have landed before CloudKit rejected it; a failed delete must be reported (#391).
                    try await RollBack(records)
                    continue
                }
                do {
                    try await ClaimSeat(tripID: tripID, participantID: leader.id, undoingWith: records)
                } catch {
                    // The live seat decides whether the failed claim still committed the trip (review r3-3).
                    if let session = try await ResolveFailedCreateClaim(
                        error, tripID: tripID, participantID: leader.id, records: records, state: state
                    ) { return session }
                    throw error
                }
                return TripSession(myParticipantID: leader.id, state: state)
            }
            throw TripServiceError.conflict
        }
    }
}

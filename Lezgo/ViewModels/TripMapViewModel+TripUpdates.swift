//
//  TripMapViewModel+TripUpdates.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 30/11/26.
//

import Foundation

/// A checkpoint move with the route it belongs to, so a retry from an old route is never applied to a new one.
struct CheckpointWrite {
    let waypointIndex: Int
    let routeVersion: Int
}

/// The saves that follow a trip update. Each kind keeps one slot, so a newer value replaces one that has not started
/// yet and a slow request cannot pile up duplicates. An alert and a checkpoint have different slots, so neither is
/// dropped for the other. The save task wakes on `updates` whenever a write is available.
final class TripUpdateSaver {
    enum Kind: Hashable { case alert, checkpoint, wayBack }

    enum Write {
        case alert(FormationAlert)
        case checkpoint(CheckpointWrite)
        case wayBack([Coordinate])

        var kind: Kind {
            switch self {
            case .alert: .alert
            case .checkpoint: .checkpoint
            case .wayBack: .wayBack
            }
        }
    }

    private var pending: [Kind: Write] = [:]
    private var inFlight: [Kind: Write] = [:]
    private let updates: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() {
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        updates = stream
        self.continuation = continuation
    }

    /// The alert queued or being saved, so a change is measured against it and not the stale server copy.
    var queuedAlert: FormationAlert? {
        guard case .alert(let alert)? = pending[.alert] ?? inFlight[.alert] else { return nil }
        return alert
    }

    /// The way back queued or being saved; `[]` is a queued clear.
    var queuedWayBack: [Coordinate]? {
        guard case .wayBack(let path)? = pending[.wayBack] ?? inFlight[.wayBack] else { return nil }
        return path
    }

    func Enqueue(alert: FormationAlert) {
        pending[.alert] = .alert(alert)
        continuation.yield()
    }

    func Enqueue(checkpoint: CheckpointWrite) {
        pending[.checkpoint] = .checkpoint(checkpoint)
        continuation.yield()
    }

    func Enqueue(wayBack: [Coordinate]) {
        pending[.wayBack] = .wayBack(wayBack)
        continuation.yield()
    }

    /// Drops a queued checkpoint that belongs to a route the group has left.
    func DropCheckpoint(fromOldRoute routeVersion: Int) {
        guard case .checkpoint(let write)? = pending[.checkpoint], write.routeVersion != routeVersion else { return }
        pending[.checkpoint] = nil
    }

    /// Waits for a write whose kind is free, then marks it in flight. The signal stream is bounded, but every kind
    /// keeps its own slot, so an alert and a checkpoint are never dropped for one another.
    func NextWrite() async -> Write? {
        while true {
            if let (kind, write) = pending.first(where: { inFlight[$0.key] == nil }) {
                pending.removeValue(forKey: kind)
                inFlight[kind] = write
                return write
            }
            var iterator = updates.makeAsyncIterator()
            guard await iterator.next() != nil else { return nil }
        }
    }

    /// The write finished; its kind is free for the next one of that kind.
    func Finish(_ write: Write) {
        inFlight.removeValue(forKey: write.kind)
    }

    func FinishUpdates() {
        continuation.finish()
    }
}

// MARK: Following the trip

extension TripMapViewModel {
    /// Follows the trip until it closes on this phone; then `Start` stops sharing the position too.
    ///
    /// The reroute and the saves run beside the trip updates, so a slow request never holds back the cars, alerts
    /// and guidance on the map.
    func FollowTrip() async {
        let (rerouteStates, rerouteInput) = AsyncStream<TripState>.makeStream(bufferingPolicy: .bufferingNewest(1))
        await withTaskGroup(of: Void.self) { group in
            if let reroute {
                group.addTask { await reroute.Run(rerouteStates, myParticipantID: self.myParticipantID) }
            }
            group.addTask { await self.SaveTripUpdates() }
            await ApplyTripUpdates(rerouteInput: rerouteInput)
            rerouteInput.finish()
            writes.FinishUpdates()
            // A closed trip is never rerouted, even with states still waiting.
            if closeReason != nil { group.cancelAll() }
        }
    }

    private func ApplyTripUpdates(rerouteInput: AsyncStream<TripState>.Continuation) async {
        for await newState in tripService.TripUpdates(tripID: tripID) {
            // A late fetch can still carry the old route; phones never go back to an older version.
            if let state, newState.trip.routeVersion < state.trip.routeVersion { continue }
            state = WithMyGPS(newState)
            updatedAt = clock()
            NoteArrivals()
            notices.Update(newState)
            NoticeTripClosed(newState)
            CloseEditRouteIfNotAllowed()
            if closeReason != nil { return }
            CloseCardOfGoneCar()
            rerouteInput.yield(newState)

            // MapKit's turn answer starts here so a slow way-back lookup cannot hold the turn card.
            async let guidanceRefresh = RefreshGuidance()

            // Local detections are queued before waiting for guidance: a held request never holds back a save.
            let current = state ?? newState
            await following.UpdateWayBack(in: current)
            let alert = ApplyMyAlert(pending: writes.queuedAlert)
            AnnounceAlertAndNotice()
            if let alert { writes.Enqueue(alert: alert) }
            writes.DropCheckpoint(fromOldRoute: current.trip.routeVersion)
            if let checkpoint = CheckpointToPass(routeVersion: current.trip.routeVersion) {
                writes.Enqueue(checkpoint: CheckpointWrite(
                    waypointIndex: checkpoint, routeVersion: current.trip.routeVersion
                ))
            }
            if let path = following.WayBackToShare(in: current, pending: writes.queuedWayBack) {
                writes.Enqueue(wayBack: path)
            }

            // Guidance is adjusted only after this update's way back is available.
            await guidanceRefresh
            ApplyGuidance()
            AnnounceTurn()
        }
    }

    /// Saves what the updates found, one kind at a time. A slow write holds no turn, banner or car position.
    private func SaveTripUpdates() async {
        while let write = await writes.NextWrite() {
            switch write {
            case .alert(let alert):
                // A failed save is offered again by the next update, because the alert was never marked saved.
                _ = await SaveMyAlert(alert)
            case .checkpoint(let checkpoint):
                if checkpoint.routeVersion == state?.trip.routeVersion, isLeader {
                    if await PassCheckpoint(checkpoint.waypointIndex) == false {
                        checkpointRetry = checkpoint
                    }
                }
            case .wayBack(let path):
                // A failed save is offered again by the next update, because nothing was marked shared.
                await following.ShareWayBack(path)
            }
            writes.Finish(write)
        }
    }

    /// Every GPS reading moves this phone's car and its guidance at once, without waiting for the trip to send the
    /// position back a moment later.
    func FollowMyGPS(_ readings: AsyncStream<LocationReading>) async {
        for await reading in readings {
            myReading = reading
            state = state.map(WithMyGPS)
            NoteArrivals()
            if let state { await following.Record(reading, in: state) }
            AnnounceAlertAndNotice()
            await RefreshGuidance()
            ApplyGuidance()
            AnnounceTurn()
        }
    }

    private func NoteArrivals() {
        guard let state else { return }
        arrivalOrder.Update(state, myParticipantID: myParticipantID, at: updatedAt ?? clock())
    }

    /// The trip with this phone's car at its own latest GPS reading, so checkpoints, alerts and the reroute use it
    /// too. The trip's copy of it is a few seconds old.
    private func WithMyGPS(_ tripState: TripState) -> TripState {
        var tripState = myReading.map { tripState.Moving(myParticipantID, to: $0) } ?? tripState
        // The leader's own footprint is fresher than the copy the trip sends back.
        if following.trail.points.isEmpty == false, tripState.trip.leaderParticipantID == myParticipantID {
            tripState.trail = following.trail.points
        }
        return tripState
    }
}

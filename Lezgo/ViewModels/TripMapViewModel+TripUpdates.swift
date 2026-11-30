//
//  TripMapViewModel+TripUpdates.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 30/11/26.
//

import Foundation

/// A network write that follows a trip update but must not hold the next one.
private enum TripWrite {
    case alert(FormationAlert)
    case checkpoint(Int)
    case wayBack([Coordinate])
}

// MARK: Following the trip

extension TripMapViewModel {
    /// Follows the trip until it closes on this phone; then `Start` stops sharing the position too.
    ///
    /// The reroute and the saves run beside the trip updates, so a slow request never holds back the cars, alerts
    /// and guidance on the map.
    func FollowTrip() async {
        let (rerouteStates, rerouteInput) = AsyncStream<TripState>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let (writes, writeInput) = AsyncStream<TripWrite>.makeStream()
        await withTaskGroup(of: Void.self) { group in
            if let reroute {
                group.addTask { await reroute.Run(rerouteStates, myParticipantID: self.myParticipantID) }
            }
            group.addTask { await self.SaveTripUpdates(writes) }
            await ApplyTripUpdates(rerouteInput: rerouteInput, writeInput: writeInput)
            rerouteInput.finish()
            writeInput.finish()
            // A closed trip is never rerouted, even with states still waiting.
            if closeReason != nil { group.cancelAll() }
        }
    }

    private func ApplyTripUpdates(
        rerouteInput: AsyncStream<TripState>.Continuation,
        writeInput: AsyncStream<TripWrite>.Continuation
    ) async {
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
            // The alert is local: the chime goes out before a MapKit request can hold this update.
            let alert = ApplyMyAlert()
            AnnounceAlertAndNotice()
            await following.UpdateWayBack(in: state ?? newState)
            await RefreshGuidance()
            ApplyGuidance()
            AnnounceTurn()
            if let alert, alert != pendingAlert {
                pendingAlert = alert
                writeInput.yield(.alert(alert))
            }
            if let waypointIndex = CheckpointToPass() {
                writeInput.yield(.checkpoint(waypointIndex))
            }
            if let path = following.WayBackToShare(in: state ?? newState) {
                writeInput.yield(.wayBack(path))
            }
        }
    }

    /// Saves what the updates found, one at a time. A slow write holds no turn, banner or car position.
    private func SaveTripUpdates(_ writes: AsyncStream<TripWrite>) async {
        for await write in writes {
            switch write {
            case .alert(let alert):
                let saved = await SaveMyAlert(alert)
                if saved == false, pendingAlert == alert { pendingAlert = nil }
            case .checkpoint(let waypointIndex):
                if await PassCheckpoint(waypointIndex) == false { checkpointRetry = waypointIndex }
            case .wayBack(let path):
                await following.ShareWayBack(path)
            }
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

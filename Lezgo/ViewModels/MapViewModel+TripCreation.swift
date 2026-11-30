//
//  MapViewModel+TripCreation.swift
//  Lezgo
//
//  Created by Farrell Sudjatmiko on 30/10/26.
//

import Foundation

extension MapViewModel {
    /// Marks a new create as the owner of the loading state and the saved summary.
    private func NextCreateGeneration() -> UInt64 {
        createGeneration += 1
        return createGeneration
    }

    /// Starts `CreateTrip` on a tracked task. Back cancels that task through `CancelCreateTrip`, so a create that is
    /// still waiting on iCloud cannot finish on a screen the user left. Once the service answered, the trip and the
    /// seat exist: the session is kept and shown rather than silently thrown away (review r1-1).
    /// - Returns: The task, whose value is the committed session or `nil`. A newer create uses it to tell whether the
    ///   seat was already won while it waited (review r3-2).
    func StartCreateTrip(
        using service: (any TripService)? = nil,
        onCreated: ((TripSession) -> Void)? = nil
    ) -> Task<TripSession?, Never> {
        // A repeated Save while a create is in flight must not start a second task or bump the generation whose
        // defer owns the loading state (review r3-4).
        if let pending = createTask, pending.isCancelled == false { return pending }
        let generation = NextCreateGeneration()
        // Back keeps this handle until the task settles, so a Save again must not race it (review r2-2).
        let previous = createTask
        // Busy from the tap, including the wait for the old task to settle (review r3-4).
        isCreatingTrip = true
        let task: Task<TripSession?, Never> = Task { @MainActor [weak self] in
            guard let self else { return nil }
            defer {
                // Only the newest create owns the handle and the loading state; an older one must not clear them.
                if self.createGeneration == generation {
                    self.createTask = nil
                    self.isCreatingTrip = false
                }
            }
            do {
                // A task cancelled before its body started must not call the service at all (review r2-1).
                try Task.checkCancellation()
                if let previous, let committed = await previous.value {
                    // The earlier create committed a trip and took the seat. Its own task already showed that
                    // session; a second create on the same service would only fail with `alreadyInTrip` and lose it
                    // (review r3-2).
                    return committed
                }
                try Task.checkCancellation()
                let session = try await self.CreateTrip(using: service, generation: generation)
                onCreated?(session)
                return session
            } catch is CancellationError {
                // Cancelled before the service committed: nothing was saved, and cancellation is not a network error.
                return nil
            } catch {
                // CreateTrip already put the failure in errorMessage for the view to show.
                return nil
            }
        }
        createTask = task
        return task
    }

    /// Cancels an in-flight creation. Safe to call when no creation is running. The handle stays until the task
    /// settles, so a Save again waits for this one instead of racing it (review r2-2).
    func CancelCreateTrip() {
        createTask?.cancel()
    }

    /// Creates a trip in `LOBBY` with the current route plan, registers the current user as leader,
    /// saves the summary to active trip storage, and stores the session in `createdSession`.
    @discardableResult
    func CreateTrip(
        using service: (any TripService)? = nil,
        profile: ParticipantProfile? = nil,
        generation: UInt64? = nil
    ) async throws -> TripSession {
        // A create started by StartCreateTrip owns the loading state itself; only direct callers need this guard, so
        // a new generation is not blocked by a stale `true` left by a create that is still settling (review r3-4).
        if generation == nil {
            guard !isCreatingTrip else { throw TripServiceError.notAllowed }
        }
        guard let plan = MakeTripPlan(), plan.isValid else {
            errorMessage = String(localized: TripServiceError.notAllowed.message)
            throw TripServiceError.notAllowed
        }

        let myGeneration = generation ?? NextCreateGeneration()
        // Snapshot the metrics with the plan: Back can clear `routeLegs` while the name lookup or the save is in
        // flight, and a committed session must not lose its distance or duration (review r3-5).
        let plannedDistance = totalDistance
        let plannedDuration = totalDuration
        isCreatingTrip = true
        defer {
            // A create cancelled on Back must not turn off the loading state of a newer create (review r2-2).
            if createGeneration == myGeneration { isCreatingTrip = false }
        }

        let activeService = service ?? tripService
        do {
            // Do not commit a trip the person already left while the start point was being named (review r2-1).
            try Task.checkCancellation()
            let namedPlan = await NamingStartPoint(of: plan)
            // Back during the name lookup must not reach the service: the request can be cancelled across that suspend
            // and still be running here (review r3-1).
            try Task.checkCancellation()
            let session = try await activeService.CreateTrip(
                plan: namedPlan,
                profile: profile ?? profileStorage.LoadProfile()
            )
            let distanceStr = plannedDistance > 0 ? String(format: "%.1f km", plannedDistance / 1000) : nil
            let summary = ActiveTripSummary.From(
                session: session,
                distanceText: distanceStr,
                estimatedDuration: plannedDuration > 0 ? plannedDuration : nil
            )
            // The service commits the trip and the seat before answering. Keep that session even when a newer create
            // took over while this one waited: throwing it away leaves an invisible trip that blocks the next create
            // (review r3-2).
            activeTripStorage.SaveActiveTrip(summary)
            createdSession = session
            errorMessage = nil
            return session
        } catch let error as CancellationError {
            // Cancellation before the commit is expected on Back; it must not publish a false "No internet" notice.
            throw error
        } catch {
            let serviceError = TripServiceError(cloudKitError: error)
            errorMessage = String(localized: serviceError.message)
            throw error
        }
    }

    /// The plan with its start point named after the real place. "Current Location" only means something on the
    /// leader's own planner; in the Trip Room it would leave the members wondering where to go. A place the map has
    /// no name for must not stop the trip, so it gets a general name instead.
    private func NamingStartPoint(of plan: TripPlan) async -> TripPlan {
        guard let start = plan.waypoints.first, start.name == String(localized: .waypointCurrentLocation) else {
            return plan
        }
        let placeName = try? await streetNameService.StreetName(at: start.coordinate)
        var named = plan
        named.waypoints[0].name = placeName ?? String(localized: .waypointLeaderStart)
        return named
    }
}

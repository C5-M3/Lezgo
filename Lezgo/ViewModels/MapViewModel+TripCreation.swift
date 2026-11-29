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
    /// - Returns: The task, so callers can await it and tests can inspect its cancellation.
    func StartCreateTrip(
        using service: (any TripService)? = nil,
        onCreated: ((TripSession) -> Void)? = nil
    ) -> Task<Void, Never> {
        let generation = NextCreateGeneration()
        // Back keeps this handle until the task settles, so a Save again must not race it (review r2-2).
        let previous = createTask
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                // Only the newest create owns the handle; an older one must not clear a newer task's handle.
                if self.createGeneration == generation { self.createTask = nil }
            }
            do {
                // A task cancelled before its body started must not call the service at all (review r2-1).
                try Task.checkCancellation()
                if let previous { await previous.value }
                try Task.checkCancellation()
                let session = try await self.CreateTrip(using: service, generation: generation)
                guard self.createGeneration == generation else { return }
                onCreated?(session)
            } catch is CancellationError {
                // Cancelled before the service committed: nothing was saved, and cancellation is not a network error.
            } catch {
                // CreateTrip already put the failure in errorMessage for the view to show.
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
        guard !isCreatingTrip else {
            throw TripServiceError.notAllowed
        }
        guard let plan = MakeTripPlan(), plan.isValid else {
            errorMessage = String(localized: TripServiceError.notAllowed.message)
            throw TripServiceError.notAllowed
        }

        let myGeneration = generation ?? NextCreateGeneration()
        isCreatingTrip = true
        defer {
            // A create cancelled on Back must not turn off the loading state of a newer create (review r2-2).
            if createGeneration == myGeneration { isCreatingTrip = false }
        }

        let activeService = service ?? tripService
        do {
            // Do not commit a trip the person already left while the start point was being named (review r2-1).
            try Task.checkCancellation()
            let session = try await activeService.CreateTrip(
                plan: await NamingStartPoint(of: plan),
                profile: profile ?? profileStorage.LoadProfile()
            )
            guard createGeneration == myGeneration else {
                // A newer create took over while this one waited on the service: its session must win (review r2-2).
                throw CancellationError()
            }
            let distanceStr = totalDistance > 0 ? String(format: "%.1f km", totalDistance / 1000) : nil
            let summary = ActiveTripSummary.From(
                session: session,
                distanceText: distanceStr,
                estimatedDuration: totalDuration > 0 ? totalDuration : nil
            )
            // The service can answer after Back cancelled the task. The trip and the seat are already committed by
            // then, so keep the session: dropping it would leave an invisible trip that blocks the next create.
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

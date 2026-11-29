//
//  LiveTripService+Run.swift
//  Lezgo
//

import Foundation

extension LiveTripService {
    /// Runs one operation and turns any CloudKit or network error into a `TripServiceError`.
    func Run<Result>(_ work: () async throws -> Result) async throws -> Result {
        do {
            return try await work()
        } catch {
            // A cancelled task must not turn into "No internet" at the caller (review r2-4).
            if Task.isCancelled { throw CancellationError() }
            throw TripServiceError(cloudKitError: error)
        }
    }
}

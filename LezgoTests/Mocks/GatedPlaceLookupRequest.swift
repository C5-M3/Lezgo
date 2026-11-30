//
//  GatedPlaceLookupRequest.swift
//  LezgoTests
//

import Foundation
import MapKit
@testable import Lezgo

/// A lookup that never answers on its own, so a test can cancel it while it is in flight. Like MapKit, it throws on
/// cancellation, and a test can check that `Cancel()` arrived.
final class GatedPlaceLookupRequest: PlaceLookupRequest, @unchecked Sendable {
    private let lock = NSLock()
    private var answer: CheckedContinuation<[MKMapItem], Error>?
    private var startedWaiter: CheckedContinuation<Void, Never>?
    private var hasStarted = false
    private var cancelCount = 0

    var started: Bool { lock.withLock { hasStarted } }
    var isCancelled: Bool { lock.withLock { cancelCount > 0 } }

    /// Returns once the service is really awaiting this request, past any debounce.
    func WaitUntilStarted() async {
        await withCheckedContinuation { continuation in
            lock.withLock {
                if hasStarted {
                    continuation.resume()
                } else {
                    startedWaiter = continuation
                }
            }
        }
    }

    func MapItems() async throws -> [MKMapItem] {
        try await withCheckedThrowingContinuation { continuation in
            lock.withLock {
                hasStarted = true
                let waiter = startedWaiter
                startedWaiter = nil
                waiter?.resume()
                if cancelCount > 0 {
                    continuation.resume(throwing: CancellationError())
                } else {
                    answer = continuation
                }
            }
        }
    }

    func Cancel() {
        lock.withLock {
            cancelCount += 1
            let pending = answer
            answer = nil
            pending?.resume(throwing: CancellationError())
        }
    }
}

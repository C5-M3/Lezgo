//
//  CreateTripGate.swift
//  LezgoTests
//

import Foundation

/// Holds `CreateTrip` at the service boundary until the test lets it finish, so Back can cancel while it is in
/// flight. Unlike a sleep, it never depends on timing.
final class CreateTripGate: @unchecked Sendable {
    private let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation
    private let enteredStream: AsyncStream<Void>
    private let enteredContinuation: AsyncStream<Void>.Continuation
    private var isOpen = false
    private var isEntered = false

    init() {
        (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        (enteredStream, enteredContinuation) = AsyncStream.makeStream(of: Void.self)
    }

    /// Waits until the task actually reached the gate; a single `yield` proves no such thing (review r2-5).
    func entered() async {
        guard !isEntered else { return }
        for await _ in enteredStream { return }
    }

    func wait() async {
        MarkEntered()
        guard !isOpen else { return }
        for await _ in stream { return }
    }

    func open() {
        isOpen = true
        continuation.yield()
        continuation.finish()
    }

    private func MarkEntered() {
        guard !isEntered else { return }
        isEntered = true
        enteredContinuation.yield()
        enteredContinuation.finish()
    }
}

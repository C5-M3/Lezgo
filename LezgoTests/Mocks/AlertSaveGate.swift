//
//  AlertSaveGate.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 30/11/26.
//

import Foundation

/// Holds `MockTripService.SetAlert` at a continuation, so a test can look at the map while the save is on its way.
@MainActor
final class AlertSaveGate {
    private var isHeld = true
    private var didStart = false
    private var release: CheckedContinuation<Void, Never>?
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// Waits at the gate; returns at once after `Release()`.
    func Hold() async {
        didStart = true
        let waiters = self.waiters
        self.waiters = []
        waiters.forEach { $0.resume() }
        guard isHeld else { return }
        await withCheckedContinuation { release = $0 }
    }

    /// Waits until `Hold()` has been reached, without a fixed delay.
    func WaitForSave() async {
        guard didStart == false else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Lets the held save, and every later one, return.
    func Release() {
        isHeld = false
        release?.resume()
        release = nil
    }
}

//
//  SiriLog.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 13/11/26.
//

import Foundation
import os

/// What the Siri intents did, for the device log (US-08). Siri on a real phone only says "Done", so this is the way
/// to see whether an intent ran and how it ended: filter Console on the category "Siri".
enum SiriLog {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Lezgo", category: "Siri")

    /// Fixed step markers are safe to log: they never contain a room code or other user data.
    enum Step: String, CaseIterable {
        case joinHeard = "Join a trip: heard a room code"
        case joinInvalid = "Join a trip: not a 6-digit code, asking again"
        case joinRefused = "Join a trip: refused, a trip is already on this phone"
        case joinSucceeded = "Join a trip: joined a room, handing over to Home"
        case openBlocked = "Siri: cannot open Lezgo now, Home takes over when it opens"
    }

    /// One line in the device log. Step markers are fixed text with no room codes, so they stay readable.
    static func Note(_ step: Step) {
        logger.info("\(step.rawValue, privacy: .public)")
    }

    /// Dynamic text is redacted by default: an error or spoken value can carry a room code.
    static func Note(_ message: String) {
        logger.info("\(message)")
    }
}

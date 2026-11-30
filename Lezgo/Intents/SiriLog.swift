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
    /// How a note's text reaches Console. Part of every entry, so a regression to `.public` is observable.
    enum Privacy: Equatable {
        case `public`
        case `private`
    }

    /// What the sink receives for one note: the text and the privacy it is logged with.
    struct Entry: Equatable {
        let text: String
        let privacy: Privacy
    }

    /// Fixed step markers have no raw value, so no module code can build one from a spoken room code.
    enum Step: CaseIterable {
        case joinHeard
        case joinInvalid
        case joinRefused
        case joinSucceeded
        case openBlocked

        /// The exact marker written to the log. Kept in one switch so the strings cannot drift from the cases.
        var text: String {
            switch self {
            case .joinHeard: "Join a trip: heard a room code"
            case .joinInvalid: "Join a trip: not a 6-digit code, asking again"
            case .joinRefused: "Join a trip: refused, a trip is already on this phone"
            case .joinSucceeded: "Join a trip: joined a room, handing over to Home"
            case .openBlocked: "Siri: cannot open Lezgo now, Home takes over when it opens"
            }
        }
    }

    /// How a fixed step marker reaches Console. Kept in a pure helper that the tests assert, so changing it to
    /// `.private` (or `.public` in `DynamicPrivacy(for:)`) fails a test even when the sink is replaced.
    static func StepPrivacy(for step: Step) -> Privacy {
        .public
    }

    /// How dynamic text reaches Console. An error or spoken value can carry a room code, so this branch is the one
    /// that must never become `.public`. Both the note and the tests call this helper.
    static func DynamicPrivacy(for message: String) -> Privacy {
        .private
    }

    /// The privacy the production sink applies to an entry. The sink goes through this instead of reading
    /// `entry.privacy` directly, so the tests can assert the exact decision production uses.
    static func SinkPrivacy(for entry: Entry) -> Privacy {
        switch entry.privacy {
        case .public: return .public
        case .private: return .private
        }
    }

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Lezgo", category: "Siri")

    /// The only place that writes to the device log. Production uses the OS logger; tests replace the sink to record
    /// the exact privacy each note was sent with. `privacy:` must be a compile-time literal, so it cannot come from a
    /// helper; the two literals are pinned by `SiriLogTests.ProductionSinkInterpolationsKeepTheirPrivacyLiterals`.
    static var sink: (Entry) -> Void = { entry in
        switch SinkPrivacy(for: entry) {
        case .public: logger.info("\(entry.text, privacy: .public)")
        case .private: logger.info("\(entry.text)")
        }
    }

    /// One line in the device log. Step markers are fixed text with no room codes, so they stay readable.
    static func Note(_ step: Step) {
        Emit(Entry(text: step.text, privacy: StepPrivacy(for: step)))
    }

    /// Dynamic text is redacted: an error or spoken value can carry a room code.
    static func Note(_ message: String) {
        Emit(Entry(text: message, privacy: DynamicPrivacy(for: message)))
    }

    private static func Emit(_ entry: Entry) {
        sink(entry)
    }
}

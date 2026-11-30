//
//  SiriLogTests.swift
//  LezgoTests
//
//  Created by oky Faishal on 30/11/26.
//

import Foundation
import Testing
@testable import Lezgo

/// The Siri "Join a trip" log must not write the 6-digit room code into the device log (CAR-03, #405).
@Suite(.serialized)
@MainActor
struct SiriLogTests {
    /// An exact list, not a digit regex: spoken codes ("245 245", "two four five ...") must fail the test too.
    @Test func StepMarkersMatchTheExactList() {
        let expected: Set<String> = [
            "Join a trip: heard a room code",
            "Join a trip: not a 6-digit code, asking again",
            "Join a trip: refused, a trip is already on this phone",
            "Join a trip: joined a room, handing over to Home",
            "Siri: cannot open Lezgo now, Home takes over when it opens"
        ]
        #expect(Set(SiriLog.Step.allCases.map(\.text)) == expected)
    }

    /// Dynamic notes must reach the sink as `.private`: the test sees the privacy the logger is given, not a
    /// hand-written copy of it, so changing `Note(String)` to `.public` fails this test.
    @Test func DynamicNotesAlwaysSendPrivatePrivacy() {
        let codeLikeText = [
            "245 245",
            "two four five two four five",
            "Join a trip: failed with 066335"
        ]
        var entries: [SiriLog.Entry] = []
        let originalSink = SiriLog.sink
        SiriLog.sink = { entries.append($0) }
        defer { SiriLog.sink = originalSink }

        for text in codeLikeText {
            SiriLog.Note(text)
        }
        SiriLog.Note(.joinHeard)

        #expect(entries.map(\.privacy) == [.private, .private, .private, .public])
        // The production sink asks the same helper, so its privacy decision is asserted here too.
        #expect(entries.map { SiriLog.SinkPrivacy(for: $0) } == [.private, .private, .private, .public])

        // What Console would show: private entries never hand their text to a test-visible string.
        let visibleLines = entries.map { $0.privacy == .private ? "<private>" : $0.text }
        #expect(visibleLines == ["<private>", "<private>", "<private>", SiriLog.Step.joinHeard.text])
        for text in codeLikeText {
            #expect(visibleLines.contains(text) == false)
        }
    }

    /// The privacy decisions are pure helpers shared with the production `Note` methods, so flipping either case to
    /// `.public` fails here even if a test replaces the sink.
    @Test func PrivacyMappingProtectsDynamicNotesButKeepsStepsReadable() {
        #expect(SiriLog.StepPrivacy(for: SiriLog.Step.joinHeard) == .public)
        #expect(SiriLog.DynamicPrivacy(for: "245 245") == .private)
        #expect(SiriLog.DynamicPrivacy(for: "two four five two four five") == .private)
        #expect(SiriLog.DynamicPrivacy(for: "Join a trip: failed with 066335") == .private)
    }

    /// A unit test cannot capture what the OS logger writes to the device log, `OSLogPrivacy` has no equality
    /// conformance, and the compiler requires `privacy:` to be a literal static member (a helper value is rejected).
    /// Reading the production source is therefore the deterministic mutation check for those two literals: changing
    /// either interpolation to `.public` fails this test.
    @Test func ProductionSinkInterpolationsKeepTheirPrivacyLiterals() throws {
        let sourceFile = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Lezgo/Intents/SiriLog.swift")
        let source = try String(contentsOf: sourceFile, encoding: .utf8)

        #expect(source.contains(#"case .public: logger.info("\(entry.text, privacy: .public)")"#))
        #expect(source.contains(#"case .private: logger.info("\(entry.text)")"#))
    }
}

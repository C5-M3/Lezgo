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

        // What Console would show: private entries never hand their text to a test-visible string.
        let visibleLines = entries.map { $0.privacy == .private ? "<private>" : $0.text }
        #expect(visibleLines == ["<private>", "<private>", "<private>", SiriLog.Step.joinHeard.text])
        for text in codeLikeText {
            #expect(visibleLines.contains(text) == false)
        }
    }
}

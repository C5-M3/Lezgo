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
        #expect(Set(SiriLog.Step.allCases.map(\.rawValue)) == expected)
    }

    /// Dynamic notes are the ones that previously leaked: exercise the real overload and check what Console shows.
    @Test func DynamicNotesRedactCodeLikeText() {
        var consoleLines: [String] = []
        SiriLog.consoleText = { consoleLines.append($0) }
        defer { SiriLog.consoleText = nil }

        SiriLog.Note("245 245")
        SiriLog.Note("two four five two four five")
        SiriLog.Note("Join a trip: failed with 066335")
        SiriLog.Note(.joinHeard)

        #expect(consoleLines == ["<private>", "<private>", "<private>", SiriLog.Step.joinHeard.rawValue])
    }
}

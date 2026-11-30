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
struct SiriLogTests {
    @Test func JoinStepsNeverIncludeARoomCode() {
        for step in SiriLog.Step.allCases {
            #expect(step.rawValue.range(of: #"\d{6}"#, options: .regularExpression) == nil)
        }
        #expect(SiriLog.Step.joinHeard.rawValue == "Join a trip: heard a room code")
    }
}

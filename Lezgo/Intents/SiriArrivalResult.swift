//
//  SiriArrivalResult.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 30/11/26.
//

import Foundation

/// What "I've Arrived" by voice did (`specs/UserStories.md` → US-08): what Siri says, and whether the save really
/// happened, so the card never shows this car as arrived after a failed or busy save.
struct SiriArrivalResult: Equatable {
    let sentence: String
    let wasSaved: Bool
}

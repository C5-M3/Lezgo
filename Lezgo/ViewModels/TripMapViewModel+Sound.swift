//
//  TripMapViewModel+Sound.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 09/11/26.
//

import Foundation

// Voice guidance and alert sounds (`specs/UserStories.md` → US-06, "Sound", ADR 0024).
extension TripMapViewModel {
    /// Says a new alert or notice now, without repeating the turn card, which still shows the old turn.
    func AnnounceAlertAndNotice() {
        guard closeReason == nil else {
            sound.Stop()
            return
        }
        sound.UpdateAlertAndNotice(banner: alertBanner, notice: noticeBanner)
    }

    /// Says the next turn after this update's guidance and way back are ready.
    func AnnounceTurn() {
        guard closeReason == nil else {
            sound.Stop()
            return
        }
        sound.UpdateTurn(guidance)
    }
}

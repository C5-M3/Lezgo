//
//  TripRoomStartAction.swift
//  Lezgo
//
//  Created by Oky Faishal on 26/10/26.
//

import SwiftUI

/// "Start Trip" for the leader, "Waiting for others ..." for a member, "Starting Trip..." once it starts, and no
/// action while the room is being left: a leave must not show the start's copy or button (ROOM-02, ROOM-07).
struct TripRoomStartAction: View {
    let viewModel: TripRoomViewModel
    let startAction: TripRoomViewModel.StartAction
    let onStartTrip: () -> Void

    var body: some View {
        switch startAction {
        case .leaving:
            EmptyView()
        case .startingTrip:
            HStack(spacing: 12) {
                ProgressView()
                Text("Starting Trip...")
            }
            .font(.headline)
            .foregroundStyle(Color(.tripCardSubtext))
            .frame(maxWidth: .infinity, minHeight: 56)
        case .startTrip:
            Button("Start Trip", action: onStartTrip)
                .lezgoGlassButton(.main)
                .disabled(!viewModel.canStartTrip)
        case .waitingForOthers:
            Text("Waiting for others ...")
                .font(.headline)
                .foregroundStyle(Color(.tripCardSubtext))
                .frame(maxWidth: .infinity, minHeight: 56)
                .lezgoSurface(.level1, radius: LezgoRadius.card)
        }
    }
}

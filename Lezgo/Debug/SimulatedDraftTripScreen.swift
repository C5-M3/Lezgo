//
//  SimulatedDraftTripScreen.swift
//  Lezgo
//
//  Created by Rizal Pratama on 27/10/26.
//

#if DEBUG
import SwiftUI

/// The Draft Trip prompt screen for debug and preview flows (US-03).
/// Pass `-DraftTripShowError` with `-DebugScreen draftTrip` to open it with the leave error dialog already showing.
struct SimulatedDraftTripScreen: View {
    static let showErrorArgument = "-DraftTripShowError"

    let isLeader: Bool
    let showsLeaveError: Bool
    @State private var hasReturnedHome = false

    init(isLeader: Bool, showsLeaveError: Bool? = nil) {
        self.isLeader = isLeader
        self.showsLeaveError = showsLeaveError
            ?? ProcessInfo.processInfo.arguments.contains(Self.showErrorArgument)
    }

    var body: some View {
        if hasReturnedHome {
            HomeView()
        } else {
            DraftTripView(
                viewModel: showsLeaveError ? .sampleWithLeaveError : (isLeader ? .sampleLeader : .sample),
                onContinueTrip: {},
                onNewTrip: {
                    withAnimation {
                        hasReturnedHome = true
                    }
                },
                onTripEnded: {
                    withAnimation {
                        hasReturnedHome = true
                    }
                }
            )
        }
    }
}

extension DraftTripView {
    static func Simulated(isLeader: Bool = false, showsLeaveError: Bool? = nil) -> some View {
        SimulatedDraftTripScreen(isLeader: isLeader, showsLeaveError: showsLeaveError)
    }
}

#Preview("Member Draft Trip") {
    DraftTripView.Simulated(isLeader: false)
}

#Preview("Leader Draft Trip") {
    DraftTripView.Simulated(isLeader: true)
}

#Preview("Leave error, Accessibility XXXL") {
    DraftTripView.Simulated(showsLeaveError: true)
        .dynamicTypeSize(.accessibility5)
}
#endif

//
//  SimulatedDraftTripScreen.swift
//  Lezgo
//
//  Created by Rizal Pratama on 27/10/26.
//

#if DEBUG
import SwiftUI

/// The Draft Trip prompt screen for debug and preview flows (US-03).
/// Pass `-DraftTripShowError` with `-DebugScreen draftTrip` to open it with the leave error dialog already showing,
/// or `-DraftTripShowEnded` to open it with the live-end notice already showing.
struct SimulatedDraftTripScreen: View {
    static let showErrorArgument = "-DraftTripShowError"
    static let showEndedArgument = "-DraftTripShowEnded"

    let isLeader: Bool
    let showsLeaveError: Bool
    let showsEndedNotice: Bool
    @State private var hasReturnedHome = false

    init(isLeader: Bool, showsLeaveError: Bool? = nil, showsEndedNotice: Bool? = nil) {
        self.isLeader = isLeader
        self.showsLeaveError = showsLeaveError
            ?? ProcessInfo.processInfo.arguments.contains(Self.showErrorArgument)
        self.showsEndedNotice = showsEndedNotice
            ?? ProcessInfo.processInfo.arguments.contains(Self.showEndedArgument)
    }

    var body: some View {
        if hasReturnedHome {
            HomeView()
        } else {
            let viewModel: DraftTripViewModel = showsEndedNotice
                ? .sampleWithEndedNotice
                : (showsLeaveError ? .sampleWithLeaveError : (isLeader ? .sampleLeader : .sample))
            DraftTripView(
                viewModel: viewModel,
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
    static func Simulated(
        isLeader: Bool = false,
        showsLeaveError: Bool? = nil,
        showsEndedNotice: Bool? = nil
    ) -> some View {
        SimulatedDraftTripScreen(
            isLeader: isLeader,
            showsLeaveError: showsLeaveError,
            showsEndedNotice: showsEndedNotice
        )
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

#Preview("Trip ended, Accessibility XXXL") {
    DraftTripView.Simulated(showsEndedNotice: true)
        .dynamicTypeSize(.accessibility5)
}

// DraftTripView is dark by design; these exercise the shared dialog's own light and dark appearances.
#Preview("Trip ended dialog, light") {
    ConfirmDialog(
        title: Text(verbatim: "Your last trip has ended."),
        cancelTitle: nil,
        confirmTitle: .tripRoomOK,
        onConfirm: {}
    )
    .preferredColorScheme(.light)
}

#Preview("Trip ended dialog, dark") {
    ConfirmDialog(
        title: Text(verbatim: "Your last trip has ended."),
        cancelTitle: nil,
        confirmTitle: .tripRoomOK,
        onConfirm: {}
    )
    .preferredColorScheme(.dark)
}
#endif

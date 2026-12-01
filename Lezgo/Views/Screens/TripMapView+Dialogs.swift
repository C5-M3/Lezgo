//
//  TripMapView+Dialogs.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 26/10/26.
//

import SwiftUI

extension TripMapView {
    /// The questions and messages about leaving the trip and "I've Arrived".
    struct DialogLayer: View {
        let viewModel: TripMapViewModel
        /// Goes back to Home once someone else ended the trip or removed this member.
        let close: () -> Void

        var body: some View {
            // A fade only: the dialog's card brings its own small pop as it arrives.
            ZStack { Dialog().transition(.opacity) }
                .animation(.lezgoFade, value: Shown())
        }

        /// Which dialogs could show, so changing from one dialog to the next fades between them.
        private func Shown() -> [Bool] {
            [
                viewModel.leaveConfirmation != nil, viewModel.manualArrival.confirmation != nil,
                viewModel.manualArrival.errorMessage != nil, viewModel.leaveErrorMessage != nil,
                viewModel.closedElsewhereMessage != nil
            ]
        }

        @ViewBuilder
        private func Dialog() -> some View {
            if let confirmation = viewModel.leaveConfirmation {
                let isEndTrip = confirmation != .exitTrip
                ConfirmDialog(
                    title: Text(isEndTrip ? .tripMapEndTripQuestion : .tripMapExitTripQuestion),
                    message: Message(of: confirmation),
                    cancelTitle: .tripMapCancel,
                    confirmTitle: .tripMapConfirm,
                    isDestructive: isEndTrip,
                    isConfirmDisabled: viewModel.isLeaving,
                    onCancel: viewModel.CancelLeave,
                    onConfirm: { Task { await viewModel.ConfirmLeave(confirmation) } }
                )
            } else if let confirmation = viewModel.manualArrival.confirmation {
                ArrivalQuestion(manualArrival: viewModel.manualArrival, confirmation: confirmation)
            } else if let error = viewModel.manualArrival.errorMessage {
                Message(Text(verbatim: error), onOK: viewModel.manualArrival.DismissError)
            } else if let error = viewModel.leaveErrorMessage {
                Message(Text(verbatim: error), onOK: viewModel.DismissLeaveError)
            } else if let message = viewModel.closedElsewhereMessage {
                Message(Text(message), onOK: close)
            }
        }

        /// A message with only "OK".
        private func Message(_ title: Text, onOK: @escaping () -> Void) -> some View {
            ConfirmDialog(title: title, cancelTitle: nil, confirmTitle: .tripMapOK, onConfirm: onOK)
        }

        private func Message(of confirmation: TripMapViewModel.LeaveConfirmation) -> Text? {
            switch confirmation {
            case .exitTrip: Text(.tripMapExitTripMessage)
            case .endTrip(everyoneHasArrived: false): Text(.tripMapEndTripNotEveryoneMessage)
            case .endTrip: nil
            }
        }
    }

    /// "Arrived at Tunjungan Plaza?" · "You are 200 m from the destination point. Are you sure you have arrived?"
    struct ArrivalQuestion: View {
        let manualArrival: TripMapManualArrival
        let confirmation: TripMapManualArrival.Confirmation

        var body: some View {
            // Always in metres, as the destination's point is at most 1 km away. A no-break space keeps "200 m" on
            // one line at large text sizes.
            let distance = confirmation.distance.formatted(.measurement(width: .abbreviated, usage: .asProvided))
                .replacing(" ", with: "\u{00A0}")
            ConfirmDialog(
                title: Text(.tripMapArrivedQuestion(confirmation.destinationName)),
                message: Text(.tripMapArrivedMessage(distance)),
                cancelTitle: .tripMapCancel, confirmTitle: .tripMapIveArrived,
                isConfirmDisabled: manualArrival.isSaving, onCancel: manualArrival.Cancel,
                onConfirm: { Task { _ = await manualArrival.Confirm(confirmation) } }
            )
        }
    }
}

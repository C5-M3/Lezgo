//
//  HomeView+Prompts.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 31/10/26.
//

import SwiftUI

extension HomeView {
    /// What Home tells on top of everything: why a saved trip could not be opened. Its own file, so `HomeView.swift`
    /// stays under SwiftLint's 400-line limit.
    struct Prompts: ViewModifier {
        let viewModel: HomeViewModel
        /// Takes the trip over after the person said yes to "Continue here?".
        let onConfirmContinue: () -> Void

        func body(content: Content) -> some View {
            content
                .confirmDialog(
                    isPresented: Binding(
                        get: { viewModel.draftTripErrorMessage != nil },
                        set: { if $0 == false { viewModel.DismissDraftTripError() } }
                    ),
                    title: Text(verbatim: viewModel.draftTripErrorMessage ?? ""),
                    cancelTitle: nil,
                    confirmTitle: "OK",
                    onConfirm: viewModel.DismissDraftTripError
                )
                .confirmDialog(
                    isPresented: Binding(
                        get: { viewModel.isConfirmingContinue },
                        set: { viewModel.isConfirmingContinue = $0 }
                    ),
                    title: Text(.homeContinueHereQuestion),
                    message: Text(.homeContinueHereMessage),
                    cancelTitle: .tripRoomCancel,
                    confirmTitle: .homeContinueHere,
                    onConfirm: onConfirmContinue
                )
                .confirmDialog(
                    isPresented: Binding(
                        get: { viewModel.lastTripEndedNotice != nil },
                        set: { if $0 == false { viewModel.DismissLastTripEndedNotice() } }
                    ),
                    title: Text(verbatim: viewModel.lastTripEndedNotice ?? ""),
                    cancelTitle: nil,
                    confirmTitle: .tripRoomOK,
                    onConfirm: viewModel.DismissLastTripEndedNotice
                )
        }
    }
}

#if DEBUG
#Preview("Last trip ended") {
    Color.black
        .modifier(
            HomeView.Prompts(
                viewModel: {
                    let viewModel = HomeViewModel(
                        mapService: MapService(),
                        searchService: LocationSearchService()
                    )
                    viewModel.lastTripEndedNotice = "Your last trip has ended."
                    return viewModel
                }(),
                onConfirmContinue: {}
            )
        )
}

#Preview("Last trip ended, Accessibility XXXL") {
    Color.black
        .modifier(
            HomeView.Prompts(
                viewModel: {
                    let viewModel = HomeViewModel(
                        mapService: MapService(),
                        searchService: LocationSearchService()
                    )
                    viewModel.lastTripEndedNotice = "Your last trip has ended."
                    return viewModel
                }(),
                onConfirmContinue: {}
            )
        )
        .dynamicTypeSize(.accessibility5)
}
#endif

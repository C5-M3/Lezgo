//
//  SimulatedHomeEndedNoticeScreen.swift
//  Lezgo
//
//  Created by Oky Faishal on 29/11/26.
//

#if DEBUG
import SwiftUI

/// Home after this account's last trip ended (ADR 0031): refresh clears the saved card and raises the ended dialog
/// on Home (US-03). Storage is in memory, so the trip saved on the phone is untouched.
struct SimulatedHomeEndedNoticeScreen: View {
    @State private var service = InMemoryTripService(
        store: InMemoryTripStore(trips: []),
        userRecordID: SampleTrip.UserRecordID(of: SampleTrip.agusID)
    )
    @State private var viewModel: HomeViewModel?

    var body: some View {
        ZStack {
            if let viewModel {
                HomeView(viewModel: viewModel)
                    .environment(\.tripService, service)
            }
        }
        .task {
            // The card was saved while the trip was open; iCloud now says there is no live trip for this account.
            var summary = ActiveTripSummary.From(
                session: TripSession(
                    myParticipantID: SampleTrip.agusID,
                    state: SampleTrip.State(status: .ended)
                )
            )
            summary.accountID = try? await service.AccountID()
            viewModel = HomeViewModel(
                mapService: MapService(),
                searchService: LocationSearchService(),
                activeTripStorage: SimulatedActiveTripStorage(summary: summary)
            )
        }
    }
}

#Preview {
    SimulatedHomeEndedNoticeScreen()
}
#endif

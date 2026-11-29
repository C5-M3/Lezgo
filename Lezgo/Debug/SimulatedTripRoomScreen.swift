//
//  SimulatedTripRoomScreen.swift
//  Lezgo
//
//  Created by Oky Faishal on 28/10/26.
//

#if DEBUG
import SwiftUI

/// The Trip Room lobby on the sample trip, for `DebugScreen`.
struct SimulatedTripRoomScreen: View {
    /// A launch argument that overrides how long the simulated leader waits before ending the trip, in seconds. The
    /// delay is configurable and UI tests intentionally pass a longer one so a sheet or cover can open first (the
    /// critical dialog must be answerable above it, ROOM-01).
    static let leaderEndsTripDelayArgument = "-LeaderEndsTripDelay"
    /// Holds this phone's own End/Exit in flight, so UI tests can check the room before it closes (ROOM-02).
    static let leaveDelayArgument = "-LeaveDelay"
    /// Renders the room at the largest text size so UI tests can measure its layout without changing the simulator
    /// (#437). Without it the room is pinned to `large`, so a test never inherits the simulator's text setting.
    static let accessibility5Argument = "-ForceAccessibility5"

    let myParticipantID: UUID
    let leaderEndsTrip: Bool
    private let leaderEndsTripDelay: TimeInterval
    private let leaveDelay: Duration?
    @State private var tripService: InMemoryTripService
    @State private var isShowingMap = false
    @State private var isRoomClosed = false

    /// - Parameters:
    ///   - failure: when set, every save fails with this error, to check the error alerts.
    ///   - leaderEndsTrip: when `true`, the leader exits the room on another phone after a configurable delay. Pass
    ///     `-LeaderEndsTripDelay <seconds>` to change it. UI tests intentionally pass a longer delay so a sheet or
    ///     cover can open before the critical dialog appears.
    init(
        myParticipantID: UUID,
        failure: TripServiceError? = nil,
        leaderEndsTrip: Bool = false,
        leaderEndsTripDelay: TimeInterval? = nil
    ) {
        self.myParticipantID = myParticipantID
        self.leaderEndsTrip = leaderEndsTrip
        self.leaderEndsTripDelay = leaderEndsTripDelay
            ?? Self.ConfiguredSeconds(for: Self.leaderEndsTripDelayArgument) ?? 1
        self.leaveDelay = Self.ConfiguredSeconds(for: Self.leaveDelayArgument).map { .seconds($0) }
        let service = SampleTrip.Service(status: .lobby, me: myParticipantID)
        service.simulatedFailure = failure
        service.leaveDelay = self.leaveDelay
        _tripService = State(initialValue: service)
    }

    var body: some View {
        Group {
            if isRoomClosed {
                HomeView()
                    .environment(\.tripService, tripService)
            } else {
                TripRoomView(
                    tripID: SampleTrip.tripID,
                    myParticipantID: myParticipantID,
                    activeTripStorage: SimulatedActiveTripStorage(),
                    onTripStarted: { isShowingMap = true },
                    onRoomDismiss: { isRoomClosed = true }
                )
                .environment(\.tripService, tripService)
                .dynamicTypeSize(
                    ProcessInfo.processInfo.arguments.contains(Self.accessibility5Argument) ? .accessibility5 : .large
                )
                .task { await EndTripAsLeader() }
                .fullScreenCover(isPresented: $isShowingMap) {
                    TripMapView(
                        viewModel: TripMapViewModel(
                            tripID: SampleTrip.tripID,
                            myParticipantID: myParticipantID,
                            tripService: tripService,
                            navigator: SimulatedTripMapNavigator(),
                            streetNameService: LiveStreetNameService(),
                            showsStartIntro: true
                        ),
                        onClose: { isShowingMap = false },
                        onReturnToTripRoom: { _ in isShowingMap = false }
                    )
                }
            }
        }
    }

    private static func ConfiguredSeconds(for argument: String) -> TimeInterval? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: argument),
              index + 1 < arguments.count,
              let seconds = TimeInterval(arguments[index + 1]), seconds >= 0 else { return nil }
        return seconds
    }

    private func EndTripAsLeader() async {
        guard leaderEndsTrip else { return }
        // Wait so the room, and in UI tests a sheet or cover, is on screen before the leader leaves. The delay comes
        // from the launch argument and is intentionally longer in UI tests than the default second.
        try? await Task.sleep(for: .seconds(leaderEndsTripDelay))
        try? await tripService.EndTrip(tripID: SampleTrip.tripID, by: SampleTrip.agusID)
    }
}

#Preview("Leader") {
    SimulatedTripRoomScreen(myParticipantID: SampleTrip.agusID)
}

#Preview("Member") {
    SimulatedTripRoomScreen(myParticipantID: SampleTrip.budiID)
}

#Preview("Leader ends the trip") {
    SimulatedTripRoomScreen(myParticipantID: SampleTrip.budiID, leaderEndsTrip: true)
}

#Preview("Leader offline") {
    SimulatedTripRoomScreen(myParticipantID: SampleTrip.agusID, failure: .noNetwork)
}
#endif

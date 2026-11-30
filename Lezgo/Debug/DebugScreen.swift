//
//  DebugScreen.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 26/10/26.
//

#if DEBUG
import SwiftUI

/// Opens one screen straight away with simulated data, so you can check your screen in the simulator before the
/// screens that lead to it are finished.
///
/// ## Why this exists
///
/// Each developer builds their own screen (AGENTS.md, "Who owns which screen"), and the screens are joined later.
/// Until then, the screen you are building may not be reachable from Home. Do not comment out `ContentView()` in
/// `LezgoApp` to reach it: the change is easy to commit by mistake, AGENTS.md forbids commented-out code, and every
/// developer would edit the same line. Instead, `LezgoApp` asks this enum which screen to open when the app is
/// launched with the argument `-DebugScreen <name>`. Without the argument, the app starts normally.
///
/// Everything here is inside `#if DEBUG`, so release builds (Xcode Cloud, TestFlight, App Store) do not contain it.
///
/// ## How to open a screen
///
/// 1. In Xcode, open Product > Scheme > Edit Scheme…, and click **Duplicate Scheme** at the bottom.
///    Name the copy, for example `Lezgo Debug Screen`, and **untick "Shared"** so the copy stays on your Mac
///    (unshared schemes live in `xcuserdata`, which Git ignores). Never add the argument to the shared `Lezgo`
///    scheme: that file is in Git and is used by everyone and by Xcode Cloud.
/// 2. In the copy, open Run > Arguments > Arguments Passed On Launch, and add `-DebugScreen tripMapLeader`
///    (any name from the list below).
/// 3. Run the copy. To open another screen, change the argument. To start the app normally, untick it or run the
///    shared `Lezgo` scheme.
///
/// From the command line, with the app already installed on a booted simulator:
/// `xcrun simctl launch booted <bundle identifier> -DebugScreen tripMapMember`
///
/// ## Screens you can open
///
/// | Name | Screen | Owner |
/// | --- | --- | --- |
/// | `draftTrip` | Draft Road Trip screen for a member | R |
/// | `draftTripLeader` | Draft Road Trip screen for the leader | R |
/// | `setRoute` | Set Route with no stops, opening the destination search | F |
/// | `setRouteWithStop` | Set Route with a stop saved, so the Add Stop row is shown | F |
/// | `tripRoomLeader` | Trip Room lobby on the leader's phone (Agus) | O |
/// | `tripRoomMember` | Trip Room lobby on a member's phone (Budi) | O |
/// | `tripRoomMemberLeaderEndsTrip` | Member's Trip Room (Budi) where the leader exits after 1 second | O |
/// | `tripRoomLeaderOffline` | Trip Room lobby on the leader's phone where every save fails with no network | O |
/// | `tripMapLeader` | Trip Started map on the leader's phone (Agus), with a simulated drive | N |
/// | `tripMapLeaderCarPlay` | The On the Go list on the leader's phone (Agus) while CarPlay is connected | O |
/// | `tripMapMemberCarPlay` | The On the Go list on a member's phone (Budi) while CarPlay is connected | O |
/// | `tripMapMember` | Trip Started map on a member's phone (Budi), with a simulated drive | N |
/// | `tripMapLeaderSeesStoppedCar` | Trip Started map on the leader's phone after Budi stops on the road | N |
/// | `tripMapMemberParkedNearDestination` | Trip Started map on Budi's phone, parked 200 m from the destination | N |
/// | `tripMapMemberLeaderOffline` | Trip Started map on Budi's phone with Agus offline for 6 minutes | N |
/// | `tripMapMemberNewRoute` | Trip Started map on Budi's phone when Agus gets a new route with the same stops | N |
/// | `tripMapMemberRouteUpdated` | Trip Started map on Budi's phone when Agus changes the destination | N |
/// | `tripMapArrivals` | The arrival robots and count with cars arriving one by one | N |
/// | `tripMapStartPoint` | Trip Started map on Budi's phone with ten cars still together at the start point | N |
/// | `tripMapArrivedLeader` | Trip Started map on the leader's phone after arriving, before everyone else | N |
/// | `tripMapArrivedLeaderAlone` | Trip Started map on the leader's phone after arriving on a trip started alone | N |
/// | `tripMapArrivalCardGone` | Trip Started map where the arrival card goes away after the destination moves | N |
/// | `tripRoomTakenOver` | Trip Room on Agus's phone when his other phone takes the trip over after 2 s | O |
/// | `tripMapTakenOver` | Trip Started map on Agus's phone when his other phone takes the trip over after 2 s | N |
/// | `homeFromAnotherPhone` | Home on a phone without a saved trip while the account's other phone is in a trip | R |
/// | `homeLastTripEnded` | Home after a saved trip ended, with the ended dialog on Home | R |
/// | `joinWhileInATrip` | Room code sheet with another trip's code while the account is in a trip | R |
/// | `glassButtons` | Every button shape in Apple's glass, on a map and on flat backdrops | all |
/// | `syncCheck` | Sync Check: create, join and hand over a trip through real iCloud, to test sync between phones | N |
///
/// `-LeaderEndsTripDelay <seconds>` and `-RoomTakeoverDelay <seconds>` override the two delays above in UI tests.
///
/// ## How to add your screen
///
/// 1. Add a case named after your screen and its variant, for example `case tripRoomLeader`. The case name is the
///    name you pass after `-DebugScreen`.
/// 2. Return your screen in `MakeView()`, built with simulated or mock data. Keep that data in your own
///    `Simulated…` type in `Lezgo/Debug/`, inside `#if DEBUG`, not in this file.
/// 3. Add a row to the table above. Keep the cases in the order of the app flow, so merges stay simple.
/// 4. Add a test for your case to `LezgoTests/Debug/DebugScreenTests.swift`.
///
/// Remove a case when its simulated data is deleted. Keep the enum while it still helps to open a screen directly
/// for UI checks.
enum DebugScreen: String, CaseIterable {
    case draftTrip
    case draftTripLeader
    case setRoute
    case setRouteWithStop
    case tripRoomLeader
    case tripRoomMember
    case tripRoomMemberLeaderEndsTrip
    case tripRoomLeaderOffline
    case tripMapLeader
    case tripMapLeaderCarPlay
    case tripMapMemberCarPlay
    case tripMapMember
    case tripMapMemberOffRoute
    case tripMapLeaderSeesMemberOffRoute
    case tripMapArrivedLeader
    case tripMapArrivedLeaderAlone
    case tripMapArrivalCardGone
    case tripMapArrivals
    case tripMapLeaderSeesStoppedCar
    case tripMapMemberParkedNearDestination
    case tripMapMemberLeaderOffline
    case tripMapMemberNewRoute
    case tripMapMemberRouteUpdated
    case tripMapStartPoint
    case tripRoomTakenOver
    case tripMapTakenOver
    case homeFromAnotherPhone
    case homeLastTripEnded
    case joinWhileInATrip
    case glassButtons
    case syncCheck

    /// The launch argument that names the screen, followed by the screen's name.
    static let launchArgument = "-DebugScreen"

    /// The screen named after `-DebugScreen` in the launch arguments, or `nil` to start the app normally.
    ///
    /// An unknown name also returns `nil`, so a typo starts the normal app instead of crashing it.
    static func FromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> DebugScreen? {
        guard let flagIndex = arguments.firstIndex(of: launchArgument), flagIndex + 1 < arguments.count else {
            return nil
        }
        return DebugScreen(rawValue: arguments[flagIndex + 1])
    }

    /// The screen to show instead of the normal first screen.
    @ViewBuilder
    func MakeView() -> some View {
        switch self {
        case .draftTrip:
            DraftTripView.Simulated(isLeader: false)
        case .draftTripLeader:
            DraftTripView.Simulated(isLeader: true)
        case .setRoute, .setRouteWithStop:
            MakeSetRouteScreen()
        case .tripRoomLeader, .tripRoomMember, .tripRoomMemberLeaderEndsTrip, .tripRoomLeaderOffline:
            MakeTripRoomScreen()
        case .tripMapLeader, .tripMapArrivedLeader, .tripMapArrivedLeaderAlone, .tripMapArrivalCardGone:
            MakeLeaderMapScreen()
        case .tripMapMember, .tripMapMemberLeaderOffline, .tripMapMemberNewRoute, .tripMapMemberRouteUpdated:
            MakeMemberMapScreen()
        case .tripMapMemberOffRoute, .tripMapLeaderSeesMemberOffRoute, .tripMapLeaderSeesStoppedCar,
             .tripMapMemberParkedNearDestination, .tripMapLeaderCarPlay, .tripMapMemberCarPlay:
            MakeBudiScreen()
        case .tripMapArrivals, .tripMapStartPoint:
            MakeArrivalOrStartScreen()
        case .glassButtons:
            GlassButtonPrototypeScreen()
        case .tripRoomTakenOver, .tripMapTakenOver, .homeFromAnotherPhone, .homeLastTripEnded, .joinWhileInATrip,
             .syncCheck:
            MakeAccountScreen()
        }
    }

    /// The Set Route planner: either empty (opening the destination search) or with a stop already planned, which
    /// leaves no active selection and shows the Add Stop row. Used by the Set Route UI tests.
    private func MakeSetRouteScreen() -> SetRouteView {
        if self == .setRouteWithStop {
            return SetRouteView(viewModel: MapViewModel(startingWaypoints: SampleTrip.plan.waypoints))
        }
        return SetRouteView()
    }

    private func MakeLeaderMapScreen() -> SimulatedTripMapScreen {
        SimulatedTripMapScreen(
            myParticipantID: SampleTrip.agusID,
            startSecond: self == .tripMapLeader ? 0 : 2_000,
            isAlone: self == .tripMapArrivedLeaderAlone,
            arrivalCardDisappears: self == .tripMapArrivalCardGone
        )
    }

    @ViewBuilder
    private func MakeArrivalOrStartScreen() -> some View {
        if self == .tripMapArrivals {
            SimulatedArrivalsScreen(totalCount: 7)
        } else {
            SimulatedStartPointScreen()
        }
    }

    private func MakeMemberMapScreen() -> SimulatedTripMapScreen {
        SimulatedTripMapScreen(
            myParticipantID: SampleTrip.budiID,
            agusIsOffline: self == .tripMapMemberLeaderOffline,
            agusChangesRoute: self == .tripMapMemberNewRoute ? .sameStops
                : self == .tripMapMemberRouteUpdated ? .newDestination : nil
        )
    }

    /// The screens about one iCloud account on two phones (ADR 0031), and the real-iCloud sync check.
    @ViewBuilder
    private func MakeAccountScreen() -> some View {
        switch self {
        case .tripRoomTakenOver: SimulatedTakenOverRoomScreen()
        case .tripMapTakenOver: SimulatedTakenOverMapScreen()
        case .homeFromAnotherPhone: SimulatedHomeFromAnotherPhoneScreen()
        case .homeLastTripEnded: SimulatedHomeEndedNoticeScreen()
        case .joinWhileInATrip: SimulatedJoinWhileInATripScreen()
        default: SyncCheckView()
        }
    }

    /// The trip maps for one situation: Budi leaves the route or stops, or CarPlay is connected (ADR 0034).
    private func MakeBudiScreen() -> SimulatedTripMapScreen {
        if self == .tripMapLeaderCarPlay || self == .tripMapMemberCarPlay {
            return SimulatedTripMapScreen(
                myParticipantID: self == .tripMapLeaderCarPlay ? SampleTrip.agusID : SampleTrip.budiID,
                carPlayConnected: true
            )
        }
        if self == .tripMapMemberParkedNearDestination {
            return SimulatedTripMapScreen(
                myParticipantID: SampleTrip.budiID,
                startSecond: SimulatedDrive.StartSecond(budiParksMetresBeforeTheEnd: 200),
                budiStops: true
            )
        }
        return SimulatedTripMapScreen(
            myParticipantID: self == .tripMapMemberOffRoute ? SampleTrip.budiID : SampleTrip.agusID,
            budiLeavesRoute: self != .tripMapLeaderSeesStoppedCar,
            budiStops: self == .tripMapLeaderSeesStoppedCar
        )
    }

    private func MakeTripRoomScreen() -> SimulatedTripRoomScreen {
        SimulatedTripRoomScreen(
            myParticipantID: self == .tripRoomMember || self == .tripRoomMemberLeaderEndsTrip
                ? SampleTrip.budiID
                : SampleTrip.agusID,
            failure: self == .tripRoomLeaderOffline ? .noNetwork : nil,
            leaderEndsTrip: self == .tripRoomMemberLeaderEndsTrip
        )
    }
}
#endif

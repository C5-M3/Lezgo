//
//  TripMapViewModelSoundTests.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 09/11/26.
//

import Foundation
import Testing
@testable import Lezgo

/// Voice guidance, alert sounds and the mute button on the trip map (`specs/UserStories.md` → US-06, "Sound").
struct TripMapViewModelSoundTests {
    private typealias Fixtures = TripMapFixtures

    /// Each test gets its own preferences, so a mute saved by one test never reaches another.
    private let preferences: UserDefaults

    init() throws {
        preferences = try #require(UserDefaults(suiteName: "TripMapViewModelSoundTests.\(UUID().uuidString)"))
    }

    private func MakeViewModel(states: [TripState], speaker: MockNavigationSpeaker) -> TripMapViewModel {
        let viewModel = TripMapViewModel(
            tripID: Fixtures.tripID,
            myParticipantID: Fixtures.budiID,
            tripService: MockTripService(states: states),
            navigator: MockTripMapNavigator(results: [.success(Fixtures.Guidance())]),
            streetNameService: MockStreetNameService(),
            clock: { Fixtures.now }
        )
        viewModel.sound = TripMapSound(speaker: speaker, preferences: preferences)
        return viewModel
    }

    /// The trip with Citra online and off the route, so Budi's phone shows "Citra has gone out of route".
    private func StateWithCitraOffRoute() -> TripState {
        var state = Fixtures.State()
        if let citra = state.participants.firstIndex(where: { $0.id == Fixtures.citraID }) {
            state.participants[citra].alert = .offRoute
        }
        return state
    }

    /// Budi off the route long enough for his own alert, then his phone saving it.
    private func BudiOffRoute() -> [TripState] {
        let offRoute = Coordinate(
            latitude: Fixtures.startPoint.coordinate.latitude + 0.00136,
            longitude: Fixtures.startPoint.coordinate.longitude
        )
        return [30.0, 14].map { secondsAgo in
            var state = Fixtures.State()
            if let budi = state.participants.firstIndex(where: { $0.id == Fixtures.budiID }) {
                state.participants[budi].coordinate = offRoute
                state.participants[budi].lastSeenAt = Fixtures.now.addingTimeInterval(-secondsAgo)
            }
            return state
        }
    }

    @Test func TheNextTurnIsSpoken() async {
        let speaker = MockNavigationSpeaker()
        let viewModel = MakeViewModel(states: [Fixtures.State()], speaker: speaker)

        await viewModel.Start()

        #expect(speaker.announcements == [.turn(instruction: "Turn right", meters: 200)])
    }

    @Test func TheSameTurnOnTheNextUpdateIsNotSpokenAgain() async {
        let speaker = MockNavigationSpeaker()
        let viewModel = MakeViewModel(states: [Fixtures.State(), Fixtures.State()], speaker: speaker)

        await viewModel.Start()

        #expect(speaker.announcements == [.turn(instruction: "Turn right", meters: 200)])
    }

    @Test func AnotherCarOffTheRoutePlaysTheAlertBeforeTheTurn() async throws {
        let speaker = MockNavigationSpeaker()
        let viewModel = MakeViewModel(states: [StateWithCitraOffRoute()], speaker: speaker)

        await viewModel.Start()

        let banner = try #require(viewModel.alertBanner)
        #expect(speaker.announcements == [
            .alert(message: String(localized: banner.message)),
            .turn(instruction: "Turn right", meters: 200)
        ])
    }

    @Test func AnAlertIsSpokenBeforeASlowGuidanceRequest() async throws {
        let speaker = MockNavigationSpeaker()
        let navigator = MockTripMapNavigator(results: [.success(Fixtures.Guidance())])
        let gate = AlertSaveGate()
        navigator.whileRequestingGuidance = { await gate.Hold() }
        let viewModel = TripMapViewModel(
            tripID: Fixtures.tripID, myParticipantID: Fixtures.budiID,
            tripService: MockTripService(states: [StateWithCitraOffRoute()]),
            navigator: navigator, streetNameService: MockStreetNameService(), clock: { Fixtures.now }
        )
        viewModel.sound = TripMapSound(speaker: speaker, preferences: preferences)
        let open = Task { await viewModel.Start() }

        await gate.WaitForSave()

        let banner = try #require(viewModel.alertBanner)
        // The chime does not wait for MapKit, and the old turn card is not spoken again.
        #expect(speaker.announcements == [.alert(message: String(localized: banner.message))])

        gate.Release()
        await open.value
        #expect(speaker.announcements == [
            .alert(message: String(localized: banner.message)),
            .turn(instruction: "Turn right", meters: 200)
        ])
    }

    @Test func MyAlertIsSpokenWhileItsSlowSaveIsStillOnItsWay() async {
        let speaker = MockNavigationSpeaker()
        let service = MockTripService(states: BudiOffRoute())
        let gate = AlertSaveGate()
        service.whileSavingAlert = { await gate.Hold() }
        let viewModel = TripMapViewModel(
            tripID: Fixtures.tripID, myParticipantID: Fixtures.budiID, tripService: service,
            navigator: MockTripMapNavigator(results: [.success(Fixtures.Guidance())]),
            streetNameService: MockStreetNameService(), clock: { Fixtures.now }
        )
        viewModel.sound = TripMapSound(speaker: speaker, preferences: preferences)
        let open = Task { await viewModel.Start() }

        await gate.WaitForSave()

        #expect(speaker.announcements.contains(.alert(message: String(localized: .tripMapAlertOffRoute))))

        gate.Release()
        await open.value
    }

    @Test func SoundIsOnByDefault() {
        let viewModel = MakeViewModel(states: [], speaker: MockNavigationSpeaker())

        #expect(viewModel.sound.isMuted == false)
    }

    @Test func MutingStopsTheVoiceAndIsRemembered() {
        let speaker = MockNavigationSpeaker()
        let viewModel = MakeViewModel(states: [], speaker: speaker)

        viewModel.sound.ToggleMute()

        #expect(viewModel.sound.isMuted)
        #expect(speaker.stopCount == 1)
        #expect(MakeViewModel(states: [], speaker: MockNavigationSpeaker()).sound.isMuted)
    }

    @Test func AMutedMapSaysNothing() async {
        let speaker = MockNavigationSpeaker()
        MakeViewModel(states: [], speaker: MockNavigationSpeaker()).sound.ToggleMute()
        let viewModel = MakeViewModel(states: [StateWithCitraOffRoute()], speaker: speaker)

        await viewModel.Start()

        #expect(speaker.announcements.isEmpty)
    }

    @Test func UnmutingTurnsTheSoundBackOn() {
        let viewModel = MakeViewModel(states: [], speaker: MockNavigationSpeaker())
        viewModel.sound.ToggleMute()

        viewModel.sound.ToggleMute()

        #expect(viewModel.sound.isMuted == false)
    }
}

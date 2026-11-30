//
//  CarPlayTripMapTemplateTests.swift
//  LezgoTests
//

import CarPlay
import Testing
@testable import Lezgo

@Suite(.serialized)
struct CarPlayTripMapTemplateTests {
    private typealias Fixtures = TripMapFixtures

    /// The car's own navigation took over (navigation rule 6): CarPlay must be told the guidance ended while the
    /// session still exists, before the template forgets it (issue #428, CAR-02).
    @Test func CarPlayCancellationEndsTheSessionBeforeForgettingIt() async throws {
        let viewModel = await Fixtures.CarPlay(mirroring: Fixtures.TripMap(states: [Fixtures.State()]))
        let session = MockCarPlayNavigationSession()
        let template = CarPlayTripMapTemplate(viewModel: viewModel, interfaceController: nil) { _ in session }
        template.mapTemplateDidCancelNavigation(template.mapTemplate)

        #expect(session.calls.contains(.cancel))
        #expect(session.calls.contains(.finish) == false)
        #expect(viewModel.guidance == .cancelledByCarPlay)
        #expect(viewModel.canResumeGuidance)

        template.mapTemplateDidCancelNavigation(template.mapTemplate)
        #expect(session.calls.filter { $0 == .cancel }.count == 1)
    }

    /// The first turn clears the "Loading" pause on the car screen: without a resume the car keeps showing the pause
    /// card even though the phone has guidance (issue #404, CAR-01). A later update must not resume it again.
    @Test func FirstTurnResumesThePausedTrip() async throws {
        let viewModel = await Fixtures.CarPlay(mirroring: Fixtures.TripMap(states: [Fixtures.State()]))
        let session = MockCarPlayNavigationSession()
        let template = CarPlayTripMapTemplate(viewModel: viewModel, interfaceController: nil) { _ in session }

        template.UpdateGuidance()

        #expect(session.calls == [.pause(.loading), .resume, .updateEstimates])
        template.UpdateGuidance()
        #expect(session.calls.filter { $0 == .resume }.count == 1)
    }

    /// The car on the way, with a guidance session already started by the template.
    private struct Started {
        let viewModel: CarPlayTripViewModel
        let template: CarPlayTripMapTemplate
        let session: MockCarPlayNavigationSession
        let activeTripMap: ActiveTripMap
    }

    private func StartedTemplate() async throws -> Started {
        let activeTripMap = ActiveTripMap()
        let viewModel = await Fixtures.CarPlay(
            mirroring: Fixtures.TripMap(states: [Fixtures.State()]), on: activeTripMap
        )
        let session = MockCarPlayNavigationSession()
        let template = CarPlayTripMapTemplate(viewModel: viewModel, interfaceController: nil) { _ in session }
        return Started(
            viewModel: viewModel,
            template: template,
            session: session,
            activeTripMap: activeTripMap
        )
    }

    /// The system asked to cancel while this car had already arrived: the ending the system asked for wins, so the
    /// session is cancelled and never finished (issue #428, CAR-02).
    @Test func CarPlayCancellationCancelsEvenWhenArrivalIsPending() async throws {
        let started = try await StartedTemplate()
        let arrived = Fixtures.TripMap(states: [Fixtures.ArrivedState(citraMetres: 500)])
        await arrived.Start()
        // Synchronous swap: screen becomes .arrived now, while the observation Task is only queued.
        started.activeTripMap.Show(arrived)
        #expect(started.viewModel.screen == .arrived)

        started.template.mapTemplateDidCancelNavigation(started.template.mapTemplate)

        #expect(started.session.calls.contains(.cancel))
        #expect(started.session.calls.contains(.finish) == false)
    }

    /// A car that arrives ends its session with `finishTrip()`, not with a cancellation.
    @Test func ArrivalStillFinishesTheSession() async throws {
        let started = try await StartedTemplate()
        let arrived = Fixtures.TripMap(states: [Fixtures.ArrivedState(citraMetres: 500)])

        await arrived.Start()
        started.activeTripMap.Show(arrived)
        for _ in 0..<10 where started.session.calls.contains(.finish) == false { await Task.yield() }

        #expect(started.session.calls.contains(.finish))
        #expect(started.session.calls.contains(.cancel) == false)
    }
}

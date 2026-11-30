//
//  CarPlayTripMapTemplateTests.swift
//  LezgoTests
//

import CarPlay
import ObjectiveC
import Testing
@testable import Lezgo

/// `CPNavigationSession.init` is unavailable, so a test cannot pass a fake session to the template. Recording the
/// real `cancelTrip()` and `finishTrip()` calls, without wrapping `CPNavigationSession` in a protocol, is the most
/// direct way to prove the template ends guidance at the system layer with the ending the system expects.
///
/// The swizzle is process-wide, so this suite must stay serialized. Both counts are reset when the spy is installed,
/// never when it is removed, so a run that forgets to remove it cannot leak its counts into the next test.
private enum NavigationSessionSpy {
    private static let cancelSelector = NSSelectorFromString("cancelTrip")
    private static let finishSelector = NSSelectorFromString("finishTrip")
    /// The implementations `Install()` replaced, put back by `Uninstall()`.
    private static var originals: [Selector: IMP] = [:]
    private(set) static var cancelCalls = 0
    private(set) static var finishCalls = 0

    static func Install() throws {
        guard originals.isEmpty else { throw SpyError.cannotInstall }
        cancelCalls = 0
        finishCalls = 0
        try Swizzle(cancelSelector) { _ in cancelCalls += 1 }
        try Swizzle(finishSelector) { _ in finishCalls += 1 }
    }

    static func Uninstall() {
        for (selector, original) in originals {
            guard let method = class_getInstanceMethod(CPNavigationSession.self, selector) else { continue }
            method_setImplementation(method, original)
        }
        originals.removeAll()
    }

    /// Replaces `selector`'s implementation with one that only counts the call.
    private static func Swizzle(
        _ selector: Selector,
        recording record: @escaping @convention(block) (AnyObject) -> Void
    ) throws {
        guard let method = class_getInstanceMethod(CPNavigationSession.self, selector) else {
            throw SpyError.cannotInstall
        }
        originals[selector] = method_getImplementation(method)
        method_setImplementation(method, imp_implementationWithBlock(record))
    }

    private enum SpyError: Error {
        case cannotInstall
    }
}

@Suite(.serialized)
struct CarPlayTripMapTemplateTests {
    private typealias Fixtures = TripMapFixtures

    /// The car's own navigation took over (navigation rule 6): CarPlay must be told the guidance ended while the
    /// session still exists, before the template forgets it (issue #428, CAR-02).
    @Test func CarPlayCancellationEndsTheSessionBeforeForgettingIt() async throws {
        let viewModel = await Fixtures.CarPlay(mirroring: Fixtures.TripMap(states: [Fixtures.State()]))
        try NavigationSessionSpy.Install()
        defer { NavigationSessionSpy.Uninstall() }

        let template = CarPlayTripMapTemplate(viewModel: viewModel, interfaceController: nil)
        template.mapTemplateDidCancelNavigation(template.mapTemplate)

        #expect(NavigationSessionSpy.cancelCalls == 1)
        #expect(NavigationSessionSpy.finishCalls == 0)
        #expect(viewModel.guidance == .cancelledByCarPlay)
        #expect(viewModel.canResumeGuidance)

        template.mapTemplateDidCancelNavigation(template.mapTemplate)
        #expect(NavigationSessionSpy.cancelCalls == 1)
    }

    /// The first turn clears the "Loading" pause on the car screen: without a resume the car keeps showing the pause
    /// card even though the phone has guidance (issue #404, CAR-01). A later update must not resume it again.
    @Test func FirstTurnResumesThePausedTrip() async throws {
        let viewModel = await Fixtures.CarPlay(mirroring: Fixtures.TripMap(states: [Fixtures.State()]))
        let session = MockCarPlayNavigationSession()
        let template = CarPlayTripMapTemplate(viewModel: viewModel, interfaceController: nil) { _ in session }

        template.UpdateGuidance()

        #expect(session.calls == [.pause(.loading), .resume])
        template.UpdateGuidance()
        #expect(session.calls.filter { $0 == .resume }.count == 1)
    }

    /// The car on the way, with a guidance session already started by the template.
    private struct Started {
        let viewModel: CarPlayTripViewModel
        let template: CarPlayTripMapTemplate
        let activeTripMap: ActiveTripMap
    }

    private func StartedTemplate() async throws -> Started {
        let activeTripMap = ActiveTripMap()
        let viewModel = await Fixtures.CarPlay(
            mirroring: Fixtures.TripMap(states: [Fixtures.State()]), on: activeTripMap
        )
        return Started(
            viewModel: viewModel,
            template: CarPlayTripMapTemplate(viewModel: viewModel, interfaceController: nil),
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

        try NavigationSessionSpy.Install()
        defer { NavigationSessionSpy.Uninstall() }
        started.template.mapTemplateDidCancelNavigation(started.template.mapTemplate)

        #expect(NavigationSessionSpy.cancelCalls == 1)
        #expect(NavigationSessionSpy.finishCalls == 0)
    }

    /// A car that arrives ends its session with `finishTrip()`, not with a cancellation.
    @Test func ArrivalStillFinishesTheSession() async throws {
        let started = try await StartedTemplate()
        let arrived = Fixtures.TripMap(states: [Fixtures.ArrivedState(citraMetres: 500)])
        try NavigationSessionSpy.Install()
        defer { NavigationSessionSpy.Uninstall() }

        await arrived.Start()
        started.activeTripMap.Show(arrived)
        for _ in 0..<10 where NavigationSessionSpy.finishCalls == 0 { await Task.yield() }

        #expect(NavigationSessionSpy.finishCalls == 1)
        #expect(NavigationSessionSpy.cancelCalls == 0)
    }
}

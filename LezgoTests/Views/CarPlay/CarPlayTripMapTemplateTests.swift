//
//  CarPlayTripMapTemplateTests.swift
//  LezgoTests
//

import CarPlay
import ObjectiveC
import Testing
import UIKit
@testable import Lezgo

/// `CPNavigationSession.init` is unavailable, so a test cannot pass a fake session to the template. Recording the
/// real `cancelTrip()` call is the only way to prove the template ends guidance at the system layer.
private enum CancelTripSpy {
    private static let selector = NSSelectorFromString("cancelTrip")
    private static var original: IMP?
    private(set) static var calls = 0

    static func Install() throws {
        guard original == nil, let method = class_getInstanceMethod(CPNavigationSession.self, selector) else {
            throw SpyError.cannotInstall
        }
        original = method_getImplementation(method)
        let record: @convention(block) (AnyObject) -> Void = { _ in calls += 1 }
        method_setImplementation(method, imp_implementationWithBlock(record))
    }

    static func Uninstall() {
        guard let original, let method = class_getInstanceMethod(CPNavigationSession.self, selector) else { return }
        method_setImplementation(method, original)
        self.original = nil
        calls = 0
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
        try CancelTripSpy.Install()
        defer { CancelTripSpy.Uninstall() }

        let template = CarPlayTripMapTemplate(viewModel: viewModel, interfaceController: nil)
        template.mapTemplateDidCancelNavigation(template.mapTemplate)

        #expect(CancelTripSpy.calls == 1)
        #expect(viewModel.guidance == .cancelledByCarPlay)
        #expect(viewModel.canResumeGuidance)

        template.mapTemplateDidCancelNavigation(template.mapTemplate)
        #expect(CancelTripSpy.calls == 1)
    }
}

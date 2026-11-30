//
//  MockTripService.swift
//  LezgoTests
//
//  Created by Nathan Sudiara on 27/10/26.
//

import Foundation
@testable import Lezgo

/// A `TripService` whose live updates are a fixed list of states, sent at once and then finished.
///
/// "Exit Trip", "End Trip", saved alerts, checkpoint moves and saved routes are recorded, and `failure` makes leaving
/// throw. The trip map uses no other calls, so they fail with `.notAllowed`; tests that need them use
/// `InMemoryTripService`.
final class MockTripService: TripService {
    private let states: [TripState]
    private var continuation: AsyncStream<TripState>.Continuation?
    private(set) var requestedTripIDs: [UUID] = []
    private(set) var exitedParticipantIDs: [UUID] = []
    private(set) var endedByLeaderIDs: [UUID] = []
    private(set) var savedAlerts: [FormationAlert] = []
    private(set) var advancedCheckpointIndexes: [Int] = []
    private(set) var savedRoutes: [TripPlan] = []
    private(set) var newDestinationPlans: [TripPlan] = []
    private(set) var savedTrails: [[Coordinate]] = []
    private(set) var savedWayBacks: [[Coordinate]] = []
    /// When set, the next `SetWayBack` throws it once.
    var nextWayBackFailure: TripServiceError?
    /// The destinations this phone said it reached with "I've Arrived".
    private(set) var markedArrivals: [UUID] = []
    /// When set, the next `MarkArrived` throws it once.
    var nextMarkArrivedFailure: TripServiceError?
    /// Runs when `MarkArrived` starts, before it fails or saves.
    var onMarkArrivedStarted: (() -> Void)?
    /// Runs while `MarkArrived` is on its way, before the arrival is recorded.
    var whileMarkingArrival: (() async -> Void)?
    /// When set, the next `SaveRoute` or `StartNewDestination` throws it once.
    var nextSaveRouteFailure: TripServiceError?
    /// Runs while `SaveRoute` is on its way, before the route is recorded.
    var whileSavingRoute: (() async -> Void)?
    /// When set, runs while `CreateTrip` is on its way and makes it answer with the last live state. Without it,
    /// `CreateTrip` keeps throwing `.notAllowed` as before.
    var whileCreatingTrip: (() async -> Void)?
    /// Runs while `SetAlert` is on its way, before the alert is recorded.
    var whileSavingAlert: (() async -> Void)?
    /// When set, the next `SetAlert` throws it once.
    var nextAlertFailure: TripServiceError?
    /// When set, the next `AdvanceCheckpoint` throws it once.
    var nextAdvanceFailure: TripServiceError?
    /// Runs while `AdvanceCheckpoint` is on its way, before the move is recorded.
    var whileAdvancingCheckpoint: (() async -> Void)?
    /// Runs while `SetWayBack` is on its way, before the way back is recorded.
    var whileSavingWayBack: (() async -> Void)?
    /// When set, runs before each state is sent with that state's index, after the previous one was handled. The
    /// stream then sends the states one at a time, so a test can act between two updates.
    var beforeEachState: ((Int) -> Void)?
    /// When set, `ExitTrip` and `EndTrip` throw it.
    var failure: TripServiceError?
    /// When set, `ExitTrip` and `EndTrip` throw this instead of `failure`, to test untyped errors from CloudKit.
    var untypedFailure: (any Error)?
    /// Sent while `ExitTrip` or `EndTrip` is on its way, like an update from the cloud arriving before the request
    /// returns. When set, the stream stays open after `states`.
    var stateWhileLeaving: TripState?
    /// Runs while `ExitTrip` or `EndTrip` is on its way, after `stateWhileLeaving` was sent.
    var whileLeaving: (() async -> Void)?

    init(states: [TripState]) {
        self.states = states
    }

    func TripUpdates(tripID: UUID) -> AsyncStream<TripState> {
        requestedTripIDs.append(tripID)
        if let beforeEachState {
            var index = 0
            return AsyncStream { [states] in
                guard index < states.count else { return nil }
                beforeEachState(index)
                index += 1
                return states[index - 1]
            }
        }
        return AsyncStream { continuation in
            for state in states {
                continuation.yield(state)
            }
            if stateWhileLeaving == nil {
                continuation.finish()
            } else {
                self.continuation = continuation
            }
        }
    }

    func ExitTrip(tripID: UUID, participantID: UUID) async throws {
        if let untypedFailure { throw untypedFailure }
        if let failure { throw failure }
        await SendWhileLeaving()
        exitedParticipantIDs.append(participantID)
    }

    func EndTrip(tripID: UUID, by leaderID: UUID) async throws {
        if let untypedFailure { throw untypedFailure }
        if let failure { throw failure }
        await SendWhileLeaving()
        endedByLeaderIDs.append(leaderID)
    }

    private func SendWhileLeaving() async {
        if let stateWhileLeaving {
            continuation?.yield(stateWhileLeaving)
        }
        await whileLeaving?()
    }

    func CreateTrip(plan: TripPlan, profile: ParticipantProfile?) async throws -> TripSession {
        guard whileCreatingTrip != nil else { throw TripServiceError.notAllowed }
        await whileCreatingTrip?()
        guard let state = states.last else { throw TripServiceError.notFound }
        return TripSession(myParticipantID: SampleTrip.agusID, state: state)
    }

    func JoinTrip(roomCode: String, profile: ParticipantProfile?) async throws -> TripSession {
        throw TripServiceError.notAllowed
    }

    /// What `MyTrip` answers; `nil` acts like an account that is in no trip.
    var myTrip: TripSession?
    /// When set, `MyTrip` throws it.
    var myTripFailure: TripServiceError?
    /// Set to `true` to act like another phone took this phone's place: `SeatTakenOver` then returns.
    var isSeatTaken = false

    /// Runs while `MyTrip` is on its way, before it answers.
    var whileFindingMyTrip: (() async -> Void)?

    func MyTrip() async throws -> TripSession? {
        await whileFindingMyTrip?()
        if let myTripFailure { throw myTripFailure }
        return myTrip
    }

    /// The trips `ResumeTrip` was asked for.
    private(set) var resumedTripIDs: [UUID] = []
    /// When set, `ResumeTrip` throws it.
    var resumeFailure: TripServiceError?

    func ResumeTrip(tripID: UUID, participantID: UUID) async throws -> TripSession {
        resumedTripIDs.append(tripID)
        if let resumeFailure { throw resumeFailure }
        guard let state = states.last else { throw TripServiceError.notFound }
        return TripSession(myParticipantID: participantID, state: state)
    }

    func AccountID() async throws -> String {
        "mock-account"
    }

    func SeatTakenOver(tripID: UUID) async {
        while isSeatTaken == false, Task.isCancelled == false {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func FetchTrip(tripID: UUID) async throws -> TripState {
        guard let last = states.last else { throw TripServiceError.notFound }
        return last
    }

    func StartTrip(tripID: UUID, by leaderID: UUID) async throws {
        throw TripServiceError.notAllowed
    }

    func RemoveParticipants(_ participantIDs: [UUID], tripID: UUID, by leaderID: UUID) async throws {
        throw TripServiceError.notAllowed
    }

    func SetLeader(_ newLeaderID: UUID, tripID: UUID, replacing expectedLeaderID: UUID) async throws {
        throw TripServiceError.notAllowed
    }

    func UpdateLocation(_ update: LocationUpdate, participantID: UUID, tripID: UUID) async throws {
        throw TripServiceError.notAllowed
    }

    func SetAlert(_ alert: FormationAlert, participantID: UUID, tripID: UUID) async throws {
        await whileSavingAlert?()
        if let failure = nextAlertFailure {
            nextAlertFailure = nil
            throw failure
        }
        savedAlerts.append(alert)
    }

    func AdvanceCheckpoint(to waypointIndex: Int, tripID: UUID, by leaderID: UUID) async throws {
        await whileAdvancingCheckpoint?()
        if let failure = nextAdvanceFailure {
            nextAdvanceFailure = nil
            throw failure
        }
        advancedCheckpointIndexes.append(waypointIndex)
    }

    func SaveRoute(_ plan: TripPlan, tripID: UUID, by leaderID: UUID) async throws {
        if let failure = nextSaveRouteFailure {
            nextSaveRouteFailure = nil
            throw failure
        }
        await whileSavingRoute?()
        savedRoutes.append(plan)
    }

    func SetWayBack(_ wayBack: [Coordinate], participantID: UUID, tripID: UUID) async throws {
        await whileSavingWayBack?()
        if let failure = nextWayBackFailure {
            nextWayBackFailure = nil
            throw failure
        }
        savedWayBacks.append(wayBack)
    }

    func MarkArrived(at destinationID: UUID, participantID: UUID, tripID: UUID) async throws {
        onMarkArrivedStarted?()
        if let failure = nextMarkArrivedFailure {
            nextMarkArrivedFailure = nil
            throw failure
        }
        await whileMarkingArrival?()
        markedArrivals.append(destinationID)
    }

    func SaveTrail(_ trail: [Coordinate], tripID: UUID, by leaderID: UUID) async throws {
        savedTrails.append(trail)
    }

    func StartNewDestination(_ plan: TripPlan, tripID: UUID, by leaderID: UUID) async throws {
        if let failure = nextSaveRouteFailure {
            nextSaveRouteFailure = nil
            throw failure
        }
        newDestinationPlans.append(plan)
    }

    func UpdateProfile(_ profile: ParticipantProfile, participantID: UUID, tripID: UUID) async throws {
        throw TripServiceError.notAllowed
    }
}

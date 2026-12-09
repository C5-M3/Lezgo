//
//  TripMapViewModel.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 26/10/26.
//

import Foundation
import Observation

/// State and logic for the trip map (Trip Started screen).
///
/// It follows the trip through the shared `TripService`, and asks a `TripMapNavigator` for the next turn and the
/// time left from this phone's car. Both arrive through the initializer, so tests pass in mocks and previews pass in
/// an `InMemoryTripService` with a simulated drive.
@Observable
final class TripMapViewModel {
    var state: TripState?
    var guidance: TripMapGuidance?
    private(set) var camera = TripMapCamera()
    /// The confirmation to show before leaving, or `nil`.
    var leaveConfirmation: LeaveConfirmation?
    /// Set once the map should close and the phone return to Home; sharing stops at the same time.
    var closeReason: CloseReason?
    /// Why leaving failed, for example no network; the map stays open so the person can try again.
    private(set) var leaveErrorMessage: String?
    /// `true` while an exit or end request is on its way; the card's buttons are disabled meanwhile.
    private(set) var isLeaving = false
    /// The car whose status card is open, or `nil` while it is closed.
    private(set) var selectedCarID: UUID?
    /// Edit Route while the leader has it open, or `nil`. The automatic reroute waits meanwhile.
    private(set) var editRoute: EditRouteViewModel? {
        didSet { editRoute == nil ? reroute?.Resume() : reroute?.Pause() }
    }
    /// This phone's latest GPS reading, straight from the sharer; `nil` without a sharer (previews and the simulated
    /// drive) and before the first reading.
    var myReading: LocationReading?
    /// When the latest state arrived; offline cars are judged against this time.
    var updatedAt: Date?
    /// The last street and time left of every car tapped so far.
    private(set) var carLookups: [UUID: CarLookup] = [:]
    /// This phone's formation alert and the banners closed with a tap.
    private(set) var alerts: TripMapAlerts
    /// The banners about the route and the leader.
    var notices = TripMapNotices()
    /// The cars at the destination, in the order this phone saw them arrive.
    var arrivalOrder = TripMapArrivalOrder()
    /// When this phone, as leader, moves the trip past a checkpoint.
    private var checkpointProgress = TripMapCheckpointProgress()
    /// A checkpoint move the save could not deliver; the next update queues it again, only on the same route.
    var checkpointRetry: CheckpointWrite?
    /// The saves that follow trip updates, coalesced per kind so no request is duplicated or held by another.
    let writes = TripUpdateSaver()
    /// The leader's footprint: recorded on the leader's phone, followed on a member's.
    let following: TripMapFootprint
    /// "I've Arrived", for a destination whose point is a little off, and its question.
    let manualArrival: TripMapManualArrival
    /// What the map says out loud, and the mute button; silent until `init(session:…)` gives it a speaker.
    var sound = TripMapSound()
    /// `true` while a guidance request is on its way, so GPS readings and trip updates do not ask twice at once.
    var isRefreshingGuidance = false
    /// MapKit's raw answer, kept so a way back found later in this update can adjust it without a second request.
    var rawGuidance: TripMapGuidance?

    /// The participant who uses this phone.
    let myParticipantID: UUID
    let tripID: UUID
    let tripService: any TripService
    let navigator: any TripMapNavigator
    private let streetNameService: any StreetNameService
    /// Sends this phone's position while the map is open; `nil` in previews and with the simulated drive.
    let locationSharer: LocationSharer?
    let activeTripStorage: (any ActiveTripStorage)?
    /// Reroutes the group when this phone's leader leaves the route; `nil` without a directions service (previews).
    let reroute: TripMapReroute?
    let clock: () -> Date
    /// Whether the map opens with the "Lez Go!" animation, because the trip has only just started.
    let showsStartIntro: Bool

    init(
        tripID: UUID,
        myParticipantID: UUID,
        tripService: any TripService,
        navigator: any TripMapNavigator,
        streetNameService: any StreetNameService,
        locationSharer: LocationSharer? = nil,
        directionsService: (any DirectionsService)? = nil,
        activeTripStorage: (any ActiveTripStorage)? = nil,
        showsStartIntro: Bool = false,
        clock: @escaping () -> Date = { .now }
    ) {
        self.tripID = tripID
        self.myParticipantID = myParticipantID
        self.tripService = tripService
        self.navigator = navigator
        self.streetNameService = streetNameService
        self.locationSharer = locationSharer
        self.activeTripStorage = activeTripStorage
        following = TripMapFootprint(
            tripID: tripID, myParticipantID: myParticipantID, tripService: tripService,
            directionsService: directionsService
        )
        reroute = directionsService.map {
            TripMapReroute(tripID: tripID, tripService: tripService, directionsService: $0)
        }
        manualArrival = TripMapManualArrival(tripID: tripID, myParticipantID: myParticipantID, tripService: tripService)
        self.showsStartIntro = showsStartIntro
        self.clock = clock
        alerts = TripMapAlerts(myParticipantID: myParticipantID)
    }

    /// Follows the trip, and shares this phone's position with a sharer, until the stream ends or is cancelled.
    func Start() async {
        let (readings, echo) = AsyncStream.makeStream(of: LocationReading.self, bufferingPolicy: .bufferingNewest(1))
        await withTaskGroup(of: Void.self) { group in
            if let locationSharer {
                group.addTask { await locationSharer.Run(echoingTo: echo) }
                group.addTask { await self.FollowMyGPS(readings) }
            } else {
                echo.finish()
            }
            group.addTask { await self.FollowTripAndSeat() }
            // The trip stream ends when the trip closes on this phone; then sharing stops too.
            await group.next()
            group.cancelAll()
        }
    }

    /// The leader ended the trip, removed this member or planned a New Destination, from another phone or this one.
    /// While this phone's own exit or end is on its way, its own update can arrive first: `ConfirmLeave` sets the
    /// reason then, so the person is not told they were removed or that the leader ended the trip.
    func NoticeTripClosed(_ newState: TripState) {
        guard closeReason == nil, isLeaving == false else { return }
        if newState.trip.status.isOpen == false {
            activeTripStorage?.ClearActiveTrip()
            // The leader only sees this when their own end request failed on the way back, so it closes quietly.
            closeReason = newState.trip.leaderParticipantID == myParticipantID ? .ended : .endedByLeader
        } else if newState.participants.contains(where: { $0.id == myParticipantID }) == false {
            activeTripStorage?.ClearActiveTrip()
            closeReason = .removed
        } else if newState.trip.status == .lobby {
            let session = TripSession(myParticipantID: myParticipantID, state: newState)
            activeTripStorage?.SaveActiveTrip(.From(session: session))
            closeReason = .backToTripRoom
        }
        // An open "Exit trip?" would hide the message about why the map closed.
        if closeReason != nil {
            leaveConfirmation = nil
        }
    }

    /// The one camera button, on the phone and on CarPlay: the whole route while following this car, otherwise back
    /// to this car.
    func ToggleCamera() {
        camera.Toggle(at: clock())
    }

    func ZoomIn() {
        camera.ZoomIn(at: clock())
    }

    func ZoomOut() {
        camera.ZoomOut(at: clock())
    }

    /// "Exit Trip" (member) or "End Trip" (leader): asks for confirmation first.
    func RequestLeave() {
        guard closeReason == nil, isLeaving == false, let state else { return }
        guard isLeader else {
            leaveConfirmation = .exitTrip
            return
        }
        let arrival = TripMapArrival.Check(state, myParticipantID: myParticipantID, at: updatedAt ?? clock())
        leaveConfirmation = .endTrip(everyoneHasArrived: arrival.everyoneHasArrived)
    }

    /// "Cancel" on the confirmation: nothing changes.
    func CancelLeave() {
        leaveConfirmation = nil
    }

    /// "Confirm" on the confirmation: leaves or ends the trip, then closes the map. On failure the map stays open
    /// with a message, so nobody is stuck believing they left. The view passes the confirmation it showed, because
    /// the alert closes (and clears `leaveConfirmation`) before the task that calls this runs.
    func ConfirmLeave(_ confirmation: LeaveConfirmation) async {
        guard closeReason == nil, state != nil, isLeaving == false else { return }
        isLeaving = true
        defer { isLeaving = false }
        do {
            switch confirmation {
            case .exitTrip:
                try await tripService.ExitTrip(tripID: tripID, participantID: myParticipantID)
                activeTripStorage?.ClearActiveTrip()
                closeReason = .exited
            case .endTrip:
                try await tripService.EndTrip(tripID: tripID, by: myParticipantID)
                activeTripStorage?.ClearActiveTrip()
                closeReason = .ended
            }
            leaveErrorMessage = nil
        } catch {
            leaveErrorMessage = String(localized: TripServiceError(cloudKitError: error).message)
        }
        leaveConfirmation = nil
    }

    /// "OK" on the message that leaving failed.
    func DismissLeaveError() {
        leaveErrorMessage = nil
    }

    /// A tap on the alert banner: hides it until that alert happens again.
    func DismissAlertBanner() {
        guard let alertBanner else { return }
        alerts.Close(alertBanner)
    }

    /// Called when the map says it was panned or zoomed by hand. Ignored right after a camera button tap, when the
    /// map says so about its own cut-short move (`TripMapCamera`).
    func StopFollowing() {
        camera.StopFollowing(at: clock())
    }

    /// Whether the camera is still flying to what the camera button or a tapped car chose; the map then lets GPS
    /// readings be (`TripMapCamera.IsFlying`).
    func IsCameraFlying() -> Bool {
        camera.IsFlying(at: clock())
    }

    /// Called as soon as a finger drags, pinches or turns the map (`TripMapCamera.MovedByHand`).
    func MovedMapByHand() {
        camera.MovedByHand()
    }

    /// Opens a tapped car's status card and focuses the camera on it; `nil` closes it (`TripMapCamera`).
    func SelectCar(_ carID: UUID?) {
        guard carID != selectedCarID else { return }
        selectedCarID = carID
        camera.Focus(on: carID, myCarID: myParticipantID, at: clock())
    }

    /// Keeps the tapped car's street and time left up to date while its card is open. The view runs this in a task
    /// tied to the tapped car, so it stops when the card closes or another car is tapped, and ends at once while no
    /// card is open.
    func TrackSelectedCar() async {
        while selectedCarID != nil, Task.isCancelled == false {
            await RefreshSelectedCarStatus()
            try? await Task.sleep(for: .seconds(Self.carLookupInterval))
        }
    }

    /// Looks up a car's street and time left, for its card or for Siri (US-08), at most every 30 seconds per car,
    /// because both need the network and Apple limits how often an app may ask. A failed lookup keeps what was known
    /// before. An offline car is not looked up: its position is out of date.
    func LookUpCar(_ carID: UUID) async {
        guard let state, let updatedAt, let car = state.participants.first(where: { $0.id == carID }),
              let coordinate = car.coordinate, car.IsOnline(at: updatedAt) else { return }
        let now = clock()
        if let lookedUpAt = carLookups[car.id]?.lookedUpAt, now.timeIntervalSince(lookedUpAt) < Self.carLookupInterval {
            return
        }
        let street = try? await streetNameService.StreetName(at: coordinate)
        let timeLeft = try? await navigator.Guidance(from: coordinate, along: state).timeLeft
        let timeToNextStop = await TimeToNextStop(from: coordinate, in: state, timeToDestination: timeLeft)
        // A lookup cancelled by tapping another car is not saved, so tapping this car again looks it up at once.
        guard Task.isCancelled == false else { return }
        let previous = carLookups[car.id]
        carLookups[car.id] = CarLookup(
            street: street ?? previous?.street,
            timeLeft: timeLeft ?? previous?.timeLeft,
            timeToNextStop: timeToNextStop ?? previous?.timeToNextStop, lookedUpAt: now
        )
    }

    /// A tapped car that left the trip, or was removed, closes its card.
    func CloseCardOfGoneCar() {
        guard selectedCarID != nil, SelectedCar() == nil else { return }
        SelectCar(nil)
    }

    /// Shows this member's new alert at once; the caller saves it after speech, so a slow write holds back no chime.
    /// A queued alert is the baseline while its save is on its way, so a return to the road is still sent as a clear.
    func ApplyMyAlert(pending: FormationAlert?) -> FormationAlert? {
        guard let state else { return nil }
        return alerts.Update(following.WithMyWayBack(state), pending: pending)
    }

    /// Tells the other phones about the alert. A failed save is not shown: the next update tries again. `false` means
    /// the caller should offer this alert to the next update too.
    func SaveMyAlert(_ alert: FormationAlert) async -> Bool {
        guard (try? await tripService.SetAlert(alert, participantID: myParticipantID, tripID: tripID)) != nil else {
            return false
        }
        alerts.Saved(alert)
        return true
    }

    /// Checkpoints follow the leader: the leader's phone marks each one visited for everyone. Detecting the crossing
    /// stays here, so a slow save does not hold the next car position; the caller queues the request. A failed move is
    /// retried only while the route is still the one it belonged to.
    func CheckpointToPass(routeVersion: Int) -> Int? {
        guard isLeader, let state, let myCoordinate else {
            checkpointRetry = nil
            checkpointProgress.Reset()
            return nil
        }
        if let retry = checkpointRetry {
            checkpointRetry = nil
            return retry.routeVersion == routeVersion ? retry.waypointIndex : nil
        }
        return checkpointProgress.Update(state, leaderCoordinate: myCoordinate)
    }

    /// Marks a checkpoint visited for everyone. `false` asks the next update to try again.
    func PassCheckpoint(_ waypointIndex: Int) async -> Bool {
        guard (try? await tripService.AdvanceCheckpoint(
            to: waypointIndex, tripID: tripID, by: myParticipantID
        )) != nil else {
            checkpointProgress.Failed()
            return false
        }
        return true
    }
}

// MARK: Edit Route

extension TripMapViewModel {
    /// "Edit Route" on the leader's map: the planner from the leader's position through what is left of the route.
    func RequestEditRoute() {
        guard editRoute == nil, canEditRoute, let state, let myCoordinate,
              let waypoints = state.RemainingWaypoints(from: .CurrentLocation(at: myCoordinate)) else { return }
        editRoute = EditRouteViewModel(
            startingWaypoints: waypoints, tripID: tripID, myParticipantID: myParticipantID, tripService: tripService
        )
    }

    /// "New Destination" on the leader's arrival card: the planner from the old destination, which stays locked.
    func RequestNewDestination() {
        guard editRoute == nil, isLeader, closeReason == nil, let destination = state?.destination else { return }
        let start = PlannedWaypoint(kind: .start, name: destination.name, coordinate: destination.coordinate)
        editRoute = EditRouteViewModel(
            startingWaypoints: [start], tripID: tripID, myParticipantID: myParticipantID, tripService: tripService,
            purpose: .newDestination
        )
    }

    /// "Back" in the planner, or the route was saved.
    func CloseEditRoute() {
        editRoute = nil
    }

    /// A leader who handed over the lead, or whose trip closed, can no longer change the route.
    func CloseEditRouteIfNotAllowed() {
        guard closeReason != nil || isLeader == false else { return }
        editRoute = nil
    }
}

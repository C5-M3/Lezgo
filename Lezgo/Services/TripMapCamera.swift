//
//  TripMapCamera.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 06/11/26.
//

import Foundation

/// What the trip map camera follows, and where it goes back to when a tapped car's status card closes
/// (`specs/UserStories.md` → US-06, "Car status").
struct TripMapCamera {
    /// How long after a camera button tap the map is still flying to the button's choice, in seconds.
    static let buttonMoveTime: TimeInterval = 2
    /// How far from the car the 3D camera starts, in metres, and how far zoom in (`+`) and out (`-`) can take it.
    static let defaultFollowDistance = 600.0
    static let minFollowDistance = 200.0
    static let maxFollowDistance = 12_000.0
    static let zoomFactor = 1.5
    private static let referenceShortSide = 360.0
    private static let minScreenScale = 0.64
    private static let minZoomScale = 0.70

    private(set) var mode: TripMapViewModel.CameraMode = .followMyCar
    private(set) var followDistance = defaultFollowDistance

    /// Scales a car pin or group card so it fits small CarPlay screens without becoming unreadable, and shrinks
    /// gently as the camera zooms out so the route stays visible.
    static func MarkerScale(
        mapWidth: Double,
        mapHeight: Double,
        cameraDistance: Double = defaultFollowDistance,
        carCount: Int = 1
    ) -> Double {
        guard mapWidth > 0, mapHeight > 0 else { return 1 }
        let shortSide = min(mapWidth, mapHeight)
        let screenScale = min(max(shortSide / referenceShortSide, minScreenScale), 1.0)
        let zoomScale = cameraDistance > defaultFollowDistance
            ? max(pow(defaultFollowDistance / cameraDistance, 0.25), minZoomScale)
            : 1.0
        let groupScale = carCount > 2 ? 1.0 / pow(Double(min(carCount, 5) - 1), 0.15) : 1.0
        return screenScale * zoomScale * groupScale
    }
    /// Bumped on every `+` or `-` tap so the map zooms even when it is not following a car.
    private(set) var zoomStep = 0
    private(set) var lastZoomFactor = 1.0
    /// When a camera or zoom button was last tapped.
    private var buttonTappedAt: Date?
    /// When the camera button or a tapped car last sent the camera flying somewhere new (`IsFlying`).
    private var flightStartedAt: Date?
    /// Where the camera was before a tapped car took it, and where the tap put it.
    private var carFocus: (before: TripMapViewModel.CameraMode, focused: TripMapViewModel.CameraMode)?

    /// The one camera button, as in Apple Maps on CarPlay: while the camera follows this phone's car it shows the
    /// whole route; from anywhere else (the whole route, a map moved by hand, another car) it follows the car again.
    mutating func Toggle(at now: Date) {
        mode = mode == .followMyCar ? .wholeRoute : .followMyCar
        buttonTappedAt = now
        flightStartedAt = now
    }

    mutating func ZoomIn(at now: Date) {
        followDistance = max(Self.minFollowDistance, followDistance / Self.zoomFactor)
        if mode == .wholeRoute { mode = .free }
        zoomStep += 1
        lastZoomFactor = 1 / Self.zoomFactor
        buttonTappedAt = now
    }

    mutating func ZoomOut(at now: Date) {
        followDistance = min(Self.maxFollowDistance, followDistance * Self.zoomFactor)
        if mode == .wholeRoute { mode = .free }
        zoomStep += 1
        lastZoomFactor = Self.zoomFactor
        buttonTappedAt = now
    }

    /// The map says the person panned or zoomed it by hand. Right after a camera button tap the map also says this
    /// when the next tap cuts its flight short, or when it stops following the phone's own location; then it is
    /// not the person, and the button's choice stays.
    mutating func StopFollowing(at now: Date) {
        if let buttonTappedAt, now.timeIntervalSince(buttonTappedAt) < Self.buttonMoveTime { return }
        mode = .free
    }

    /// A finger is on the map: unlike the map's own report, this is always the person, so the camera is freed at
    /// once, even right after a button tap. Waiting for the gesture to end let the next GPS reading pull the camera
    /// back under the finger, so the map seemed stuck on this phone's car.
    mutating func MovedByHand() {
        mode = .free
        buttonTappedAt = nil
        flightStartedAt = nil
    }

    /// Whether the camera is still flying to what the camera button or a tapped car chose. Meanwhile GPS readings
    /// must not send it after the car: MapKit restarts its flight from wherever it is at each new target, so the
    /// camera crept to the car over several seconds. A zoom is not a flight: the camera keeps following the car.
    func IsFlying(at now: Date) -> Bool {
        guard let flightStartedAt else { return false }
        return now.timeIntervalSince(flightStartedAt) < Self.buttonMoveTime
    }

    /// A tapped car takes the camera (this phone's own car is simply followed). With `nil` the card closed: the
    /// camera goes back to where it was, unless the person moved it since.
    mutating func Focus(on carID: UUID?, myCarID: UUID, at now: Date) {
        guard let carID else {
            if let carFocus, carFocus.focused == mode {
                mode = carFocus.before
                flightStartedAt = now
            }
            carFocus = nil
            return
        }
        let before = carFocus?.before ?? mode
        mode = carID == myCarID ? .followMyCar : .followCar(carID)
        flightStartedAt = now
        carFocus = (before: before, focused: mode)
    }
}

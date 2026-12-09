//
//  TripMapView+MapLayer.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 26/10/26.
//

import MapKit
import SwiftUI

extension TripMapView {
    /// The map itself: the route, the waypoints and every car, this phone's own one included. Its own view, so the
    /// screen's body stays small enough for the compiler.
    struct MapLayer: View {
        let viewModel: TripMapViewModel
        /// `false` hides the cars until the "Lez Go!" animation has opened the map.
        let showsCars: Bool
        /// Which way the map is turned, for the phone's compass button; `nil` on CarPlay, where the map may show
        /// nothing but the map (ADR 0023).
        let compassHeading: TripMapHeading?
        @State private var cameraPosition: MapCameraPosition = .automatic
        /// The cars as drawn: they follow `viewModel.carPins` with an animation, so a car glides to its new
        /// position instead of jumping there every second.
        @State private var carPins: [TripMapCarPin] = []
        /// Which way the map is turned, so the cars' direction pointers match the streets.
        @State private var mapHeading: Double = 0
        /// Where the camera is now, so the compass can turn the map back to north from right here.
        @State private var mapCamera: MapCamera?
        /// How much of the world the map shows across, and the map's viewport size, to scale and group car pins.
        @State private var visibleWidthInMetres = 0.0
        @State private var mapSize: CGSize = .zero
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        /// Cars closer than this on screen would overlap, in points.
        private static let groupDistance = 60.0
        /// The 3D tilt while following a car, like Waze's perspective down the road ahead.
        private static let followPitch = 60.0

        init(viewModel: TripMapViewModel, showsCars: Bool = true, compassHeading: TripMapHeading? = nil) {
            self.viewModel = viewModel
            self.showsCars = showsCars
            self.compassHeading = compassHeading
        }

        var body: some View {
            Map(position: $cameraPosition) {
                // Where another member who left the road is being sent. Dashed and in the colour of that car's
                // robot, so it never reads as this phone's own route.
                ForEach(viewModel.wayBacks) { wayBack in
                    MapPolyline(coordinates: wayBack.path.map(\.locationCoordinate))
                        .stroke(
                            wayBack.carColor.color,
                            style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round, dash: [10, 10])
                        )
                }

                // The group's route from the last car on, and this phone's own way back to it, in short pieces
                // (see `RouteLinePieces`). Every outline goes under every yellow stroke, so the joins do not show.
                ForEach(RouteLinePieceList()) { piece in
                    MapPolyline(coordinates: piece.coordinates)
                        .stroke(Color(.tripCard), style: RouteLineMapContent.Stroke(width: 16))
                }
                ForEach(RouteLinePieceList()) { piece in
                    MapPolyline(coordinates: piece.coordinates)
                        .stroke(Color(.brandYellow), style: RouteLineMapContent.Stroke(width: 8))
                }

                ForEach(viewModel.upcomingWaypoints) { waypoint in
                    Annotation(waypoint.name, coordinate: waypoint.coordinate.locationCoordinate, anchor: .bottom) {
                        TripMapWaypointPinView(waypoint: waypoint)
                            .scaleEffect(MarkerScale(), anchor: .bottom)
                    }
                }

                ForEach(CarGroups()) { group in
                    Annotation(group.pins[0].displayName, coordinate: group.coordinate.locationCoordinate) {
                        CarGroupMarker(
                            group: group,
                            viewModel: viewModel,
                            mapHeading: mapHeading,
                            mapPitch: mapCamera?.pitch ?? Self.followPitch
                        )
                        .scaleEffect(showsCars ? MarkerScale(carCount: group.pins.count) : 0)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.lezgo)
            // Apple's compass is Liquid Glass; the phone draws its own with the round map buttons (`TripMapCompass`).
            .mapControls {}
            .onMapCameraChange(frequency: .continuous) { context in
                mapHeading = context.camera.heading
                mapCamera = context.camera
                compassHeading?.Update(context.camera.heading)
                let metresPerMapPoint = 1 / MKMapPointsPerMeterAtLatitude(context.camera.centerCoordinate.latitude)
                visibleWidthInMetres = context.rect.width * metresPerMapPoint
            }
            .onChange(of: compassHeading?.northRequest) { PointNorth() }
            .onMapCameraChange(frequency: .onEnd) { context in
                // Panning or zooming by hand stops the camera from jumping back to the car every second.
                if cameraPosition.positionedByUser {
                    viewModel.StopFollowing()
                    // A camera button move cut short by the next tap stops wherever it was, even over the sea:
                    // finish the move to what the button chose.
                    if viewModel.cameraMode != .free { MoveCamera() }
                }
                let metresPerMapPoint = 1 / MKMapPointsPerMeterAtLatitude(context.camera.centerCoordinate.latitude)
                visibleWidthInMetres = context.rect.width * metresPerMapPoint
            }
            // A finger on the map frees the camera as the gesture starts, not when it ends: otherwise the next GPS
            // reading, a second later, moves the camera back under the finger and the map seems stuck on the car.
            // Simultaneous, so the map still pans, zooms and turns itself, and a car can still be tapped.
            .simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { _ in viewModel.MovedMapByHand() })
            .simultaneousGesture(MagnifyGesture().onChanged { _ in viewModel.MovedMapByHand() })
            .simultaneousGesture(RotateGesture().onChanged { _ in viewModel.MovedMapByHand() })
            .onGeometryChange(for: CGSize.self, of: \.size) { mapSize = $0 }
            .onAppear(perform: MoveCamera)
            .onChange(of: viewModel.myCoordinate) { GlideCamera() }
            .onChange(of: viewModel.myHeading) {
                if viewModel.cameraMode == .followMyCar { GlideCamera() }
            }
            .onChange(of: viewModel.camera.zoomStep) { ApplyZoom() }
            .onChange(of: viewModel.cameraMode) { MoveCamera() }
            .onChange(of: viewModel.route) { MoveCamera() }
            .onChange(of: viewModel.carPins, initial: true) {
                ShowCarPins()
                // A tapped car is followed as it moves, gliding with its robot.
                if case .followCar = viewModel.cameraMode { GlideCamera() }
            }
        }

        /// The yellow lines in short pieces: the group's route, and this phone's own way back to it while there is one.
        private func RouteLinePieceList() -> [RouteLine] {
            [(id: "route", path: viewModel.routeLine), (id: "wayBack", path: viewModel.myWayBack)].flatMap { line in
                RouteLinePieces.Split(line.path).enumerated().map { index, piece in
                    RouteLine(id: "\(line.id)-\(index)", path: piece)
                }
            }
        }

        private func CarGroups() -> [TripMapCarGroup] {
            let width = Double(mapSize.width)
            let metresPerPoint = width > 0 ? visibleWidthInMetres / width : 0
            return TripMapCarGroup.Make(pins: carPins, within: metresPerPoint * Self.groupDistance * MarkerScale())
        }

        private func MarkerScale(carCount: Int = 1) -> Double {
            TripMapCamera.MarkerScale(
                mapWidth: Double(mapSize.width),
                mapHeight: Double(mapSize.height),
                cameraDistance: mapCamera?.distance ?? viewModel.followDistance,
                carCount: carCount
            )
        }

        /// Moves the cars to their new positions over about the time between two updates, so they glide.
        private func ShowCarPins() {
            if reduceMotion {
                carPins = viewModel.carPins
            } else {
                withAnimation(.linear(duration: 1)) { carPins = viewModel.carPins }
            }
        }

        private func MoveCamera() {
            MoveCamera(animation: .easeInOut)
        }

        /// Keeps the camera on the moving car, gliding over the second until the next reading. Not while the camera
        /// is still flying to what a button or a tapped car chose: each new target restarts that flight, and the
        /// camera would creep to the car for seconds (`TripMapCamera.IsFlying`).
        private func GlideCamera() {
            guard viewModel.IsCameraFlying() == false else { return }
            MoveCamera(animation: .linear(duration: 1))
        }

        /// The compass: turns the map back to north. A camera turning with the car keeps following it, facing north.
        private func PointNorth() {
            let north: MapCameraPosition
            if cameraPosition.followsUserLocation {
                north = .userLocation(followsHeading: false, fallback: .automatic)
            } else if let mapCamera {
                north = .camera(MapCamera(
                    centerCoordinate: mapCamera.centerCoordinate,
                    distance: mapCamera.distance,
                    heading: 0,
                    pitch: mapCamera.pitch
                ))
            } else {
                return
            }
            if reduceMotion {
                cameraPosition = north
            } else {
                withAnimation(.easeInOut) { cameraPosition = north }
            }
        }

        private func ApplyZoom() {
            if viewModel.cameraMode != .free {
                MoveCamera()
            } else if let mapCamera {
                let distance = min(
                    max(mapCamera.distance * viewModel.camera.lastZoomFactor, TripMapCamera.minFollowDistance),
                    TripMapCamera.maxFollowDistance * 10
                )
                let zoomed = MapCamera(
                    centerCoordinate: mapCamera.centerCoordinate,
                    distance: distance,
                    heading: mapCamera.heading,
                    pitch: mapCamera.pitch
                )
                if reduceMotion {
                    cameraPosition = .camera(zoomed)
                } else {
                    withAnimation(.easeInOut) { cameraPosition = .camera(zoomed) }
                }
            }
        }

        private func MoveCamera(animation: Animation) {
            guard let target = CameraTarget() else { return }
            if reduceMotion {
                cameraPosition = target
            } else {
                withAnimation(animation) { cameraPosition = target }
            }
        }

        private func CameraTarget() -> MapCameraPosition? {
            switch viewModel.cameraMode {
            case .followMyCar:
                guard let myCoordinate = viewModel.myCoordinate else {
                    guard cameraPosition.followsUserLocation == false else { return nil }
                    return .userLocation(followsHeading: false, fallback: .automatic)
                }
                let camera = MapCamera(
                    centerCoordinate: myCoordinate.locationCoordinate,
                    distance: viewModel.followDistance,
                    heading: viewModel.myHeading,
                    pitch: Self.followPitch
                )
                return .camera(camera)
            case .wholeRoute:
                guard viewModel.route.isEmpty == false else { return nil }
                return .rect(RouteRect())
            case .followCar(let carID):
                guard let car = viewModel.carPins.first(where: { $0.id == carID }) else { return nil }
                // The map keeps its 3D tilt and turns to the car's heading.
                let camera = MapCamera(
                    centerCoordinate: car.coordinate.locationCoordinate,
                    distance: viewModel.followDistance,
                    heading: car.course ?? mapHeading,
                    pitch: Self.followPitch
                )
                return .camera(camera)
            case .free:
                return nil
            }
        }

        /// The smallest map rectangle around the route, with a margin so the end pins are not cut off.
        private func RouteRect() -> MKMapRect {
            let rect = viewModel.route
                .map { MKMapPoint($0.locationCoordinate) }
                .reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1, size: MKMapSize(width: 0, height: 0))) }
            return rect.insetBy(dx: -rect.width * 0.15, dy: -rect.height * 0.15)
        }
    }
}

extension TripMapView.MapLayer {
    /// A car on its own or a card of cars close together. It reads the tapped car from the view model itself: the map
    /// keeps an annotation's view while its group is unchanged, so a value passed in would not redraw the glow.
    struct CarGroupMarker: View {
        let group: TripMapCarGroup
        let viewModel: TripMapViewModel
        let mapHeading: Double
        var mapPitch: Double = 60

        var body: some View {
            if group.pins.count == 1 {
                let pin = group.pins[0]
                Button { viewModel.SelectCar(pin.id) } label: {
                    TripMapCarPinView(
                        pin: pin,
                        isSelected: pin.id == viewModel.selectedCarID,
                        // While following this car, the camera turns with it and the car always looks straight ahead.
                        mapHeading: pin.isMe && viewModel.cameraMode == .followMyCar
                            ? (pin.course ?? mapHeading)
                            : mapHeading,
                        mapPitch: mapPitch
                    )
                }
                .buttonStyle(.plain)
            } else {
                TripMapCarGroupView(group: group, selectedID: viewModel.selectedCarID, onSelect: viewModel.SelectCar)
            }
        }
    }
}

extension TripMapView.MapLayer {
    /// One piece of a yellow line on the map, named so the map keeps drawing it as the same piece while it changes.
    struct RouteLine: Identifiable {
        let id: String
        let coordinates: [CLLocationCoordinate2D]

        init(id: String, path: [Coordinate]) {
            self.id = id
            coordinates = path.map(\.locationCoordinate)
        }
    }
}

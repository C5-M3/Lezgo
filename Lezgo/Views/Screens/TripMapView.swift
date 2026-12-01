//
//  TripMapView.swift
//  Lezgo
//
//  Created by Nathan Sudiara on 26/10/26.
//

import SwiftUI

/// The trip map (Trip Started screen): the shared route, its waypoints and every car, with the next turn on top
/// and a sheet at the bottom, as in Apple Maps.
struct TripMapView: View {
    @State private var viewModel: TripMapViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Environment(\.dismiss) private var dismiss
    /// Where CarPlay finds this map, to mirror it while it is on screen (ADR 0023).
    @Environment(\.activeTripMap) private var activeTripMap
    /// While CarPlay is connected the car shows the map, and the phone shows the On the Go list instead (ADR 0034).
    @Environment(\.carPlaySession) private var carPlaySession
    /// Whether the bottom card is pulled up. It starts collapsed, so End Trip and Exit Trip are out of reach while
    /// driving.
    @State private var isSheetExpanded = false
    /// Which way the map is turned, for the compass button.
    @State private var mapHeading = TripMapHeading()
    /// The planner on screen; `nil` while it is closed.
    @State private var presentedEditRoute: EditRouteViewModel?
    /// The yellow "Lez Go!" animation is on top of the map.
    @State private var showsStartIntro: Bool
    /// The cards, the cars and the map buttons are in place; during the animation they wait out of sight.
    @State private var isTripScreenRevealed: Bool
    /// `false` until the robot has landed: while the cover slides up, the yellow does not yet reach the top of the
    /// screen, and the map would show there.
    @State private var isMapVisible: Bool
    /// The map starts a little zoomed in behind the animation and settles as the camera goes through the O.
    @State private var mapScale: Double
    /// Global map frame, top-card bottom edge, and sheet top; until measured the fallback keeps the old 140 inset.
    @State private var insetTracker = InsetTracker()
    @State private var topCardsBottom: CGFloat?
    @State private var bottomControlsMaxY: CGFloat = 0
    /// Returns to Home once the map closes; `nil` dismisses the map.
    private let onClose: (() -> Void)?
    /// Opens the Trip Room with the trip back in `LOBBY` after a New Destination; `nil` hides "New Destination".
    private let onReturnToTripRoom: ((TripSession) -> Void)?

    init(
        viewModel: TripMapViewModel,
        onClose: (() -> Void)? = nil,
        onReturnToTripRoom: ((TripSession) -> Void)? = nil
    ) {
        _viewModel = State(initialValue: viewModel)
        _showsStartIntro = State(initialValue: viewModel.showsStartIntro)
        _isTripScreenRevealed = State(initialValue: viewModel.showsStartIntro == false)
        _isMapVisible = State(initialValue: viewModel.showsStartIntro == false)
        _mapScale = State(initialValue: viewModel.showsStartIntro ? 1.32 : 1)
        self.onClose = onClose
        self.onReturnToTripRoom = onReturnToTripRoom
    }

    var body: some View {
        // A container that stays the same when its content changes, so `onAppear` and `onDisappear` below do not run
        // when CarPlay connects: they would take the trip out of `ActiveTripMap` and CarPlay would lose it (ADR 0034).
        ZStack {
            if carPlaySession.isConnected {
                TripMapOnTheGoView(viewModel: viewModel)
            } else {
                MapContent()
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                        insetTracker.UpdateMapFrame($0)
                    }
            }
        }
        .overlay { DialogLayer(viewModel: viewModel, close: Close) }
        .overlay {
            if showsStartIntro {
                TripStartIntroView()
                    .ignoresSafeArea()
                    // The cards come in just before the yellow has gone, and must already answer a tap.
                    .allowsHitTesting(isTripScreenRevealed == false)
                    .transition(.opacity)
            }
        }
        .background { (showsStartIntro ? Color(.brandYellow) : Color(.tripCard)).ignoresSafeArea() }
        // The hi-fi trip screen is dark in light and dark mode: it is read at a glance on the road.
        .environment(\.colorScheme, .dark)
        .fullScreenCover(item: $presentedEditRoute, onDismiss: viewModel.CloseEditRoute) { editRoute in
            EditRouteView(viewModel: editRoute, onClose: viewModel.CloseEditRoute)
        }
        .onChange(of: viewModel.editRoute?.id) {
            presentedEditRoute = viewModel.editRoute
        }
        .task { await viewModel.Start() }
        .onAppear { activeTripMap.Show(viewModel) }
        .onDisappear {
            activeTripMap.Hide(viewModel)
            viewModel.sound.Stop()
            LezgoShortcuts.RefreshCarNames()
        }
        // Siri learns the cars' names, so "Where's Budi in Lezgo" works (US-08).
        .onChange(of: viewModel.siriCarNames, initial: true) {
            LezgoShortcuts.RefreshCarNames()
        }
        .task { await PlayStartIntro() }
        .task(id: viewModel.selectedCarID) { await viewModel.TrackSelectedCar() }
        .onChange(of: viewModel.selectedCarID) {
            // A car tapped: the card goes down so the car shows on the map.
            if viewModel.selectedCarID != nil { isSheetExpanded = false }
        }
        .onChange(of: viewModel.arrivalCard) {
            // Arriving is when the driver chooses what is next, so the card comes up with the choices. When the
            // arrival card goes away, the red button must go out of reach again while the car is on the road.
            isSheetExpanded = viewModel.arrivalCard != nil
        }
        .onChange(of: viewModel.closeReason) {
            // Leaving on purpose needs no message: go straight back to Home.
            if viewModel.closeReason == .exited || viewModel.closeReason == .ended { Close() }
            if let session = viewModel.tripRoomSession { onReturnToTripRoom?(session) }
        }
    }

    /// The map with the turn card on top and the sheet at the bottom, as in Apple Maps.
    private func MapContent() -> some View {
        // The map closes the car status on a tap (below) but is not a button, so it gets no button trait;
        // VoiceOver closes it with its Close button or the escape gesture instead.
        // swiftlint:disable:next accessibility_trait_for_button
        MapLayer(viewModel: viewModel, showsCars: isTripScreenRevealed, compassHeading: mapHeading)
            .safeAreaPadding(.top, AttributionInset.topClearance)
            // Spacing supplies the 12 pt gap, the spacer height the overlap, so the spacer top meets the sheet top.
            .safeAreaInset(edge: .bottom, spacing: AttributionInset.gap) {
                Color.clear
                    .frame(
                        height: AttributionInset.SpacerHeight(
                            mapBottom: insetTracker.mapFrame.maxY,
                            sheetTop: insetTracker.sheetTop
                        )
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .accessibilityIdentifier("TripMapAttributionInset")
            }
            .scaleEffect(mapScale)
            .opacity(isMapVisible ? 1 : 0)
            // Tapping the map anywhere but a car closes the car status.
            .onTapGesture { viewModel.SelectCar(nil) }
            .overlay(alignment: .top) {
                if isTripScreenRevealed {
                    TopCards(viewModel: viewModel)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.frame(in: .global).maxY
                        } action: { topCardsBottom = $0 }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("TripMapTopCards")
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottom) {
                if isTripScreenRevealed {
                    BottomOverlay()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
    }

    private func BottomOverlay() -> some View {
        let bottomEdge = bottomControlsMaxY > 0 ? bottomControlsMaxY : insetTracker.mapFrame.maxY
        let controlsContext = CameraControlsContext(
            mapFrame: insetTracker.mapFrame,
            topCardsBottom: topCardsBottom,
            bottomEdge: bottomEdge,
            isSheetExpanded: isSheetExpanded,
            isAccessibilityTextSize: dynamicTypeSize.isAccessibilitySize,
            showsCompass: mapHeading.isTurned
        )
        let showsCameraControls = AttributionInset.ShouldShowCameraControls(controlsContext)
        let overlapsTopCards = AttributionInset.ControlsOverlapTopCards(mapWidth: insetTracker.mapFrame.width)
        let controlsClearance = (showsCameraControls && overlapsTopCards)
            ? AttributionInset.ControlsClearance(showsCompass: mapHeading.isTurned)
            : 0
        return BottomControls(
            viewModel: viewModel, mapHeading: mapHeading, onNewDestination: NewDestinationAction(),
            isSheetExpanded: $isSheetExpanded, showsCameraControls: showsCameraControls,
            maxSheetHeight: AttributionInset.MaxSheetHeight(
                mapFrame: insetTracker.mapFrame,
                topCardsBottom: topCardsBottom,
                bottomEdge: bottomEdge,
                controlsClearance: controlsClearance
            ),
            onSheetTopChange: UpdateSheetTop, onBottomEdgeChange: { bottomControlsMaxY = $0 })
    }

    /// Brings in the map at the right moments of the animation, then removes the yellow.
    private func PlayStartIntro() async {
        guard showsStartIntro else { return }
        if reduceMotion {
            await TripStartIntro.RunSteps([
                TripStartIntro.Step(at: 1) {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        isMapVisible = true
                        mapScale = 1
                        isTripScreenRevealed = true
                        showsStartIntro = false
                    }
                }
            ])
            return
        }
        await TripStartIntro.RunSteps([
            // The hole opens just before the robot leaves, so the map must be there by then.
            TripStartIntro.Step(at: TripStartIntro.robotLeaves - 0.2) { isMapVisible = true },
            TripStartIntro.Step(at: TripStartIntro.mapSettles) {
                withAnimation(.easeOut(duration: 0.9)) { mapScale = 1 }
            },
            TripStartIntro.Step(at: TripStartIntro.mapReveals) {
                withAnimation(.spring(duration: 0.5, bounce: 0.3)) { isTripScreenRevealed = true }
            },
            TripStartIntro.Step(at: TripStartIntro.duration) { showsStartIntro = false }
        ])
    }

    private func Close() {
        if let onClose { onClose() } else { dismiss() }
    }

    /// "New Destination" shows only where the screen that opened the map can take everyone back to the Trip Room.
    private func NewDestinationAction() -> (() -> Void)? {
        guard onReturnToTripRoom != nil else { return nil }
        return viewModel.RequestNewDestination
    }

    private func UpdateSheetTop(_ top: CGFloat) {
        let state = SheetAnimationState(
            isSheetExpanded: isSheetExpanded,
            selectedCarID: viewModel.selectedCarID,
            hasArrivalCard: viewModel.arrivalCard != nil,
            canEditRoute: viewModel.canEditRoute,
            canMarkArrived: viewModel.canMarkArrived,
            hasDestination: viewModel.destinationName != nil
        )
        let shouldAnimate = insetTracker.ShouldAnimateSheetTop(for: state)
        let animation = shouldAnimate ? Animation.lezgoPanel.Respecting(reduceMotion: reduceMotion) : nil
        withAnimation(animation) { insetTracker.sheetTop = top }
    }
}

extension TripMapView {
    /// The next turn and any notices, above the map.
    struct TopCards: View {
        let viewModel: TripMapViewModel
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.verticalSizeClass) private var verticalSizeClass

        var body: some View {
            VStack(alignment: .trailing) {
                // After arriving there is no next turn, so the card counts who is there; a leader alone has nobody to
                // count, so no card. While a new route is on its way, the card says so instead of showing a turn that
                // no longer fits.
                if let arrivalProgress = viewModel.arrivalProgress {
                    if arrivalProgress.isAlone == false {
                        TripMapArrivalTopCard(progress: arrivalProgress)
                            .transition(.opacity)
                    }
                } else if viewModel.isRerouting {
                    TripMapTurnCard.Rerouting(isLeader: viewModel.isLeader)
                        .transition(.opacity)
                } else if let guidance = viewModel.guidance {
                    TripMapTurnCard(guidance: guidance)
                        .transition(.opacity)
                }
                if viewModel.isLocationImprecise {
                    PreciseLocationNotice()
                        .transition(.opacity)
                } else if viewModel.isConnectionLost {
                    ConnectionLostNotice()
                        .transition(.opacity)
                }
                if let notice = viewModel.noticeBanner {
                    TripMapNoticeBanner(
                        notice: notice,
                        timeLeft: viewModel.guidance?.timeLeft,
                        onClose: { viewModel.DismissNotice(notice) }
                    )
                    .transition(.opacity)
                } else if let alertBanner = viewModel.alertBanner {
                    // A fade, not a slide: sliding in, the banner would pass behind the turn card.
                    TripMapAlertBanner(banner: alertBanner, onClose: viewModel.DismissAlertBanner)
                        .accessibilityIdentifier("TripMapAlertBanner")
                        .transition(.opacity)
                }
            }
            // In landscape the cards stay beside the map instead of stretching across it.
            .frame(maxWidth: AttributionInset.maxCardWidth)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, AttributionInset.horizontalPadding)
            .padding(.top, verticalSizeClass == .compact ? 8 : 0)
            .animation(Animation.lezgoSwap.Respecting(reduceMotion: reduceMotion), value: Shown())
            .animation(Animation.lezgoSwap.Respecting(reduceMotion: reduceMotion), value: viewModel.alertBanner)
            .animation(Animation.lezgoSwap.Respecting(reduceMotion: reduceMotion), value: viewModel.noticeBanner)
        }

        /// Which cards are on screen, so one animation covers every card coming, going or swapping.
        private func Shown() -> [Bool] {
            [
                viewModel.arrivalProgress == nil, viewModel.isRerouting, viewModel.guidance == nil,
                viewModel.isLocationImprecise, viewModel.isConnectionLost
            ]
        }
    }

    /// The round map buttons and the card under them, which move up together as the card opens.
    struct BottomControls: View {
        let viewModel: TripMapViewModel
        let mapHeading: TripMapHeading
        let onNewDestination: (() -> Void)?
        @Binding var isSheetExpanded: Bool
        let showsCameraControls: Bool
        let maxSheetHeight: CGFloat?
        let onSheetTopChange: (CGFloat) -> Void
        let onBottomEdgeChange: (CGFloat) -> Void

        var body: some View {
            VStack(alignment: .trailing, spacing: AttributionInset.cameraControlsSpacing) {
                if showsCameraControls {
                    TripMapCameraControls(
                        mapHeading: mapHeading, cameraMode: viewModel.cameraMode,
                        isMuted: viewModel.sound.isMuted, toggleMute: viewModel.sound.ToggleMute,
                        toggleCamera: viewModel.ToggleCamera
                    )
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("TripMapCameraControls")
                }
                TripMapSheet(
                    viewModel: viewModel, onNewDestination: onNewDestination,
                    isExpanded: $isSheetExpanded, maxHeight: maxSheetHeight, onTopChange: onSheetTopChange
                )
                    .frame(maxWidth: AttributionInset.maxCardWidth)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, AttributionInset.horizontalPadding)
            .padding(.bottom, AttributionInset.bottomPadding)
            // Keeps BottomControls anchored to the screen bottom so .safeAreaInset does not push it into a loop.
            .ignoresSafeArea(edges: .bottom)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { onBottomEdgeChange($0) }
        }
    }
}

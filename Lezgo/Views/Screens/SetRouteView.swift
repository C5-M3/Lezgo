//
//  SetRouteView.swift
//  Lezgo
//
//  Created by Farrell Sudjatmiko on 05/11/26.
//

import MapKit
import SwiftUI

struct SetRouteView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.tripService) var tripService
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    /// `false` while Set Route is built ahead on Home, hidden, or still wiping in or out.
    @Environment(\.canRaiseKeyboard) private var canRaiseKeyboard
    @Environment(\.scenePhase) private var scenePhase

    /// Whether this screen may use the location now: only while it is shown with the app in front. Set Route is
    /// built hidden on Home ahead of time, and both the GPS and the map's user dot (MapKit starts the GPS for it)
    /// would otherwise run on Home and on with the app in the background, with the location arrow showing.
    static func WantsLocation(isShown: Bool, scenePhase: ScenePhase) -> Bool {
        isShown && scenePhase == .active
    }

    var wantsLocation: Bool {
        Self.WantsLocation(isShown: canRaiseKeyboard, scenePhase: scenePhase)
    }
    @State var viewModel: MapViewModel
    @State var isShowingBackConfirmation: Bool = false
    @State var activeMapSession: TripSession?
    @State var isStopsExpanded: Bool = false
    /// Where the map sits on screen, so the cards' frames can be turned into map insets.
    @State var mapFrame: CGRect = .zero
    /// The bottom edge of the back button and route card, measured on every layout.
    @State var routeControlsBottom: CGFloat = 0
    /// The bottom edge of the route card while it shows its collapsed rows. The route is framed below this, so
    /// opening the stop list or the search does not move the map.
    @State var collapsedRouteControlsBottom: CGFloat = 0
    /// The top edge of the metrics card.
    @State var metricsCardTop: CGFloat = 0

    let title: LocalizedStringResource
    let saveTitle: LocalizedStringResource
    let onBack: (() -> Void)?
    let onNext: (() -> Void)?
    let onTripCreated: ((TripSession) -> Void)?
    let onDismiss: (() -> Void)?
    let isBackDisabled: Bool
    let isNextDisabled: Bool
    /// `true` while a caller saves the route itself, like Edit Route; Save shows progress meanwhile.
    let isSaving: Bool
    let isStartPointLocked: Bool

    init(
        viewModel: MapViewModel = MapViewModel(),
        title: LocalizedStringResource = "Plan the route",
        saveTitle: LocalizedStringResource = "Save",
        onBack: (() -> Void)? = nil,
        onNext: (() -> Void)? = nil,
        onTripCreated: ((TripSession) -> Void)? = nil,
        onDismiss: (() -> Void)? = nil,
        isBackDisabled: Bool = false,
        isNextDisabled: Bool = false,
        isSaving: Bool = false,
        isStartPointLocked: Bool = false
    ) {
        _viewModel = State(initialValue: viewModel)
        self.title = title
        self.saveTitle = saveTitle
        self.onBack = onBack
        self.onNext = onNext
        self.onTripCreated = onTripCreated
        self.onDismiss = onDismiss
        self.isBackDisabled = isBackDisabled
        self.isNextDisabled = isNextDisabled
        self.isSaving = isSaving
        self.isStartPointLocked = isStartPointLocked
    }

    var body: some View {
        ZStack {
            // The map only fills the screen. Its safe area padding follows the cards, which can add up to more than
            // the space above the keyboard; as a sibling it made the screen that tall and it slid up under the
            // status bar.
            Color.clear
                .overlay { mapSection }
                .ignoresSafeArea()

            if viewModel.isSearching {
                Color.black.opacity(0.82)
                    .ignoresSafeArea()
                    .transition(.opacity)
            } else {
                mapVignetteOverlay
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            VStack(spacing: 12) {
                VStack(spacing: 12) {
                    topNavigationBar

                    routePlanCardView
                }
                .fullScreenCover(isPresented: isShowingMapPicker) {
                    if let picker = viewModel.mapPicker {
                        MapPickerView(
                            viewModel: picker,
                            onConfirm: viewModel.ConfirmMapPick,
                            onClose: viewModel.CancelMapPick
                        )
                    }
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).maxY
                } action: { bottom in
                    routeControlsBottom = bottom
                    RememberCollapsedRouteControls()
                }

                if viewModel.isSearching {
                    suggestionsListView
                } else {
                    Spacer()

                    if isShowingMetricsCard {
                        metricsBottomCardView
                            .onGeometryChange(for: CGFloat.self) { proxy in
                                proxy.frame(in: .global).minY
                            } action: { top in
                                metricsCardTop = top
                            }
                    }
                }
            }
        }
        // The card keeps its height when the search opens or closes, so no new measurement may follow.
        .onChange(of: viewModel.isSearching) { RememberCollapsedRouteControls() }
        .onChange(of: isStopsExpanded) { RememberCollapsedRouteControls() }
        .confirmDialog(
            isPresented: $isShowingBackConfirmation,
            title: Text("Discard Changes?"),
            message: Text("Going back will clear your selected destination and route planning"),
            cancelTitle: "Cancel",
            confirmTitle: "Discard",
            isDestructive: true,
            onConfirm: HandleBack
        )
        .confirmDialog(
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            ),
            title: Text("Notice"),
            message: Text(verbatim: viewModel.errorMessage ?? ""),
            cancelTitle: nil,
            confirmTitle: "OK",
            onConfirm: { }
        )
        .fullScreenCover(
            item: $viewModel.createdSession,
            onDismiss: HandleTripRoomDismissed,
            content: { session in
                tripRoomCover(session: session)
            }
        )
        .onAppear {
            viewModel.onAppear()
        }
        .onChange(of: wantsLocation, initial: true) { _, wantsLocation in
            if wantsLocation {
                viewModel.StartLocation()
            } else {
                viewModel.StopLocation()
            }
        }
        .onDisappear { viewModel.StopLocation() }
    }
}

// MARK: - Subviews

private extension SetRouteView {
    /// The map picker opens over the search; closing it any way, even by swiping, leaves the route as it was.
    var isShowingMapPicker: Binding<Bool> {
        Binding(
            get: { viewModel.mapPicker != nil },
            set: { if !$0 { viewModel.CancelMapPick() } }
        )
    }

    var topNavigationBar: some View {
        HStack {
            RoundBackButton(action: HandleBackButtonTapped)
                .disabled(isBackDisabled)

            Spacer()

            Text(navigationTitleText)
                .font(.lezgoPageTitle)
                .foregroundStyle(.white)

            Spacer()

            Color.clear
                .frame(width: 44, height: 44)
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
    }

    var navigationTitleText: LocalizedStringResource {
        if viewModel.isSearching {
            return "Route Plan"
        } else {
            return title
        }
    }

    var routePlanCardView: some View {
        @Bindable var boundViewModel = viewModel
        return RoutePlanCard(
            startPoint: viewModel.startPoint,
            destinations: viewModel.destinations,
            activeSelection: viewModel.activeSelectionSheet,
            searchQuery: $boundViewModel.searchQuery,
            isStartPointLocked: isStartPointLocked,
            isStopsExpanded: $isStopsExpanded,
            onSelectPointForEditing: { selection in
                viewModel.activeSelectionSheet = selection
                if case .destination(let index) = selection, index < viewModel.destinations.count {
                    viewModel.searchQuery = viewModel.destinations[index].name
                    viewModel.onSearchQueryChanged(viewModel.searchQuery)
                } else if selection == .start, let start = viewModel.startPoint,
                          start.name != String(localized: .waypointCurrentLocation) {
                    viewModel.searchQuery = start.name
                    viewModel.onSearchQueryChanged(viewModel.searchQuery)
                } else {
                    viewModel.searchQuery = ""
                    viewModel.onSearchQueryChanged("")
                }
            },
            onClearSearch: {
                viewModel.searchQuery = ""
                viewModel.searchService.updateQueryFragment("")
            },
            onAddDestination: {
                viewModel.addDestination()
            },
            onRemoveDestination: { index in
                viewModel.removeDestination(at: index)
            },
            onMoveDestination: { fromOffsets, toOffset in
                viewModel.moveDestination(fromOffsets: fromOffsets, toOffset: toOffset)
            }
        )
        .onChange(of: viewModel.searchQuery) { _, newValue in
            if viewModel.isSearching {
                viewModel.onSearchQueryChanged(newValue)
            }
        }
    }

    var suggestionsListView: some View {
        RouteSearchSuggestionsList(
            searchResults: viewModel.searchService.searchResults,
            isSearching: viewModel.searchService.isSearching,
            searchQuery: viewModel.searchQuery,
            selectionType: viewModel.activeSelectionSheet,
            userLocation: viewModel.locationService.userLocation,
            onSelectCurrentLocation: {
                viewModel.selectCurrentLocationAsStart()
            },
            onChooseOnMap: {
                viewModel.StartPickingOnMap()
            },
            onSelectResult: { result in
                viewModel.selectSearchResult(result)
            }
        )
        .transition(.opacity)
    }

    var metricsBottomCardView: some View {
        RouteMetricsBottomCard(
            duration: viewModel.totalDuration,
            distance: viewModel.totalDistance,
            destinationCount: viewModel.destinations.count,
            hasIntermediateStops: viewModel.destinations.count > 1,
            isLoadingRoute: viewModel.isLoadingRoute,
            canSave: canSaveRoute,
            isSaving: isShowingSaveProgress,
            saveTitle: saveTitle,
            onSave: HandleSave
        )
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    var canSaveRoute: Bool {
        if isNextDisabled { return false }
        if onNext != nil { return viewModel.MakeTripPlan() != nil }
        return viewModel.canCreateTrip
    }
}

// MARK: - Actions & Navigation

extension SetRouteView {
    /// Creating a trip saves in the planner; Edit Route saves in its own view model.
    var isShowingSaveProgress: Bool {
        viewModel.isCreatingTrip || viewModel.createTask != nil || isSaving
    }

    func HandleBackButtonTapped() {
        if viewModel.isSearching {
            if !viewModel.destinations.isEmpty {
                withAnimation(Animation.lezgoSwap.Respecting(reduceMotion: reduceMotion)) {
                    viewModel.closeSearch()
                }
                return
            }
        }

        if viewModel.hasPlanChanges {
            isShowingBackConfirmation = true
        } else {
            HandleBack()
        }
    }

    func HandleBack() {
        viewModel.CancelCreateTrip()
        viewModel.clearDestinationSearch()
        if let onBack {
            onBack()
        } else if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }

    func HandleSave() {
        if let onNext {
            onNext()
        } else {
            // A repeated Save while a create is pending is ignored (review r3-4).
            guard viewModel.canCreateTrip else { return }
            viewModel.createTask = viewModel.StartCreateTrip(using: tripService) { session in
                if let onTripCreated {
                    viewModel.createdSession = nil
                    onTripCreated(session)
                }
            }
        }
    }

    func HandleTripRoomDismissed() {
        viewModel.createdSession = nil
        HandleBack()
    }
}

#Preview("Route Plan") {
    SetRouteView()
}

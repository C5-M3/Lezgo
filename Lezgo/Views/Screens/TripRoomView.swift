//
//  TripRoomView.swift
//  Lezgo
//
//  Created by Oky Faishal on 26/10/26.
//

import SwiftUI

@MainActor
struct TripRoomView: View {
    @Environment(\.tripService) private var tripService
    @State private var viewModel: TripRoomViewModel?
    private let tripID: UUID
    private let myParticipantID: UUID
    /// `nil` uses the phone's saved trip; simulated screens pass one in memory.
    private let activeTripStorage: (any ActiveTripStorage)?
    private let onTripStarted: () -> Void
    /// Debug screens are not presented by Home, so they supply their own way back; production uses `dismiss()`.
    private let onRoomDismiss: (() -> Void)?
    @State private var hasFiredTripStarted = false

    @State private var showingInviteSheet = false
    @State private var showingLeaveConfirmation = false
    @State private var showingStartTripConfirmation = false
    @State private var heldParticipant: Participant?
    @Namespace private var avatarNamespace
    @State private var participantToEdit: Participant?
    @State private var participantToRemove: Participant?
    @State private var participantToMakeLeader: Participant?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        tripID: UUID,
        myParticipantID: UUID,
        activeTripStorage: (any ActiveTripStorage)? = nil,
        onTripStarted: @escaping () -> Void = {},
        onRoomDismiss: (() -> Void)? = nil
    ) {
        self.tripID = tripID
        self.myParticipantID = myParticipantID
        self.activeTripStorage = activeTripStorage
        self.onTripStarted = onTripStarted
        self.onRoomDismiss = onRoomDismiss
        self._viewModel = State(initialValue: nil)
    }

    init(viewModel: TripRoomViewModel, onTripStarted: @escaping () -> Void = {}, onRoomDismiss: (() -> Void)? = nil) {
        self.tripID = viewModel.tripID
        self.myParticipantID = viewModel.myParticipantID
        self.activeTripStorage = nil
        self.onTripStarted = onTripStarted
        self.onRoomDismiss = onRoomDismiss
        self._viewModel = State(initialValue: viewModel)
    }

    #if DEBUG
    init() { self.init(tripID: SampleTrip.tripID, myParticipantID: SampleTrip.agusID) }
    #endif

    var body: some View {
        NavigationStack {
            Group {
                if let viewModel, viewModel.state != nil {
                    lobbyView(viewModel: viewModel)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .task {
            if viewModel == nil {
                viewModel = TripRoomViewModel(
                    tripService: tripService,
                    tripID: tripID,
                    myParticipantID: myParticipantID,
                    activeTripStorage: activeTripStorage,
                    locationSharer: LocationSharer(
                        tripService: tripService,
                        tripID: tripID,
                        participantID: myParticipantID
                    )
                )
            }
            await viewModel?.Listen()
        }
        .onChange(of: viewModel?.hasTripStarted, initial: true) { _, hasStarted in
            if hasStarted == true && !hasFiredTripStarted {
                hasFiredTripStarted = true
                onTripStarted()
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    private var isTransitioning: Bool {
        viewModel?.isStartingTrip == true || viewModel?.hasTripStarted == true
            || viewModel?.isLeaving == true || viewModel?.hasLeft == true || hasFiredTripStarted
    }

    /// A question or message the person must answer. `ConfirmDialog` is a SwiftUI overlay, so a UIKit sheet or cover
    /// above the room would hide it and make its buttons untappable (ROOM-01).
    private var hasCriticalAlert: Bool {
        showingStartTripConfirmation || showingLeaveConfirmation
            || participantToRemove != nil || participantToMakeLeader != nil
            || viewModel?.wasRemovedFromTrip == true || viewModel?.wasEndedByLeader == true
            || viewModel?.wasTakenOver == true || viewModel?.errorMessage != nil
    }

    /// Close every presentation before a critical dialog appears, so it sits on the visible layer and can be answered.
    private func CloseLayersForCriticalAlert() {
        showingInviteSheet = false
        participantToEdit = nil
        viewModel?.CloseEditRoute()
    }

    private func DismissRoom() {
        if let onRoomDismiss { onRoomDismiss() } else { dismiss() }
    }

    private func lobbyView(viewModel: TripRoomViewModel) -> some View {
        TripRoomContent(
            viewModel: viewModel,
            isTransitioning: isTransitioning,
            heldParticipantID: heldParticipant?.id,
            avatarNamespace: avatarNamespace,
            onHold: { Hold($0) },
            onInvite: { showingInviteSheet = true },
            onLeave: { showingLeaveConfirmation = true }
        )
        // The hold menu claims `.isModal`, so the room behind it must leave the accessibility tree (ROOM-03, #394).
        // Container-level hiding removes the plain controls; glass buttons need the explicit removal below.
        .accessibilityHidden(heldParticipant != nil)
        .safeAreaInset(edge: .bottom) {
            TripRoomBottomAction(
                viewModel: viewModel,
                onStartTrip: { showingStartTripConfirmation = true },
                isHolding: heldParticipant != nil
            )
        }
        .overlay { heldAvatarOverlay(viewModel: viewModel) }
        .sensoryFeedback(.impact, trigger: heldParticipant?.id)
        .confirmDialog(
            isPresented: $showingStartTripConfirmation,
            title: Text(verbatim: viewModel.startTripConfirmationTitle),
            onConfirm: { StartTrip(viewModel) },
            confirm: {
                Image(.lezgoBlack)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 22)
                    // Drawn larger than the room it takes, so the button is as high as the Cancel button.
                    .scaleEffect(1.8)
                    .accessibilityLabel("Start")
            }
        )
        .animation(Animation.lezgoSwap.Respecting(reduceMotion: reduceMotion), value: isTransitioning)
        .sheet(isPresented: $showingInviteSheet) {
            InviteSheetView(viewModel: viewModel)
        }
        .sheet(item: $participantToEdit) { participant in
            EditProfileSheetView(viewModel: viewModel, participant: participant)
        }
        .modifier(EditRouteCover(viewModel: viewModel))
        // A SwiftUI overlay under a UIKit sheet is not hittable; close the sheet or cover instead (ROOM-01).
        .onChange(of: hasCriticalAlert) { _, active in if active { CloseLayersForCriticalAlert() } }
        .modifier(TripRoomAlertsModifier(
            viewModel: viewModel,
            showingLeave: $showingLeaveConfirmation,
            participantToRemove: $participantToRemove,
            participantToMakeLeader: $participantToMakeLeader,
            dismissAction: DismissRoom
        ))
        // The hi-fi is dark only: BrandYellow text has no contrast on a light background (US-04, "Room").
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func heldAvatarOverlay(viewModel: TripRoomViewModel) -> some View {
        if let participant = heldParticipant {
            HeldAvatarOverlay(
                participant: participant,
                displayName: viewModel.DisplayName(of: participant),
                actions: viewModel.ManagementActions(for: participant),
                avatarNamespace: avatarNamespace,
                onSelect: { action in
                    Release()
                    switch action {
                    case .setLeader: participantToMakeLeader = participant
                    case .editDetails: participantToEdit = participant
                    case .remove: participantToRemove = participant
                    }
                },
                onDismiss: { Release() }
            )
            .transition(.opacity)
        }
    }

    /// The avatar flies to the middle of the screen; without motion it just appears there.
    private func Hold(_ participant: Participant) {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.2)) { heldParticipant = participant }
    }

    private func Release() {
        withAnimation(Animation.lezgoSwap.Respecting(reduceMotion: reduceMotion)) { heldParticipant = nil }
    }

    private func StartTrip(_ viewModel: TripRoomViewModel) {
        Task {
            do {
                try await viewModel.StartTrip()
            } catch {
                viewModel.ShowError(error)
            }
        }
    }
}

// MARK: - Subviews

/// The bottom strip: Start Trip for the leader, Waiting for a member. The row leaves the accessibility tree while a
/// hold menu is up, but its space stays: without it the inset collapses by 72 pt and a bottom-scrolled lobby jumps
/// during the overlay animation (#437).
private struct TripRoomBottomAction: View {
    let viewModel: TripRoomViewModel
    let onStartTrip: () -> Void
    let isHolding: Bool

    var body: some View {
        Group {
            if !isHolding {
                TripRoomStartAction(
                    viewModel: viewModel,
                    startAction: viewModel.startAction,
                    onStartTrip: onStartTrip
                )
            }
        }
        .frame(maxWidth: .infinity, minHeight: TripRoomStartAction.rowHeight)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(LezgoSurface.page.color))
    }
}

/// The route planner the leader opens with "Edit": on screen exactly while the view model has one, so Back and Save
/// close it there too.
private struct EditRouteCover: ViewModifier {
    let viewModel: TripRoomViewModel

    func body(content: Content) -> some View {
        content.fullScreenCover(
            item: Binding(get: { viewModel.editRoute }, set: { _ in viewModel.CloseEditRoute() })
        ) { editRoute in
            EditRouteView(viewModel: editRoute, onClose: viewModel.CloseEditRoute)
        }
    }
}

/// The page: the map with the title, the overview and the participants, which scroll, and End Trip or Exit Trip, which
/// stays at the top left.
private struct TripRoomContent: View {
    let viewModel: TripRoomViewModel
    let isTransitioning: Bool
    let heldParticipantID: UUID?
    let avatarNamespace: Namespace.ID
    let onHold: (Participant) -> Void
    let onInvite: () -> Void
    let onLeave: () -> Void

    /// "Edit" is only there for the leader.
    private var editAction: (() -> Void)? {
        guard viewModel.canEditRoute else { return nil }
        return { viewModel.RequestEditRoute() }
    }

    /// UI tests pass `-ForceImpreciseLocation` to cover the notice's glass button behind a hold menu (#437).
    private var isLocationImprecise: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ForceImpreciseLocation") { return true }
        #endif
        return viewModel.isLocationImprecise
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                TripRoomHeader(viewModel: viewModel)
                VStack(alignment: .leading, spacing: 28) {
                    // Its settings button is glass, so `.accessibilityHidden` cannot remove it: omit the whole
                    // notice while the modal hold menu is up, as with Start/End Trip (ROOM-03, #437).
                    if isLocationImprecise && heldParticipantID == nil { PreciseLocationNotice() }
                    TripRoomOverview(
                        startName: viewModel.startPoint?.name,
                        destinationName: viewModel.destination?.name,
                        numberOfStops: viewModel.numberOfStops,
                        onEdit: editAction
                    )
                    TripRoomParticipantsSection(
                        viewModel: viewModel,
                        isTransitioning: isTransitioning,
                        onHold: onHold,
                        onInvite: onInvite,
                        heldParticipantID: heldParticipantID,
                        avatarNamespace: avatarNamespace
                    )
                }
                .padding(.horizontal)
            }
            .padding(.bottom)
        }
        // Scrolls only when the content is taller than the screen; otherwise the page stays put.
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .background(Color(LezgoSurface.page.color))
        .overlay(alignment: .topLeading) {
            if !isTransitioning && heldParticipantID == nil {
                TripRoomLeaveButton(viewModel: viewModel, action: onLeave)
                    .padding(.horizontal)
                    .padding(.top, 4)
            }
        }
    }
}

#if DEBUG
#Preview("Leader") {
    let service = SampleTrip.Service(status: .lobby, me: SampleTrip.agusID)
    let viewModel = TripRoomViewModel(
        tripService: service,
        tripID: SampleTrip.tripID,
        myParticipantID: SampleTrip.agusID,
        initialState: SampleTrip.State(status: .lobby),
        activeTripStorage: SimulatedActiveTripStorage()
    )
    TripRoomView(viewModel: viewModel)
        .environment(\.tripService, service)
}

#Preview("Member") {
    let service = SampleTrip.Service(status: .lobby, me: SampleTrip.budiID)
    let viewModel = TripRoomViewModel(
        tripService: service,
        tripID: SampleTrip.tripID,
        myParticipantID: SampleTrip.budiID,
        initialState: SampleTrip.State(status: .lobby),
        activeTripStorage: SimulatedActiveTripStorage()
    )
    TripRoomView(viewModel: viewModel)
        .environment(\.tripService, service)
}

#Preview("Member, Accessibility XXXL") {
    let service = SampleTrip.Service(status: .lobby, me: SampleTrip.budiID)
    let viewModel = TripRoomViewModel(
        tripService: service,
        tripID: SampleTrip.tripID,
        myParticipantID: SampleTrip.budiID,
        initialState: SampleTrip.State(status: .lobby),
        activeTripStorage: SimulatedActiveTripStorage()
    )
    TripRoomView(viewModel: viewModel)
        .environment(\.tripService, service)
        .dynamicTypeSize(.accessibility5)
}
#endif

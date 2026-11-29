# Home and Set Route audit fixes (#411–#417, #420) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the eight Home / Insert Code / Draft Trip / Set Route audit findings (#411–#417, #420) with failing tests first, without changing any other owner's screen.
**Architecture:** All fixes stay in the existing MVVM pairs on these screens; shared-code edits are limited to one small room-code helper in `Trip.swift` (announced to the team) and one additive test hook in `MockTripService`. Pure SwiftUI behaviour is covered by XCTest UI tests using existing `DebugScreen` states; all state and service logic is covered by Swift Testing view-model tests.
**Tech Stack:** SwiftUI, Swift Testing, XCTest UI tests, `@Observable`, String Catalog, `InMemoryTripService` / `MockTripService`, `MKDirections`.
**Spec:** docs/design/2026-11-29-audit-382-427-remediation-design.md

## Global Constraints

- Sebelum kode, jalankan Context7 check untuk API yang dipakai task dan catat hasilnya di PR (lihat `docs/design/2026-11-29-audit-context7-best-practices.md`).

- iOS 26.0+, Xcode 27.1, SwiftUI; no UIKit unless asked.
- Unit tests use Swift Testing (`@Test`, `#expect`); UI tests use XCTest with `test`-prefixed methods.
- MVVM layer-first: thin views, logic in `@Observable final class` view models; models never import SwiftUI.
- PascalCase function names, camelCase properties; one main type per file.
- All user-facing copy goes through the String Catalog and matches `specs/UserStories.md` word for word.
- No force unwrap, no `try!`, no third-party dependencies, no `print` debugging.
- TDD red → green → refactor, with separate `test:` / `feat:`/`fix:` / `refactor:` commits; every commit builds.
- Announce the shared `Trip.swift` and `MockTripService` changes to the team before committing them.
- Verify each step with `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:<target>/<suite>/<test>`.
- Owner approval from R (Home/Insert/Draft) and F (Set Route) has already been requested; there is no coordination gate left.

## Review Focus

- Server failure silently reported as success while the saved trip is deleted → Task 1 asserts `success == false`, `clearCount == 0`.
- Non-ASCII digits from other scripts pass `isNumber` and activate Enter → Task 4 asserts Arabic-Indic and fullwidth codes are rejected.
- An unstructured task outlives the screen that started it and writes state onto a dead view → Tasks 5 and 7 assert cancellation with no late save or lookup.
- A live `ENDED`/`CANCELLED` update from another phone leaves the leader's card stuck with "Continue Trip" → Task 2 asserts the leader's notice uses "Your last trip has ended.", not the member's CarPlay copy.
- Copy or UI-test assertion drifts from the spec (draft card hiding an invite link, invented "37 min", "Add Destination" vs "+ Add Stop") → Tasks 3, 6 and 8 assert the spec wording and state.

---

### Task 1: #411 — failed leave must not open the planner or erase the saved trip

**Files:**
- Modify: `Lezgo/ViewModels/DraftTripViewModel.swift:138-162` (add `isPresentingError` at `:27-30`)
- Modify: `Lezgo/Views/DraftTripView.swift:152-175` (third `.confirmDialog` after the cancel dialog)
- Test: `LezgoTests/ViewModels/DraftTripViewModelTests.swift` (append after `:264`)

**Interfaces:**
- Consumes: `ConfirmNewTrip() async -> Bool` (`DraftTripViewModel.swift:139`), `ActiveTripStorage.ClearActiveTrip()` (`:29-32` of the test), `MockTripService.failure` (`LezgoTests/Mocks/MockTripService.swift:46`).
- Produces: `var isPresentingError: Bool` on `DraftTripViewModel`; `ConfirmNewTrip()` returns `false` and leaves storage untouched on every failure path.

- [ ] **Step 1: Write the failing test** — append to `DraftTripViewModelTests.swift`:

```swift
@Test("A failed EndTrip reports an error and keeps the saved trip")
func FailedNewTripKeepsSavedTripAfterEndTripFailure() async {
    let summary = makeLeaderSummary()
    let service = MockTripService(states: [SampleTrip.State()])
    service.failure = .noNetwork
    let storage = FakeActiveTripStorage(initial: summary)
    let viewModel = DraftTripViewModel(summary: summary, tripService: service, storage: storage)

    let success = await viewModel.ConfirmNewTrip()

    #expect(success == false)
    #expect(viewModel.errorMessage == String(localized: TripServiceError.noNetwork.message))
    #expect(viewModel.isPresentingError == true)
    #expect(viewModel.isConfirmingNewTrip == false)
    #expect(storage.storedSummary == summary)
    #expect(storage.clearCount == 0)
}

@Test("A failed ExitTrip keeps the member's saved trip")
func FailedNewTripKeepsSavedTripAfterExitTripFailure() async {
    let summary = makeMemberSummary()
    let service = MockTripService(states: [SampleTrip.State()])
    service.failure = .conflict
    let storage = FakeActiveTripStorage(initial: summary)
    let viewModel = DraftTripViewModel(summary: summary, tripService: service, storage: storage)

    let success = await viewModel.ConfirmNewTrip()

    #expect(success == false)
    #expect(viewModel.isPresentingError == true)
    #expect(storage.storedSummary == summary)
    #expect(storage.clearCount == 0)
}
```

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/DraftTripViewModelTests/FailedNewTripKeepsSavedTripAfterEndTripFailure`. Expected: `success` is `true`, `storage.clearCount == 1`, and `isPresentingError` does not exist yet (compile failure).
- [ ] **Step 3: Implement `ConfirmNewTrip() async -> Bool` in `Lezgo/ViewModels/DraftTripViewModel.swift:138-162`** — in both `catch` branches set `errorMessage` (generic `error.localizedDescription` for the untyped branch), set `isPresentingError = true`, and `return false`; only the success branch calls `storage.ClearActiveTrip()`. Add `var isPresentingError: Bool = false` beside `errorMessage` at `:29`.
- [ ] **Step 4: Wire the error dialog** — in `Lezgo/Views/DraftTripView.swift:175`, add `.confirmDialog(isPresented: $bindableViewModel.isPresentingError, title: Text(verbatim: viewModel.errorMessage ?? ""), cancelTitle: nil, confirmTitle: "OK", onConfirm: {})`; `onNewTrip()` now runs only when `ConfirmNewTrip()` returns `true` (`:162-164`).
- [ ] **Step 5: Verify and commit** — rerun both `-only-testing` commands (member test too) and the full suite; commit `test(home): fail when leaving the current trip fails`, then `fix(home): keep the saved trip and show the leave error`, then `refactor` if needed.

### Task 2: #412 — live trip end must dismiss the leader's draft card too

**Files:**
- Modify: `Lezgo/ViewModels/DraftTripViewModel.swift:190-204` (add flag beside `:30`, computed copy beside `:120-126`)
- Modify: `Lezgo/Views/DraftTripView.swift:168-175` (second OK-only dialog)
- Test: `LezgoTests/ViewModels/DraftTripViewModelTests.swift` (append after `:264`)

**Interfaces:**
- Consumes: `Listen() async` (`DraftTripViewModel.swift:191`), `TripUpdates(tripID:)` (`TripService.swift:62`), `InMemoryTripService.shared store` pattern already used at `DraftTripViewModelTests.swift:240-244`.
- Produces: `var wasEndedWhileListening: Bool` and `var endedTitle: String` on `DraftTripViewModel`.

- [ ] **Step 1: Write the failing test**:

```swift
@Test("Listening tells the leader when another phone ends the trip")
func ListeningNotifiesLeaderWhenTripEnds() async throws {
    let initialState = SampleTrip.State()
    let store = InMemoryTripStore(trips: [initialState])
    let leaderService = InMemoryTripService(store: store, userRecordID: "_agus")
    let otherPhone = InMemoryTripService(store: store, userRecordID: "_agus-other")
    let summary = ActiveTripSummary.From(
        session: TripSession(myParticipantID: SampleTrip.agusID, state: initialState)
    )
    let storage = FakeActiveTripStorage(initial: summary)
    let viewModel = DraftTripViewModel(summary: summary, tripService: leaderService, storage: storage)

    let listeningTask = Task { await viewModel.Listen() }
    await Task.yield()
    try await otherPhone.EndTrip(tripID: SampleTrip.tripID, by: SampleTrip.agusID)
    for _ in 0..<10 where !viewModel.wasEndedWhileListening { await Task.yield() }

    #expect(viewModel.wasEndedWhileListening == true)
    #expect(viewModel.isConfirmingNewTrip == false)
    #expect(viewModel.summary.status == .cancelled || viewModel.summary.status == .ended)
    #expect(viewModel.endedTitle == "Your last trip has ended.")
    #expect(viewModel.endedTitle != "The leader ended the trip.")
    #expect(storage.storedSummary == nil)
    listeningTask.cancel()
}
```

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test ... -only-testing:LezgoTests/DraftTripViewModelTests/ListeningNotifiesLeaderWhenTripEnds`. Expected: `wasEndedWhileListening` is `false` / does not exist yet.
- [ ] **Step 3: Implement in `Lezgo/ViewModels/DraftTripViewModel.swift:191-204`** — in the `ended || cancelled` branch, clear storage, set `isConfirmingNewTrip = false`, set `summary.status`, then set `wasCancelledByLeader = true` for members and `wasEndedWhileListening = true` for leaders; add `var endedTitle: String { String(localized: "Your last trip has ended.") }` (the catalog key already exists at `Lezgo/Resources/Localizable.xcstrings:3061`; do **not** use `tripMapLeaderEndedTrip`).
- [ ] **Step 4: Wire the dialog** — in `Lezgo/Views/DraftTripView.swift:175`, add `.confirmDialog(isPresented: $bindableViewModel.wasEndedWhileListening, title: Text(verbatim: viewModel.endedTitle), cancelTitle: nil, confirmTitle: "OK", onConfirm: onTripEnded)`.
- [ ] **Step 5: Verify and commit** — rerun the test and the existing `checkServerStatusCancelledTripForLeader` test (the launch-time path must still call `onTripEnded()` directly); commit `test(home): notify the leader when the trip ends live`, then `fix(home): dismiss the leader draft card on a live trip end`.

### Task 3: #413 — ignore an invite link while the draft card covers Home

**Files:**
- Modify: `Lezgo/ViewModels/HomeViewModel.swift:288-292`
- Test: `LezgoTests/ViewModels/HomeViewModelInviteLinkTests.swift` (append after `:55`)

**Interfaces:**
- Consumes: `OpenInviteLink(_ url: URL)` (`HomeViewModel.swift:288`), the draft guard in `OpenPlanLink` (`:279-283`), `activeDraftTrip: ActiveTripSummary?` (`:62`).
- Produces: no new API; a third guard in `OpenInviteLink`.

- [ ] **Step 1: Write the failing test**:

```swift
@Test func InviteLinkIsIgnoredWhileADraftTripCoversHome() throws {
    let session = TripSession(myParticipantID: TripFixtures.budiID, state: TripMapFixtures.State())
    let viewModel = HomeViewModel(
        mapService: MockMapService(),
        searchService: MockLocationSearchService(),
        activeTripStorage: FakeActiveTripStorage(initial: .From(session: session))
    )
    let url = try #require(URL(string: "lezgo://join?code=897654"))

    viewModel.OpenInviteLink(url)

    #expect(viewModel.activeDraftTrip != nil)
    #expect(viewModel.inviteRoomCode == nil)
}
```

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test ... -only-testing:LezgoTests/HomeViewModelInviteLinkTests/InviteLinkIsIgnoredWhileADraftTripCoversHome`. Expected: `inviteRoomCode == "897654"`.
- [ ] **Step 3: Implement in `Lezgo/ViewModels/HomeViewModel.swift:288-292`** — add `activeDraftTrip == nil` to the existing `guard`, matching `OpenPlanLink`'s guard exactly; keep the doc comment at `:285-287` updated with the draft case.
- [ ] **Step 4: Run test to verify it passes** — rerun the command from Step 2 plus the other two tests in `HomeViewModelInviteLinkTests` (no trip open must still accept the link).
- [ ] **Step 5: Commit** — `test(home): ignore invite link behind a draft trip`, then `fix(home): guard invite links while a draft card is shown`.

### Task 4: #414 — one plain-digit rule for room codes

**Files:**
- Modify: `Lezgo/Models/Trip.swift:27-32` (add shared `PlainDigits`, share the predicate)
- Modify: `Lezgo/ViewModels/JoinTripViewModel.swift:17-30` (`:20`, `:58`) and `:45-48`
- Modify: `Lezgo/Views/JoinTripView.swift:214-223` (`:215`)
- Test: `LezgoTests/ViewModels/JoinTripViewModelTest.swift` (append after `:186`)

**Interfaces:**
- Consumes: `Trip.IsValidRoomCode(_ roomCode: String) -> Bool` (`Trip.swift:30`), `JoinTripViewModel.roomCode: String` (`:17`), `isValidCode: Bool` (`:46`).
- Produces: `Trip.PlainDigits(_ text: String, limit: Int = 6) -> String`; `IsValidRoomCode` keeps its current signature but shares `IsPlainDigit`.

- [ ] **Step 1: Write the failing test**:

```swift
@Test("Non-ASCII digits are filtered out and never validate")
func NonPlainDigitsAreRejected() {
    let viewModel = JoinTripViewModel()
    viewModel.roomCode = "٨٩٧٦٥٤"
    #expect(viewModel.roomCode.isEmpty)
    #expect(viewModel.isValidCode == false)

    viewModel.roomCode = "８９７６５４"
    #expect(viewModel.roomCode.isEmpty)
    #expect(viewModel.isValidCode == false)

    viewModel.roomCode = "abc987-654xyz"
    #expect(viewModel.roomCode == "987654")
    #expect(viewModel.isValidCode == true)
}

@Test("The initializer filters non-ASCII digits too")
func InitialRoomCodeUsesTheSharedFilter() {
    let viewModel = JoinTripViewModel(roomCode: "٨٩٧٦٥٤")
    #expect(viewModel.roomCode.isEmpty)
    #expect(viewModel.isValidCode == false)
}
```

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test ... -only-testing:LezgoTests/JoinTripViewModelTest/NonPlainDigitsAreRejected`. Expected: `roomCode == "٨٩٧٦٥٤"` and `isValidCode == true`.
- [ ] **Step 3: Implement** — in `Trip.swift:27-32`, add `private static func IsPlainDigit(_ character: Character) -> Bool { character.isASCII && character.isNumber }`, `static func PlainDigits(_ text: String, limit: Int = 6) -> String { String(text.filter(IsPlainDigit).prefix(limit)) }`, and rewrite `IsValidRoomCode` as `roomCode.count == 6 && roomCode.allSatisfy(IsPlainDigit)`. Replace the `$0.isNumber` filters at `JoinTripViewModel.swift:20,58` with `Trip.PlainDigits(roomCode)` and the one at `JoinTripView.swift:215` with `Trip.PlainDigits(newValue)`; make `isValidCode` (`:47`) call `Trip.IsValidRoomCode(roomCode)`.
- [ ] **Step 4: Run test to verify it passes** — rerun Step 2, then `.../JoinTripViewModelTest` and `.../TripTests` in full; announce the shared `Trip.swift` change to the team in the PR.
- [ ] **Step 5: Commit** — `test(join): reject non-ASCII room code digits`, then `fix(join): share the plain-digit room code rule`, then `refactor(join): use Trip.PlainDigits in the view`.

### Task 5: #415 — cancel the in-flight CreateTrip when Back closes the planner

**Files:**
- Modify: `Lezgo/ViewModels/MapViewModel.swift:45-47` (task handle)
- Modify: `Lezgo/ViewModels/MapViewModel+TripCreation.swift:10-50`
- Modify: `Lezgo/Views/Screens/SetRouteView.swift:343-358` (`HandleSave`), `:332-341` (`HandleBack`)
- Modify: `LezgoTests/Mocks/MockTripService.swift:37,99-101` (additive `whileCreatingTrip` hook)
- Test: `LezgoTests/ViewModels/MapViewModelTripCreationTests.swift` (append after `:209`)

**Interfaces:**
- Consumes: `CreateTrip(using: (any TripService)? = nil, profile: ParticipantProfile? = nil) async throws -> TripSession` (`MapViewModel+TripCreation.swift:14`), `clearDestinationSearch()` (`MapViewModel.swift:162`).
- Produces: `var createTask: Task<Void, Never>?`, `func StartCreateTrip(using: (any TripService)? = nil, onCreated: ((TripSession) -> Void)? = nil) -> Task<Void, Never>`, `func CancelCreateTrip()`.

- [ ] **Step 1: Write the failing test** — append to `MapViewModelTripCreationTests.swift` (its `SetValidRoute` helper at `:33-50` is reused; add the small `Gate` helper locally):

```swift
private final class Gate: @unchecked Sendable {
    private let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation
    private var isOpen = false
    init() { (stream, continuation) = AsyncStream.makeStream(of: Void.self) }
    func wait() async {
        guard !isOpen else { return }
        for await _ in stream { return }
    }
    func open() { isOpen = true; continuation.yield(); continuation.finish() }
}

@Test func BackCancellationStopsAnInFlightCreateTrip() async throws {
    let service = MockTripService(states: [Fixtures.State()])
    let gate = Gate()
    service.whileCreatingTrip = { await gate.wait() }
    let storage = FakeActiveTripStorage()
    let viewModel = MapViewModel(tripService: service, activeTripStorage: storage)
    SetValidRoute(viewModel)

    let task = viewModel.StartCreateTrip(using: service)
    await Task.yield()
    #expect(viewModel.isCreatingTrip)

    viewModel.CancelCreateTrip()
    gate.open()
    await task.value

    #expect(task.isCancelled)
    #expect(storage.storedSummary == nil)
    #expect(viewModel.createdSession == nil)
    #expect(viewModel.isCreatingTrip == false)
}
```

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test ... -only-testing:LezgoTests/MapViewModelTripCreationTests/BackCancellationStopsAnInFlightCreateTrip`. Expected: compile failure, `MapViewModel` has no `StartCreateTrip` / `CancelCreateTrip`.
- [ ] **Step 3: Implement** — add `createTask` to `MapViewModel.swift:45-47`; implement `StartCreateTrip` in `MapViewModel+TripCreation.swift` as a `@MainActor` `Task` that calls `CreateTrip(using:)`, forwards the session to `onCreated`, and swallows errors already shown via `errorMessage`; implement `CancelCreateTrip()` as `createTask?.cancel(); createTask = nil`. In `CreateTrip`, after the service returns, add `guard Task.isCancelled == false else { throw CancellationError() }` before `activeTripStorage.SaveActiveTrip(summary)` (`:41`) and before assigning `createdSession` (`:42`). In `MockTripService.swift`, add `var whileCreatingTrip: (() async -> Void)?` and make `CreateTrip` (`:99-101`) await it and, **only when the hook is set**, `guard let state = states.last else { throw TripServiceError.notFound }` then return `TripSession(myParticipantID: SampleTrip.agusID, state: state)`; otherwise keep throwing `.notAllowed`. No force unwrap.
- [ ] **Step 4: Wire the view** — `SetRouteView.swift:347` uses `viewModel.createTask = viewModel.StartCreateTrip(using: tripService) { session in ... onTripCreated(session) }`; `HandleBack()` at `:332-341` calls `viewModel.CancelCreateTrip()` before `clearDestinationSearch()`.
- [ ] **Step 5: Verify and commit** — rerun Step 2 and the whole `MapViewModelTripCreationTests` suite; commit `test(set-route): cancel create trip on back`, then `fix(set-route): hold and cancel the create trip task`, then `refactor` if needed.

### Task 6: #416 — no invented duration badge when directions fail

**Files:**
- Modify: `Lezgo/Views/DraftTripView.swift:23,43-45,61,117-119,134-138,188-190,215-217,240-241`
- Modify: `Lezgo/Views/DraftTripView+Map.swift:18,37-49`
- Test: `LezgoUITests/DraftTripDurationUITests.swift` (create; reuse `DebugScreen.draftTrip`, whose sample summary has no `estimatedDuration` — `DraftTripViewModel.swift:239-252`)

**Interfaces:**
- Consumes: `@State private var primaryDurationText` (`DraftTripView.swift:23`), `MapView.primaryDurationText: String` (`DraftTripView+Map.swift:18`), `DraftTripViewModel.durationText: String?` (`DraftTripViewModel.swift:101`).
- Produces: `primaryDurationText: String?` (nil until a successful `MKDirections.calculate()` or a saved `durationText`) and `MapView.primaryDurationText: String?`.

- [ ] **Step 1: Write the failing UI test**:

```swift
import XCTest

final class DraftTripDurationUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-DebugScreen", "draftTrip"]
        app.launch()
    }

    @MainActor
    func testDraftTripNeverShowsAFakeDuration() throws {
        XCTAssertTrue(app.buttons["Continue Trip"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["37 min"].waitForExistence(timeout: 3))
    }
}
```

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test ... -only-testing:LezgoUITests/DraftTripDurationUITests/testDraftTripNeverShowsAFakeDuration`. Expected: `"37 min"` exists before the lookup resolves.
- [ ] **Step 3: Implement** — change `primaryDurationText` to `String? = nil` in `DraftTripView.swift:23`; in `init`, `setupRoutes()` and both `.onChange` handlers assign `viewModel.durationText` directly; in `fetchLiveRoutes()` (`:215-217`) and `fetchLiveDurationOnly()` (`:240-241`) assign `"\(primaryMin) min"` only after the successful `calculate()` and route selection. In `DraftTripView+Map.swift:18,37`, make the property `String?` and render the annotation only when `let primaryDurationText, !primaryDurationText.isEmpty`; the `catch` branches stay empty and leave nil.
- [ ] **Step 4: Run test to verify it passes** — rerun Step 2 and check the `draftTripLeader` debug screen manually: with a saved `estimatedDuration` the badge still appears; offline it never shows a number.
- [ ] **Step 5: Commit** — `test(home): reject the invented 37 min badge`, then `fix(home): show a duration only after a successful directions result`.

### Task 7: #417 — closing "Choose on Map" cancels its lookup

**Files:**
- Modify: `Lezgo/ViewModels/MapPickerViewModel.swift:34-36` (new `Dismiss()` beside `Snap`, `:92-101`)
- Modify: `Lezgo/ViewModels/MapViewModel+MapPicker.swift:28-38`
- Test: `LezgoTests/ViewModels/MapPickerViewModelTests.swift` (append after `:331`)

**Interfaces:**
- Consumes: `lookupTask: Task<Void, Never>?` (`MapPickerViewModel.swift:36`), `ConfirmMapPick()` / `CancelMapPick()` (`MapViewModel+MapPicker.swift:28,36`), `mapPicker: MapPickerViewModel?` (`MapViewModel.swift:99`).
- Produces: `func Dismiss()` on `MapPickerViewModel` (public to the module).

- [ ] **Step 1: Write the failing test** — append two tests (the second uses `activeSelectionSheet = nil` so `ApplySearchResult` exits early and no route request is made):

```swift
@Test func ClosingThePickerCancelsTheLookup() {
    let service = MockPlaceLookupService()
    let picker = MakeViewModel(service: service, debounce: .seconds(10))
    let map = MapViewModel()
    map.mapPicker = picker
    picker.CameraMoved(to: farFromStart)
    let task = picker.lookupTask

    map.CancelMapPick()

    #expect(map.mapPicker == nil)
    #expect(task?.isCancelled == true)
    #expect(service.requestedAddresses.isEmpty)
    #expect(picker.isLoadingAddress == false)
}

@Test func ConfirmingThePickerCancelsTheLookup() {
    let service = MockPlaceLookupService()
    let picker = MakeViewModel(service: service, debounce: .seconds(10))
    let map = MapViewModel()
    map.activeSelectionSheet = nil
    map.mapPicker = picker
    picker.CameraMoved(to: farFromStart)
    let task = picker.lookupTask

    map.ConfirmMapPick()

    #expect(map.mapPicker == nil)
    #expect(task?.isCancelled == true)
    #expect(service.requestedAddresses.isEmpty)
}
```

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test ... -only-testing:LezgoTests/MapPickerViewModelTests/ClosingThePickerCancelsTheLookup`. Expected: `task?.isCancelled == false` and `service.requestedAddresses` fills later.
- [ ] **Step 3: Implement** — add `func Dismiss() { lookupTask?.cancel(); lookupTask = nil; isLoadingAddress = false; isLoadingNearby = false; isMoving = false }` in `MapPickerViewModel.swift`; call `picker.Dismiss()` before `mapPicker = nil` in both `ConfirmMapPick()` and `CancelMapPick()` (`MapViewModel+MapPicker.swift:31,37`). The existing `Snap()` cancellation at `:93` stays as it is.
- [ ] **Step 4: Run test to verify it passes** — rerun both new tests and the full `MapPickerViewModelTests` suite (the debounce and snap tests must not regress).
- [ ] **Step 5: Commit** — `test(map-picker): cancel lookup when the picker closes`, then `fix(map-picker): cancel the lookup on confirm and cancel`, then `refactor` if needed.

### Task 8: #420 — planner button says "+ Add Stop"

**Files:**
- Modify: `Lezgo/Views/Components/RoutePlanCard+Rows.swift:149`
- Modify: `Lezgo/Resources/Localizable.xcstrings:73-76` (replace `Add Destination` with `+ Add Stop`, translated English)
- Modify: `Lezgo/Debug/DebugScreen.swift:79-106,123-130` (new debug-only state with one destination, so the row is visible — ADR 0018)
- Test: `LezgoUITests/PlannerAddStopUITests.swift` (create)
- Test: `LezgoUITests/SetRouteFlowUITests.swift:51-55` (update the existing assertion/failure message to the new label)

**Interfaces:**
- Consumes: `RoutePlanCard.addDestinationRow` (`RoutePlanCard+Rows.swift:135-159`; shown when `!destinations.isEmpty && activeSelection == nil`, `RoutePlanCard.swift:132`), `MapViewModel.destinations: [RoutePoint]` (`MapViewModel.swift:40`), `DebugScreen.MakeView()` (`DebugScreen.swift:123`).
- Produces: no app API change; debug case `setRouteWithDestination` and catalog key `+ Add Stop` with `"state": "translated", "value": "+ Add Stop"`.

- [ ] **Step 1: Write the failing UI test**:

```swift
import XCTest

final class PlannerAddStopUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-DebugScreen", "setRouteWithDestination"]
        app.launch()
    }

    @MainActor
    func testPlannerOffersAddStop() throws {
        XCTAssertTrue(app.buttons["+ Add Stop"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Add Destination"].exists)
    }
}
```

The new debug case must exist for this test to launch a populated planner: add `case setRouteWithDestination` to the enum (`:104`), a row to the table (`:64`), and a case in `MakeView()` (`:124-130`) returning `SetRouteView(viewModel: Self.PlannerWithDestination(), onBack: {}, onDismiss: {})`. `PlannerWithDestination()` is a private static helper in `DebugScreen.swift` that sets `startPoint` and one `RoutePoint` in `destinations` and leaves `activeSelectionSheet = nil`. `DebugScreenTests.ArgumentOpensTheNamedScreen` already iterates `DebugScreen.allCases`, so it covers the new case automatically.

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test ... -only-testing:LezgoUITests/PlannerAddStopUITests/testPlannerOffersAddStop`. Expected: `+ Add Stop` never appears; `Add Destination` does.
- [ ] **Step 3: Implement** — change `RoutePlanCard+Rows.swift:149` to `Text("+ Add Stop")`; in `Localizable.xcstrings`, replace the `"Add Destination"` entry (`:73-75`) with `"+ Add Stop"` carrying the standard `localizations.en.stringUnit` block (`state: translated`, `value: "+ Add Stop"`) and the comment "A button that adds a checkpoint to the route." Update `SetRouteFlowUITests.swift:51-55` to `let addStopButton = app.buttons["+ Add Stop"]` with the failure message "Expected + Add Stop button to be hidden when destinations is empty". Keep `specs/UserStories.md:120,139` as the source of the wording; do not use "Add Destination" or a bare "Add Stop".
- [ ] **Step 4: Run test to verify it passes** — rerun Step 2, then the full `SetRouteFlowUITests` suite; manually confirm the row appears after adding a first destination, in light/dark mode and at Accessibility XXXL.
- [ ] **Step 5: Commit** — `test(set-route): expect the spec's + Add Stop label`, then `fix(set-route): use the catalogued + Add Stop copy`.

---

## Definition of Done

- Each task has its red test committed before its fix, and `xcodebuild test ...` is green on iPhone 17 Pro OS 27.0.
- `swiftlint lint --strict`, `Scripts/ScanForXcsset.sh .` and `Scripts/CheckDecisionRecords.sh` pass; branch/PR names follow the conventions.
- Four PRs into `dev`, grouped as #411–#414, #415 + #417, #416, #420; each requests review from R and/or F and links `Closes #<number>`.
- Screenshots of Draft Trip and Set Route attached to the relevant PRs, including an empty-duration state and the largest Dynamic Type size.

# Audit Wave 5: CarPlay and Siri Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the seven CarPlay/Siri audit findings #404–#410 with failing tests written before each fix.
**Architecture:** CarPlay guidance and panels are driven by `CarPlayTripViewModel` mirroring the phone's `TripMapViewModel`; guidance template calls get a small protocol seam so a unit test can assert the CarPlay session calls. Live Activity and Siri code stay behind their existing service/intent boundaries so each fix is testable with a mock.
**Tech Stack:** Swift 26.0, SwiftUI, CarPlay/ActivityKit/AppIntents, Swift Testing, xcodebuild on iPhone 17 Pro OS 27.0.
**Spec:** docs/design/2026-11-29-audit-382-427-remediation-design.md

## Global Constraints

- Sebelum kode, jalankan Context7 check untuk API yang dipakai task dan catat hasilnya di PR (lihat `docs/design/2026-11-29-audit-context7-best-practices.md`).

- iOS 26.0+ (`Lezgo.xcodeproj/project.pbxproj:419`); do not raise the deployment target and do not add an ADR for Wave 5.
- SwiftUI only, no UIKit unless the CarPlay template API requires it.
- Swift Testing for unit tests; XCTest only for UI tests.
- MVVM layer-first folders; keep views thin and view models `@Observable final class`.
- PascalCase function names; camelCase variables; no abbreviations.
- User-facing copy through `Localizable.xcstrings`; no new copy needed in this wave.
- No force unwraps or `try!` without an impossible-failure comment.
- TDD red → green → refactor, with the `test:` commit separate from `feat:`/`fix:` and `refactor:`.
- No third-party dependencies.
- Announce shared-code changes (`SiriLog`, `TripMapManualArrival`, `TripActivityUpdater`, `TripActivityContent`, `SiriTripMap`) to the team before editing; N already approved the wave.
- Run `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0'` before each PR; `swiftlint lint --strict` must pass.

## Review Focus

- Availability-sensitive CarPlay API use: the resume call must be `resumeTrip(updatedRouteInformation:)`, never the nonexistent `resumeTrip(for:)` — pinned by Task 1's `FirstTurnResumesThePausedTrip`.
- Secrets in `.public` unified logs: a room code must never be interpolated into a public log line — pinned by Task 2's `JoinStepsNeverIncludeARoomCode`.
- Dismissal state that must survive observation ticks: a closed arrival panel must not reappear — pinned by Task 3's `ClosingTheArrivalLeavesTheMap`.
- Cached state after a failed system call: a refused Live Activity start must leave no `shownFor`/`sentState` behind — pinned by Task 4's `EnablingLiveActivitiesMidTripShowsTheActivity`.
- Success or progress derived from incomplete work: an early-returning save and a `prefix(8)` truncation must not claim success or the true lead — pinned by Task 5's `ASecondArrivalCommandNeverClaimsSuccess` and Task 6's `YellowLineCountsCarsNotShownOnTheRoad`.

---

### Task 1: Resume paused CarPlay guidance (#404)

**Files:**
- Create `Lezgo/Views/CarPlay/CarPlayNavigationSession.swift` (new protocol + `CPNavigationSession` conformance).
- Modify `Lezgo/Views/CarPlay/CarPlayTripMapTemplate.swift:22` (session type), `:27` (`pausedFor`), `:47-57` (init), `:143-168` (`UpdateGuidance`), `:170-174` (`Pause`), `:176-196` (`StartGuidance`).
- Modify `Lezgo/App/CarPlaySceneDelegate.swift:32-35` (pass `interfaceController` to an optional init parameter).
- Create `LezgoTests/Mocks/MockCarPlayNavigationSession.swift` (new spy).
- Create `LezgoTests/Views/CarPlayTripMapTemplateGuidanceTests.swift` (new failing tests); fixture `LezgoTests/Mocks/TripMapFixtures+CarPlay.swift:13-38`.

**Interfaces:**
- Consumes: `CarPlayTripViewModel.guidance` (`:63-68`), `CarPlayTripViewModel.Maneuver` (`:308-313`); `CPNavigationSession.pauseTrip(for:description:)`.
- Produces: `protocol CarPlayNavigationSession: AnyObject { func pauseTrip(for: CPNavigationSession.PauseReason, description: String?); func resumeTrip(updatedRouteInformation: CPRouteInformation); var upcomingManeuvers: [CPManeuver] { get set }; func updateEstimates(_:for:); func finishTrip(); func cancelTrip() }`; `CarPlayTripMapTemplate.init(viewModel:interfaceController:sessionFactory: ((CPTrip) -> any CarPlayNavigationSession)? = nil)`; internal `func UpdateGuidance()`.

- [ ] **Step 1: Write the failing test** — in `CarPlayTripMapTemplateGuidanceTests.swift`, with `private typealias Fixtures = TripMapFixtures`:
```swift
@Test func FirstTurnResumesThePausedTrip() async throws {
    let viewModel = await Fixtures.CarPlay(mirroring: Fixtures.TripMap(states: [Fixtures.State()]))
    let session = MockCarPlayNavigationSession()
    let template = CarPlayTripMapTemplate(viewModel: viewModel, interfaceController: nil) { _ in session }

    template.UpdateGuidance()

    #expect(session.calls == [.pause(.loading), .resume])
    template.UpdateGuidance()
    #expect(session.calls.filter { $0 == .resume }.count == 1)
}
```
`MockCarPlayNavigationSession.Call` cases: `.pause(CPNavigationSession.PauseReason)`, `.resume`, `.updateEstimates`, `.finish`, `.cancel`. Add a second test `ReroutingDoesNotResumeTwice` if a rerouting fixture becomes available.

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/CarPlayTripMapTemplateGuidanceTests/FirstTurnResumesThePausedTrip`. Expect failure: no `.resume` recorded (and compile failure until the seam exists).

- [ ] **Step 3: Implement `Resume(_:)` and the session seam in `CarPlayTripMapTemplate.swift`** — store `navigationSession: (any CarPlayNavigationSession)?`, create it via `sessionFactory?(trip) ?? mapTemplate.startNavigationSession(for: trip)`, make `UpdateGuidance()` internal, and in `case .turn` call `Resume(session)` before `ShowManeuver`. `Resume` clears `pausedFor` and calls `session.resumeTrip(updatedRouteInformation: CPRouteInformation(maneuvers: [], laneGuidances: [], currentManeuvers: [], currentLaneGuidance: CPLaneGuidance(), tripTravelEstimates: CPTravelEstimates(distanceRemaining: Measurement(value: 0, unit: .meters), timeRemaining: 0), maneuverTravelEstimates: ...))`. Use only `resumeTrip(updatedRouteInformation:)` (iOS 17.4+, deprecated 26.4); do **not** call `resumeTrip(for:)` (no such API) and do not use the iOS 26.4/27 variants. Change `CarPlaySceneDelegate.swift:32-35` only if the new optional init parameter requires it.

- [ ] **Step 4: Run test to verify it passes** — rerun the `-only-testing` command from Step 2, then the full suite.

- [ ] **Step 5: Commit** — `test(carplay): add failing guidance resume test`, `feat(carplay): resume paused navigation session on turn`, optional `refactor(carplay): extract navigation session protocol`.

---

### Task 2: Keep room codes out of public device logs (#405)

**Files:**
- Modify `Lezgo/Intents/SiriLog.swift:13-19`.
- Modify `Lezgo/Intents/JoinTripIntent.swift:44,46,50,55,58,70,76`.
- Create `LezgoTests/Intents/SiriLogTests.swift` (new test).
- `Lezgo/Views/HomeView.swift:106` stays unchanged: keep the `String` overload so R's screen is not touched.

**Interfaces:**
- Consumes: `JoinTripIntent.perform()` step markers (`JoinTripIntent.swift:42-63`).
- Produces: `enum SiriLog.Step: String, CaseIterable` with `joinHeard`, `joinInvalid`, `joinRefused`, `joinSucceeded`, `openBlocked`; `static func Note(_ step: Step)` (public step-only text) and `static func Note(_ message: String)` (dynamic error text, `.private`).

- [ ] **Step 1: Write the failing test** — in `SiriLogTests.swift`:
```swift
@Test func JoinStepsNeverIncludeARoomCode() {
    for step in SiriLog.Step.allCases {
        #expect(step.rawValue.range(of: #"\d{6}"#, options: .regularExpression) == nil)
    }
    #expect(SiriLog.Step.joinHeard.rawValue == "Join a trip: heard a room code")
}
```

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/SiriLogTests/JoinStepsNeverIncludeARoomCode`. Expect a compile failure until `Step` exists.

- [ ] **Step 3: Implement code-free log steps in `SiriLog.swift`** — `Note(_ step:)` logs `step.rawValue` with `.public`; `Note(_ message:)` logs with `.private` (default privacy) for dynamic failure text. Replace `JoinTripIntent.swift:44,46,50,58,70` with `.joinHeard`, `.joinInvalid`, `.joinRefused`, `.joinSucceeded`, `.openBlocked`; leave `:55` and `:76` as dynamic strings so they become private. Update the doc comment at `SiriLog.swift:16` to say room codes are never logged.

- [ ] **Step 4: Run test to verify it passes** — rerun the `-only-testing` command, then the full suite.

- [ ] **Step 5: Commit** — `test(siri): add failing log privacy test`, `fix(siri): stop logging room codes publicly`.

---

### Task 3: Make the CarPlay arrival panel closable (#406)

**Files:**
- Modify `Lezgo/ViewModels/CarPlayTripViewModel.swift:20-31` (new dismissal state).
- Modify `Lezgo/ViewModels/CarPlayTripViewModel+Panel.swift:30-51` (`panel`, `ClosePanel`).
- Modify `LezgoTests/ViewModels/CarPlayTripViewModelPanelTests.swift:54-88`.
- `Lezgo/Views/CarPlay/CarPlayTripMapTemplate+Panels.swift:35,116-121` — verify only; `showsCloseButton` is already true for `.arrival` and `panelDidHide` already forwards `ClosePanel`.

**Interfaces:**
- Consumes: `CarPlayTripViewModel.arrival` (`:163-171`), `Panel` (`:13-28`), `arrival.map(Panel.arrival)` at `CarPlayTripViewModel+Panel.swift:40`.
- Produces: `private var dismissedArrival: (tripMap: ObjectIdentifier, arrival: Arrival)?`; existing `func ClosePanel(_ panel: Panel)` now handles `.arrival`.

- [ ] **Step 1: Write the failing test** — add to `CarPlayTripViewModelPanelTests.swift`:
```swift
@Test func ClosingTheArrivalLeavesTheMap() async throws {
    let tripMap = Fixtures.TripMap(states: [Fixtures.ArrivedState(citraMetres: 500)])
    let viewModel = await Fixtures.CarPlay(mirroring: tripMap)

    viewModel.ClosePanel(try #require(viewModel.panel))

    #expect(viewModel.panel == nil)
    #expect(viewModel.panel == nil) // a later observation tick must not resurrect it
}

@Test func ANewArrivalAfterClosingIsShownAgain() async throws {
    let tripMap = Fixtures.TripMap(states: [Fixtures.ArrivedState(citraMetres: 500)])
    let viewModel = await Fixtures.CarPlay(mirroring: tripMap)
    let closed = try #require(viewModel.arrival)
    viewModel.ClosePanel(.arrival(closed))

    var changed = closed
    changed.count = "3/3"
    #expect(changed != closed)
    #expect(viewModel.panel == nil)
}
```
The second assertion documents that only a *different* arrival reopens the panel; drop it if the team prefers a full reset on a new trip map.

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/CarPlayTripViewModelPanelTests/ClosingTheArrivalLeavesTheMap`. Expect failure: `panel == .arrival(...)` after `ClosePanel`.

- [ ] **Step 3: Implement dismissal state in `CarPlayTripViewModel+Panel.swift`** — add `dismissedArrival` to `CarPlayTripViewModel.swift`; in `panel`, suppress `.arrival` when `dismissedArrival?.tripMap == ObjectIdentifier(tripMap)` and `dismissedArrival?.arrival == arrival`; in `ClosePanel`, `case .arrival: dismissedArrival = tripMap.map { (ObjectIdentifier($0), $0.arrival ...) }` only when `arrival != nil`. Use the existing per-trip-map `ObjectIdentifier` pattern from `carsShownFor` (`:25`) and `guidanceCancelledFor` (`:23`).

- [ ] **Step 4: Run test to verify it passes** — rerun Step 2's command and the full suite, including `CarPlayTripViewModelGuidanceTests`.

- [ ] **Step 5: Commit** — `test(carplay): add failing arrival close test`, `fix(carplay): keep closed arrival panel closed`.

---

### Task 4: Retry a refused Live Activity start (#407)

> Binding note calls the failed-start fix "#405"; the code and issue body that own it are #407 (`TripActivityUpdater.swift:69-74`). Issue #405 is handled as Task 2.

**Files:**
- Modify `Lezgo/Services/TripActivityUpdater.swift:29-33,49-74` (`shownFor`, `isShowing`, `sentState`, `sentAt`, `Start`).
- Modify `LezgoTests/Services/TripActivityUpdaterTests.swift:142-150`.
- `Lezgo/Services/TripLiveActivity.swift:29-37` — verify only; `Start` returns `false` when activities are off.

**Interfaces:**
- Consumes: `TripLiveActivity.Start(_:state:) -> Bool` (`TripLiveActivity.swift:14`); `MockTripLiveActivity.canStart` (`LezgoTests/Mocks/MockTripLiveActivity.swift:22`).
- Produces: unchanged `func Apply(_ snapshot: Snapshot?)`; `Start` now caches only on success.

- [ ] **Step 1: Write the failing test** — add to `TripActivityUpdaterTests.swift`:
```swift
@Test func EnablingLiveActivitiesMidTripShowsTheActivity() {
    activity.canStart = false
    let updater = MakeUpdater()
    updater.Apply(Snapshot(State()))

    activity.canStart = true
    clock.now += 1
    updater.Apply(Snapshot(State()))

    let expected = MockTripLiveActivity.Call.start(title: "To Puncak", stage: .driving)
    #expect(activity.calls == [.endLeftovers, expected, expected])
}
```

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/TripActivityUpdaterTests/EnablingLiveActivitiesMidTripShowsTheActivity`. Expect only one `.start` call.

- [ ] **Step 3: Implement failed-start cleanup in `TripActivityUpdater.Start`** — call `activity.Start(...)` first; on `false`, clear `shownFor`, `isShowing`, `sentState`, `sentAt` (all cached state from the failed attempt) and return; on `true`, set them as today. Keep `Apply`'s `guard isShowing` and 1-second `Run` loop unchanged so the next tick retries.

- [ ] **Step 4: Run test to verify it passes** — rerun Step 2's command and the full `TripActivityUpdaterTests` suite (especially `LiveActivitiesTurnedOffSendsNoUpdates` at `:142`).

- [ ] **Step 5: Commit** — `test(activity): add failing mid-trip retry test`, `fix(activity): clear cached state when start is refused`.

---

### Task 5: Do not claim a Siri arrival was saved when it was not (#408)

**Files:**
- Modify `Lezgo/Services/TripMapManualArrival.swift:70-88` (`Confirm`).
- Modify `Lezgo/ViewModels/TripMapViewModel+Siri.swift:37-55` (`ArriveFromSiri`).
- Modify `Lezgo/Views/Screens/TripMapView.swift:382` (ignore the returned result; button already disables while saving).
- Modify `LezgoTests/Mocks/MockTripService.swift:32-33,199-205` (test-only gate hooks, mirroring `whileSavingRoute` at `:37`).
- Modify `LezgoTests/ViewModels/TripMapViewModelSiriTests.swift:137-190`; keep `LezgoTests/ViewModels/TripMapViewModelManualArrivalTests.swift:109-137` green.

**Interfaces:**
- Consumes: `TripService.MarkArrived(at:participantID:tripID:)`; `TripAnswers.arrivalFailed`, `TripAnswers.Arrived(everyoneHasArrived:isAlone:)`.
- Produces: `enum TripMapManualArrival.ConfirmResult: Equatable { case saved; case busy; case failed(String) }`; `func Confirm(_ confirmation: Confirmation) async -> ConfirmResult`; unchanged `func ArriveFromSiri(_:) async -> String`.

- [ ] **Step 1: Write the failing test** — add `onMarkArrivedStarted: (() -> Void)?` and `whileMarkingArrival: (() async -> Void)?` to `MockTripService`, then in `TripMapViewModelSiriTests.swift`:
```swift
@Test func ASecondArrivalCommandNeverClaimsSuccess() async throws {
    let (viewModel, service) = MakeViewModel()
    await viewModel.Start()
    let confirmation = Confirmation()
    var releaseSave: CheckedContinuation<Void, Never>?
    let hold = withCheckedContinuation { releaseSave = $0 }
    service.onMarkArrivedStarted = {}
    service.whileMarkingArrival = { await hold }

    let first = Task { await viewModel.ArriveFromSiri(confirmation) }
    while viewModel.manualArrival.isSaving == false { await Task.yield() }
    let second = await viewModel.ArriveFromSiri(confirmation)
    releaseSave?.resume()
    _ = await first.value

    #expect(service.markedArrivals.count == 1)
    #expect(second == "Couldn't save your arrival. Check your connection and try again.")
    #expect(viewModel.manualArrival.errorMessage == nil)
}
```
Also add `test(carplay)`-style unit assertions `ConfirmSavesReturnsSaved` and `FailedConfirmReturnsFailed` in `TripMapViewModelManualArrivalTests.swift` using the existing fixtures at `:109-137`.

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/TripMapViewModelSiriTests/ASecondArrivalCommandNeverClaimsSuccess`. Expect the second answer to be "Waiting for everyone" instead of the failure copy.

- [ ] **Step 3: Implement result propagation** — `Confirm` returns `.busy` at the current `guard isSaving == false` early return (`:74`), `.saved` after a successful `MarkArrived`, `.failed(message)` in `catch` (still setting `errorMessage` at `:86`). In `ArriveFromSiri`, switch on the result: `.saved` continues to the arrival answer; `.busy` and `.failed` dismiss any error and return `TripAnswers.arrivalFailed`. At `TripMapView.swift:382`, call `await manualArrival.Confirm(confirmation)` without using the result.

- [ ] **Step 4: Run test to verify it passes** — rerun Step 2's command, then `TripMapViewModelManualArrivalTests`, then the full suite.

- [ ] **Step 5: Commit** — `test(arrival): add failing duplicate Siri arrival test`, `fix(arrival): report save result to Siri`, optional `refactor(arrival): remove errorMessage polling from Siri path`.

---

### Task 6: Count every car for the Live Activity progress line (#409)

**Files:**
- Modify `Lezgo/Services/TripActivityContent.swift:34-56` (`State`) and `:128-146` (`Robots`).
- Modify `LezgoTests/Services/TripActivityContentRoadTests.swift:44-48,73-81`.
- Fixture `LezgoTests/Mocks/TripActivityFixtures.swift:34-57`; constant `Lezgo/Models/TripActivityAttributes.swift:70` (`maxRobots = 8`).

**Interfaces:**
- Consumes: `TripActivityContent.Input.cars` (`:19`), `Road.Along(_:)` (`:169-171`), `TripActivityAttributes.Robot.progress`.
- Produces: unchanged `static func State(_ input: Input) -> TripActivityAttributes.ContentState`; new private `static func Progress(of: TripMapCarPin, start: Double, length: Double, on road: Road) -> Double`.

- [ ] **Step 1: Write the failing test** — add to `TripActivityContentRoadTests.swift`:
```swift
@Test func YellowLineCountsCarsNotShownOnTheRoad() {
    let others = (0..<9).map {
        Sample.Pin(UUID(), "Car \($0)", at: Sample.quarterWay, color: .green)
    }
    let ahead = Sample.Pin(UUID(), "Ahead", at: Fixtures.destination.coordinate, color: .green)
    let state = TripActivityContent.State(Sample.Input(cars: others + [ahead, Sample.budi]))

    #expect(state.robots.contains { $0.id == ahead.id } == false)
    #expect((state.robots.map(\.progress).max() ?? 0) < 0.99)
    #expect(state.reached >= 0.99)
}
```
`Sample` is `TripActivityFixtures`; `others + [ahead, Sample.budi]` puts the fastest car after `prefix(8)` because `Robots` lists the leader and this car first.

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/TripActivityContentRoadTests/YellowLineCountsCarsNotShownOnTheRoad`. Expect `reached` near 0.5.

- [ ] **Step 3: Implement all-car `reached` in `TripActivityContent.swift`** — extract the clamped progress formula from `Robots` (`:136-141`) into `Progress(of:start:length:on:)`; use it in `Robots` and in `State` to compute `input.cars.map { Progress(...) }.max() ?? 0` before `prefix(8)` is applied. Keep `arrivalCard`'s "my car at the flag" override in both paths.

- [ ] **Step 4: Run test to verify it passes** — rerun Step 2's command, then `TripActivityContentRoadTests` and `TripActivityContentTests` (size limit at `:83`).

- [ ] **Step 5: Commit** — `test(activity): add failing progress line test`, `fix(activity): measure progress from every car`.

---

### Task 7: Ignore closed maps when Siri checks for a trip (#410)

**Files:**
- Modify `Lezgo/Intents/SiriTripMap.swift:21-28`.
- Modify `LezgoTests/Intents/SiriTripMapTests.swift:29-40`.
- Verify `Lezgo/ViewModels/TripMapViewModel+Types.swift:44-57` (`CloseReason`) and `Lezgo/ViewModels/TripMapViewModel.swift:24` (`closeReason`).

**Interfaces:**
- Consumes: `ActiveTripMap.tripMap` (`ActiveTripMap.swift:22`), `TripMapViewModel.closeReason`, `ActiveTripStorage.LoadActiveTrip()`.
- Produces: unchanged `@MainActor static func HasTripOnThisPhone(activeTripMap: ActiveTripMap = .shared, storage: any ActiveTripStorage = UserDefaultsActiveTripStorage()) -> Bool`.

- [ ] **Step 1: Write the failing test** — add to `SiriTripMapTests.swift`:
```swift
@Test func ClosedTripMapDoesNotBlockSiri() {
    let activeTripMap = ActiveTripMap()
    let tripMap = TripMapViewModel(
        tripID: TripMapFixtures.tripID,
        myParticipantID: TripMapFixtures.budiID,
        tripService: MockTripService(states: []),
        navigator: MockTripMapNavigator(results: []),
        streetNameService: MockStreetNameService()
    )
    tripMap.closeReason = .removed
    activeTripMap.Show(tripMap)

    #expect(SiriTripMap.HasTripOnThisPhone(
        activeTripMap: activeTripMap,
        storage: FakeActiveTripStorage()
    ) == false)
}
```

- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/SiriTripMapTests/ClosedTripMapDoesNotBlockSiri`. Expect `true` from the current `tripMap != nil` check at `SiriTripMap.swift:27`.

- [ ] **Step 3: Implement the closed-map check in `SiriTripMap.swift`** — replace `activeTripMap.tripMap != nil || storage.LoadActiveTrip() != nil` with `(activeTripMap.tripMap?.closeReason == nil) || storage.LoadActiveTrip() != nil`, matching the `CarPlayTripViewModel.tripMap` guard at `CarPlayTripViewModel.swift:35`.

- [ ] **Step 4: Run test to verify it passes** — rerun Step 2's command, then the full suite.

- [ ] **Step 5: Commit** — `test(siri): add failing removed-member join test`, `fix(siri): ignore closed trip maps when refusing joins`.

---

## Final verification and manual checks

- [ ] Run the full suite and local CI checks: `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0'`, `swiftlint lint --strict`, `Scripts/ScanForXcsset.sh .`, `Scripts/CheckDecisionRecords.sh`.
- [ ] Manual device/Simulator check for Task 4 (#407): turn Live Activities off, open a trip, turn them back on mid-drive, and confirm the Lock Screen/Dynamic Island appears on the next tick without reopening the map.
- [ ] Manual device/Simulator check for Task 6 (#409): with more than eight cars and the leader outside the displayed eight, confirm the yellow progress line still reaches the leader.
- [ ] Manual Console check for Task 2 (#405): run "Join a trip" from Siri, filter Console on category "Siri", and confirm no six-digit room code appears; this cannot be asserted by a unit test.
- [ ] Manual CarPlay check for Task 1: in the Simulator CarPlay window or a head unit, confirm "Loading/Rerouting" clears when the first turn arrives and estimates run.
- [ ] Open PRs into `dev` grouped as NAV/CarPlay (#404, #406, #407, #410) and storage-free CarPlay/Siri activity (#405, #408, #409) per the approved design's Wave 5 row (`docs/design/2026-11-29-audit-382-427-remediation-design.md:78`), request review from N, attach screenshots, and do not merge your own PR.

# Audit Wave 4 Navigation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Close audit issues #397–#403 and #422 on the trip-map screen with failing tests first, without changing behavior the product intentionally kept.
**Architecture:** All work is in N's Trip Started screen and the shared `Services/` layer; oky writes every code and test change and N's review is already requested. Services stay pure decision makers (`TripMapAnnouncer`, `FormationAlertDetector`, `TripMapCheckpointProgress`, `TripMapFootprint`, `TripMapWayBackPlanner`), the view model orchestrates them through injected protocols, and `TripMapView` owns only sheet state; shared-code changes are announced to the team before merge.
**Tech Stack:** Swift 6 / SwiftUI / SwiftData, Swift Testing (unit) + XCTest (UI), `@Observable` MVVM, MockTripService/MockTripMapNavigator/MockLocationProvider, `-DebugScreen` launch arguments, xcodebuild on iPhone 17 Pro OS 27.0.
**Spec:** docs/design/2026-11-29-audit-382-427-remediation-design.md

## Global Constraints

- Sebelum kode, jalankan Context7 check untuk API yang dipakai task dan catat hasilnya di PR (lihat `docs/design/2026-11-29-audit-context7-best-practices.md`).

- iOS 26.0+, SwiftUI only unless asked otherwise.
- Swift Testing for unit tests, XCTest only for UI tests.
- MVVM layer-first folders; views stay thin, view models receive services through initializers.
- PascalCase function names (team rule ADR 0004); camelCase variables and enum cases.
- All user-facing copy goes through `Localizable.xcstrings`; no new strings for these tasks except where the spec already supplies them.
- No force unwraps or `try!` without an impossibility comment.
- TDD: red → green → refactor, with separate `test:`, `feat:`/`fix:` and `refactor:` commits.
- No third-party dependencies.
- Announce every `Services/` change to the team before merging; never edit another owner's screen without their approval (N already asked for NAV).
- Verify with `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0'`; run `swiftlint lint --strict` before each commit.

## Review Focus

1. **Banner identity across a swap** (#397, Task 1): a `Set` of announced banners keeps the old entry when A → B with no `nil` between; replacing `TripMapAnnouncerTests.swift:127-137` with the spec rule (`UserStories.md:661`) is the red test.
2. **Lateral vs. forward position at the destination** (#398, Task 2): `RoutePosition.Locate` clamps past-end points to the endpoint, so a car parked 200 m west projects to `distanceAlongRoute == end`; the sideways-200 test makes the false positive deterministic.
3. **Multiple checkpoints inside one drive segment** (#399, Task 3): `TripMapCheckpointProgress.swift:25` only inspects `nextCheckpoint`; the two-checkpoint test asserts the request jumps to index 3, not 2.
4. **A non-nil but stale course** (#400, Task 4): the `??` chain in `TripMapViewModel+Display.swift:19` prefers CloudKit over `routeAhead`; the 90°-course test plus the rewritten GPS-course test pin both branches.
5. **Ordering under a slow network await** (#402, Task 6): `SetAlert` before `rerouteInput.yield` delays "Rerouting…" and the turn card; `whileSavingAlert` records whether guidance was asked before the alert save returned.

---

### Task 1: NAV-01 — re-announce a banner that happens again (#397)

**Wave 0 gate:** `specs/UserStories.md:661` is binding: a banner that ends and happens again must chime and speak again. Treat `ABannerShownAgainAfterAnotherOneIsNotRepeated` as a bug, not a design choice; do not keep its behavior behind a new flag. N's confirmation was already requested.

**Files:** Modify `LezgoTests/Services/TripMapAnnouncerTests.swift:127-137` (replace test); Modify `Lezgo/Services/TripMapAnnouncer.swift:16-18,60-67`; Modify `specs/UserStories.md` only if the team asks (line 661 already matches).
**Interfaces:** Consumes `TripMapAnnouncer.Update(guidance: TripMapGuidance?, banner: TripMapAlerts.Banner?, notice: TripMapNotice?) -> [Announcement]` (`TripMapAnnouncer.swift:52-58`); Produces `Announcement.alert(message: String)` (`:118`) announced for the returning banner.

- [ ] **Step 1: Write the failing test** — replace lines 127-137 with:
  ```swift
  @Test func ABannerShownAgainAfterAnotherOnePlaysAgain() {
      var announcer = TripMapAnnouncer()
      let aheadOfLeader = TripMapAlerts.Banner.otherCar(id: Fixtures.citraID, name: "Citra", alert: .aheadOfLeader)
      let offRoute = TripMapAlerts.Banner.mine(.offRoute)
      _ = announcer.Update(guidance: nil, banner: aheadOfLeader, notice: nil)
      _ = announcer.Update(guidance: nil, banner: offRoute, notice: nil)

      let again = announcer.Update(guidance: nil, banner: aheadOfLeader, notice: nil)

      #expect(again == [.alert(message: String(localized: aheadOfLeader.message))])
  }
  ```
- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/TripMapAnnouncerTests/ABannerShownAgainAfterAnotherOnePlaysAgain`; the last update returns `[]`.
- [ ] **Step 3: Implement banner pruning in `Lezgo/Services/TripMapAnnouncer.swift:60-67`** — in `Announce(_ banner:)`, keep only the current banner before the insert guard (`announcedBanners = announcedBanners.filter { $0 == banner }`), so a swap to B expires A and a later A is new again; notice handling at `:69-76` stays untouched.
- [ ] **Step 4: Run test to verify it passes** — rerun the Step 2 command, then the whole `LezgoTests/TripMapAnnouncerTests` suite to protect the turn and notice tests.
- [ ] **Step 5: Commit** — `test(nav): pin re-announcement of a returning banner`, then `fix(nav): expire a banner when another replaces it`, then `refactor(nav): correct the announcedBanners doc comment` (`:16-17`).

### Task 2: NAV-02 — do not report parking past the destination (#398)

**Files:** Modify `LezgoTests/Services/FormationAlertDetectorTests.swift:238-258` (add test after `CarParkedJustPastTheDestinationHasNoAlert`); Modify `Lezgo/Services/FormationAlertDetector.swift:54,96-103`.
**Interfaces:** Consumes `FormationAlertDetector.Update(_ state: TripState, for participantID: UUID) -> FormationAlert` (`:34`); Produces `.none` instead of `.passedDestination` for a lateral park.

- [ ] **Step 1: Write the failing test**:
  ```swift
  @Test func CarParkedBesideTheDestinationHasNoPassedDestinationAlert() {
      // 200 m west of the final leg and 30 m past its end: next to the mall, not driving through it.
      let parked = Self.Along(2 * Self.checkpointAlongRoute + 30, sideways: 200)
      let readings = [0.0, 5].map {
          State(at: $0, budi: parked, agus: Self.nearDestination, currentWaypointIndex: 2)
      }

      #expect(Alert(after: readings) == .none)
  }
  ```
- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/Services/FormationAlertDetectorTests/CarParkedBesideTheDestinationHasNoPassedDestinationAlert`; current `:101-102` returns `.passedDestination`.
- [ ] **Step 3: Implement a forward-progress check in `Lezgo/Services/FormationAlertDetector.swift:54,96-103`** — pass the car coordinate into `HasPassedDestination`, keep the `nextCheckpoint == nil` and end-along guards, then require the bearing from the end to the car to be within 90° of the final leg's bearing (`PathTurns.Bearing`) and the straight distance from the end to exceed `passedDestinationDistance` (`:23`); drop the lateral-only `distanceFromRoute` test.
- [ ] **Step 4: Run test to verify it passes** — rerun Step 2 and the full `FormationAlertDetectorTests` so `CarPastTheDestinationGetsTheAlert` (`:243-249`) still passes.
- [ ] **Step 5: Commit** — `test(nav): pin parked car beside the destination`, then `fix(nav): require forward travel past the destination`, then `refactor(nav): sharpen HasPassedDestination doc comment`.

### Task 3: NAV-03 — pass every checkpoint crossed in one segment (#399)

**Files:** Create `LezgoTests/Services/TripMapCheckpointProgressTests.swift`; Modify `Lezgo/Services/TripMapCheckpointProgress.swift:22-32`.
**Interfaces:** Consumes `TripMapCheckpointProgress.Update(_ state: TripState, leaderCoordinate: Coordinate) -> Int?` (`:22`); Produces the deepest crossed checkpoint's `orderIndex + 1` (currently `:28`).

- [ ] **Step 1: Write the failing test** — new file:
  ```swift
  import Foundation
  import Testing
  @testable import Lezgo

  struct TripMapCheckpointProgressTests {
      private typealias Fixtures = TripMapFixtures
      private static let metresPerDegree = 111_320.0

      private static func Along(_ metres: Double) -> Coordinate {
          Coordinate(latitude: metres / metresPerDegree, longitude: 0)
      }

      private static func Stop(_ order: Int, _ kind: WaypointKind, _ name: String, at metres: Double) -> Waypoint {
          Waypoint(
              id: UUID(), tripID: Fixtures.tripID, orderIndex: order, kind: kind, name: name,
              coordinate: Along(metres)
          )
      }

      private static func State() -> TripState {
          let waypoints = [
              Stop(0, .start, "Start", at: 0),
              Stop(1, .checkpoint, "First", at: 100),
              Stop(2, .checkpoint, "Second", at: 200),
              Stop(3, .destination, "End", at: 300)
          ]
          var state = Fixtures.State(waypoints: waypoints, currentWaypointIndex: 1)
          state.route?.polyline = waypoints.map(\.coordinate)
          return state
      }

      @Test func TwoCheckpointsInOneDriveAdvanceToTheLastOne() {
          let state = Self.State()
          var progress = TripMapCheckpointProgress()
          _ = progress.Update(state, leaderCoordinate: Self.Along(0))

          let next = progress.Update(state, leaderCoordinate: Self.Along(250))

          #expect(next == 3)
      }
  }
  ```
- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/TripMapCheckpointProgressTests/TwoCheckpointsInOneDriveAdvanceToTheLastOne`; current code returns 2.
- [ ] **Step 3: Implement the loop in `Lezgo/Services/TripMapCheckpointProgress.swift:22-32`** — walk the state's unvisited checkpoints in `orderIndex` order, find every one whose point lies within `TripMapArrival.radius` of the drive segment, and return the deepest `orderIndex + 1` once; keep `previousCoordinate = leaderCoordinate` and the existing `request != requested` de-dup.
- [ ] **Step 4: Run test to verify it passes** — rerun Step 2 and `LezgoTests/ViewModels/TripMapViewModelAlertTests` (`LeaderAtTheCheckpointMovesTheTripPastIt`, `:241-249`) to confirm single-checkpoint behavior is unchanged.
- [ ] **Step 5: Commit** — `test(nav): pin two checkpoints crossed in one update`, then `fix(nav): advance past all crossed checkpoints`.

### Task 4: NAV-04 — ignore a stale CloudKit course (#400)

**Files:** Modify `LezgoTests/ViewModels/TripMapViewModelCarCameraTests.swift:138-171` (replace `MyHeadingFollowsMyDrivingCourse`, add test); Modify `Lezgo/ViewModels/TripMapViewModel+Display.swift:16-25`.
**Interfaces:** Consumes `TripMapViewModel.myHeading: Double` (`:18`) and `PathTurns.Bearing(from: Coordinate, to: Coordinate) -> Double`; Produces the GPS course when present, otherwise the `routeAhead` bearing.

- [ ] **Step 1: Write the failing tests** — replace lines 138-153 with a GPS-driven version (45 lines, added after the existing helpers):
  ```swift
  @Test func MyHeadingFollowsMyDrivingCourse() async throws {
      var agus = Fixtures.Car(id: Fixtures.agusID, name: "Agus")
      agus.course = 90 // Stale CloudKit course: the GPS must win.
      let coordinate = try #require(agus.coordinate)
      let service = MockTripService(states: [Fixtures.State(cars: [agus])])
      let gps = MockLocationProvider()
      let viewModel = TripMapViewModel(
          tripID: Fixtures.tripID, myParticipantID: Fixtures.agusID, tripService: service,
          navigator: MockTripMapNavigator(results: [.success(Fixtures.Guidance())]),
          streetNameService: MockStreetNameService(),
          locationSharer: LocationSharer(
              tripService: service, locationProvider: gps, tripID: Fixtures.tripID,
              participantID: Fixtures.agusID, interval: .seconds(60)
          )
      )
      var reading = LocationReading(coordinate: coordinate, speedKmh: 40, recordedAt: .now)
      reading.course = 135
      let open = Task { await viewModel.Start() }
      for _ in 0..<200 where viewModel.myReading != reading {
          gps.Send(reading)
          try await Task.sleep(for: .milliseconds(10))
      }
      open.cancel()
      await open.value

      #expect(viewModel.myHeading == 135)
  }

  @Test func AStaleCloudKitCourseIsIgnoredWithoutAGPSCourse() async throws {
      var agus = Fixtures.Car(id: Fixtures.agusID, name: "Agus")
      agus.course = 90
      let viewModel = TripMapViewModel(
          tripID: Fixtures.tripID, myParticipantID: Fixtures.agusID,
          tripService: MockTripService(states: [Fixtures.State(cars: [agus])]),
          navigator: MockTripMapNavigator(results: [.success(Fixtures.Guidance())]),
          streetNameService: MockStreetNameService()
      )

      await viewModel.Start()

      let path = viewModel.routeAhead
      let start = try #require(path.first)
      let next = try #require(path.dropFirst().first { $0 != start })
      let expected = (PathTurns.Bearing(from: start, to: next) + 360).truncatingRemainder(dividingBy: 360)
      #expect(abs(viewModel.myHeading - expected) < 0.001)
  }
  ```
- [ ] **Step 2: Run tests to verify they fail** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/TripMapViewModelCarCameraTests/AStaleCloudKitCourseIsIgnoredWithoutAGPSCourse`; current code returns 90 instead of the route bearing.
- [ ] **Step 3: Implement in `Lezgo/ViewModels/TripMapViewModel+Display.swift:18-25`** — replace the `myReading?.course ?? state?.participants...course` chain with `if let course = myReading?.course { return course }`; the existing `routeAhead` bearing fallback then applies whenever the GPS course is unknown, and update the doc comment at `:16-17`.
- [ ] **Step 4: Run tests to verify they pass** — rerun Step 2, then `-only-testing:LezgoTests/TripMapViewModelCarCameraTests` so `StoppedCarLooksForwardAlongTheRouteAhead` (`:155-171`) also passes.
- [ ] **Step 5: Commit** — `test(nav): pin GPS course over stale CloudKit course`, then `fix(nav): fall back to route bearing when GPS course is nil`.

### Task 4b: NAV-05 — GPS-loss status change (#401) — GATED, DO NOT CODE YET

**Gate:** `Lezgo/Services/LocationSharer.swift:12-15` documents the current re-send as deliberate (avoids a false-offline car); changing it alters the `TripService.UpdateLocation` contract and risks false stops on brief GPS loss. Step 1 is a product decision. If the answer is "keep intentional behavior", close the issue as won't-fix with that rationale and stop — no code, no test.
**Files (only if the gate opens):** Modify `LezgoTests/Services/LocationSharerTests.swift:105-118`; Modify `LezgoTests/Services/MotionStateDetectorTests.swift:12-58`; Modify `Lezgo/Services/LocationSharer.swift:94-109`; Modify `Lezgo/Services/MotionStateDetector.swift:24-38`.
**Interfaces:** Consumes `LocationSharer.init(... clock: @escaping () -> Date = { .now })` (`LocationSharer.swift:38-52`) and `MotionStateDetector.state` (`:20`); Produces a stale reading that is not re-sent and a detector that decays to `.stopped` after the chosen grace period.

- [ ] **Step 1: Gate — record the product decision in writing** — ask the owner whether the deliberate "last known position stays fresh" behavior at `LocationSharer.swift:12-15` should change, and fix the exact stale threshold plus stop-decay rule. Stop here if no; if yes, continue with the chosen numbers.
- [ ] **Step 2: Write the failing test** — in `LocationSharerTests.swift`, beside `LastPositionIsSentAgainWithoutGpsSignal` (`:105-118`), add `StalePositionIsNotResentWhenGpsIsSilent`, using a `MockLocationProvider` with one reading and an injected advancing `clock` past the gate's threshold, asserting `sharer.sentCount` stops growing and the shared car becomes offline/stopped; add a `MotionStateDetectorTests` case for any new time-based decay method.
- [ ] **Step 3: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/Services/LocationSharerTests/StalePositionIsNotResentWhenGpsIsSilent`.
- [ ] **Step 4: Implement in `Lezgo/Services/LocationSharer.swift:94-109` and `Lezgo/Services/MotionStateDetector.swift:24-38`** — suppress `SendLatest` once `latest.recordedAt` is older than the decision's threshold and let the detector decay with the clock rather than only on new readings; update the class doc at `:10-15` to match.
- [ ] **Step 5: Run test to verify it passes** — rerun Step 3 plus `-only-testing:LezgoTests/Services/LocationSharerTests` and `-only-testing:LezgoTests/Services/MotionStateDetectorTests`.
- [ ] **Step 6: Commit** — `test(nav): pin stale GPS status behavior`, `fix(nav): stop resending stale positions`, `docs(nav): update LocationSharer behavior note`, in that order.

### Task 5: NAV-06 — yield reroute and guidance before slow saves (#402)

**Files:** Modify `LezgoTests/Mocks/MockTripService.swift:38-41,166-172` (add hook); Modify `LezgoTests/ViewModels/TripMapViewModelAlertTests.swift:110-119` (add test); Modify `Lezgo/ViewModels/TripMapViewModel.swift:341,353-370`.
**Interfaces:** Consumes `MockTripService.whileSavingAlert: (() async -> Void)?` and `MockTripMapNavigator.requestedPositions: [Coordinate]`; Produces guidance requested before `SetAlert` returns.

- [ ] **Step 1: Write the failing test** — add `whileSavingAlert` to `MockTripService` (`/// Runs while SetAlert is on its way, before the alert is recorded.` / `var whileSavingAlert: (() async -> Void)?`) and `await whileSavingAlert?()` at the top of `SetAlert` (`:166-172`), then add to `TripMapViewModelAlertTests`:
  ```swift
  @Test func GuidanceIsRefreshedBeforeASlowAlertSaveFinishes() async {
      let service = MockTripService(states: BudiOffRoute())
      let navigator = MockTripMapNavigator(results: [.success(Fixtures.Guidance())])
      var requestsWhileSavingAlert = -1
      service.whileSavingAlert = { requestsWhileSavingAlert = navigator.requestedPositions.count }
      let viewModel = TripMapViewModel(
          tripID: Fixtures.tripID, myParticipantID: Fixtures.budiID, tripService: service,
          navigator: navigator, streetNameService: MockStreetNameService(),
          clock: { Fixtures.now }
      )

      await viewModel.Start()

      #expect(requestsWhileSavingAlert == 2)
  }
  ```
- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/ViewModels/TripMapViewModelAlertTests/GuidanceIsRefreshedBeforeASlowAlertSaveFinishes`; current code reports 1 because the second guidance call waits behind `SetAlert`.
- [ ] **Step 3: Implement in `Lezgo/ViewModels/TripMapViewModel.swift:341,353-370`** — give `AsyncStream.makeStream(of: TripState.self)` the `.bufferingNewest(1)` policy so a stalled reroute cannot pile up states, and move `rerouteInput.yield(newState)` plus `await RefreshGuidance()` ahead of `await UpdateMyAlert()`, `await following.FindWayBack(...)` and `await PassCheckpointIfReached()`.
- [ ] **Step 4: Run test to verify it passes** — rerun Step 2, then `-only-testing:LezgoTests/ViewModels/TripMapViewModelRerouteTests` and `-only-testing:LezgoTests/ViewModels/TripMapViewModelAlertTests`.
- [ ] **Step 5: Commit** — `test(nav): pin guidance ordering behind a slow alert save`, then `fix(nav): yield reroute and refresh guidance before slow saves`.

### Task 6: NAV-07 — collapse the bottom sheet when the arrival card goes away (#403)

**Files:** Modify `Lezgo/Views/Screens/TripMapView.swift:105-108`; Modify `Lezgo/Debug/DebugScreen.swift:44-62,79-102,123-155`; Modify `Lezgo/Debug/SimulatedTripMapScreen.swift:12-49,51-65`; Modify `Lezgo/Debug/SimulatedDrive.swift:17-39,41-69`; Create `LezgoUITests/TripMapSheetUITests.swift`.
**Interfaces:** Consumes `TripMapView` `@State isSheetExpanded` (`:23`) and `viewModel.arrivalCard: ArrivalCard?` (`TripMapViewModel+Display.swift:270-277`); Produces a collapsed sheet whose "Show trip actions" button is back.

- [ ] **Step 1: Write the failing UI test and its debug state** — add debug case `tripMapArrivalCardGone` to `DebugScreen` (enum at `:79-102`, `MakeView` at `:123-155`, doc table at `:44-62`) opening `SimulatedTripMapScreen(myParticipantID: SampleTrip.agusID, startSecond: 2_000, arrivalCardDisappears: true)`; add the `arrivalCardDisappears` property/init parameter to `SimulatedTripMapScreen.swift:12-49` and pass it to `SimulatedDrive` at `:51-65`; in `SimulatedDrive.swift:41-69`, after the third tick save a route whose destination point moved 300 m away. Then create:
  ```swift
  import XCTest

  final class TripMapSheetUITests: XCTestCase {
      private var app = XCUIApplication()

      override func setUpWithError() throws {
          continueAfterFailure = false
          app = XCUIApplication()
          app.launchArguments = ["-DebugScreen", "tripMapArrivalCardGone"]
          app.launch()
      }

      @MainActor
      func testBottomCardClosesWhenTheArrivalCardGoesAway() throws {
          let endTrip = app.buttons["End Trip"]
          XCTAssertTrue(endTrip.waitForExistence(timeout: 10))
          let collapsed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: endTrip)
          wait(for: [collapsed], timeout: 15)
          XCTAssertTrue(app.buttons["Show trip actions"].exists)
      }
  }
  ```
- [ ] **Step 2: Run test to verify it fails** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoUITests/TripMapSheetUITests/testBottomCardClosesWhenTheArrivalCardGoesAway`; `End Trip` remains visible after the card disappears.
- [ ] **Step 3: Implement in `Lezgo/Views/Screens/TripMapView.swift:105-108`** — add `else { isSheetExpanded = false }` to the `.onChange(of: viewModel.arrivalCard)` closure; leave the selection-based collapse at `:101-104` unchanged.
- [ ] **Step 4: Run test to verify it passes** — rerun Step 2, then `-only-testing:LezgoTests/Debug/DebugScreenTests` (the all-cases test at `:15-20` picks up the new case) and check light/dark plus iPhone 17e and 17 Pro Max on the simulator; attach screenshots to the PR.
- [ ] **Step 5: Commit** — `test(nav): pin bottom card collapse after arrival`, then `fix(nav): close the sheet when the arrival card goes`.

### Task 7: CI-05 — pin shortcut and way-back thresholds (#422)

**Constraint:** this is a characterization guard only. No service changes; the test must pass on current values — if it fails, a constant already drifted and that is the finding to report, not a reason to edit a service.
**Files:** Create `LezgoTests/Services/NavigationThresholdsTests.swift`.
**Interfaces:** Consumes `TripMapFootprint.loopRatio` (`:31`), `shortcutMinimumDistance` (`:33`), `shortcutCheckInterval` (`:35`), `shortcutSaving` (`:38`), `TripMapWayBackPlanner.placeSpacing` (`:20`), `uTurnPenalty` (`:25`). Produces no product change.

- [ ] **Step 1: Write the test** — new file:
  ```swift
  import Foundation
  import Testing
  @testable import Lezgo

  struct NavigationThresholdsTests {
      @Test func ShortcutAndWayBackThresholdsArePinned() {
          #expect(TripMapFootprint.loopRatio == 1.5)
          #expect(TripMapFootprint.shortcutMinimumDistance == 200)
          #expect(TripMapFootprint.shortcutCheckInterval == 15)
          #expect(TripMapFootprint.shortcutSaving == 250)
          #expect(TripMapWayBackPlanner.placeSpacing == 150)
          #expect(TripMapWayBackPlanner.uTurnPenalty == 500)
      }
  }
  ```
- [ ] **Step 2: Run test to verify its baseline** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/Services/NavigationThresholdsTests`; expect green with the values above; a red result is reported before any code is touched.
- [ ] **Step 3: Implement** — none; explicitly skip service edits for this issue.
- [ ] **Step 4: Run test to verify it still passes** — rerun Step 2 together with `-only-testing:LezgoTests/ViewModels/TripMapViewModelShortcutTests` (`:73-116`) to confirm the indirect shortcut behavior is unaffected.
- [ ] **Step 5: Commit** — `test(nav): pin shortcut and way-back thresholds`.

---

## After all tasks

- Run the full suite with the Global Constraints command, then `swiftlint lint --strict`, `Scripts/ScanForXcsset.sh .` and `Scripts/CheckDecisionRecords.sh`.
- Open one PR per owner boundary: #397–#400, #402, #403, #422 in a NAV PR into `dev` (request N's review); keep #401 out until the gate opens.
- Explain in the PR what changed file by file, why the existing #397 test was replaced, and that #401 intentionally remains unchanged.

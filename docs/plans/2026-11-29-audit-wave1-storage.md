# Storage audit fixes (#382–#391) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the ten storage findings #382–#391 with failing tests first, keeping `LiveTripService` and `InMemoryTripService` identical and continuing the two existing local branches instead of restarting them.
**Architecture:** All work is in shared `Services/` and its tests: seat claims become race-safe and clean up reliably, trip/participant writes become conditional and field-scoped, and leader/join/end checks use fresh records instead of lagging CloudKit queries. `LiveTripService` and `InMemoryTripService` follow one `TripService` contract; UI callers need no code change because `TripServiceError.message` already covers every new error. Four PR-sized groups: (#382, #389), (#387, #383, #385, #388), (#386), (#384, #390, #391); every shared-code change is announced to the team before the PR.
**Tech Stack:** Swift 6 on iOS 26.0, CloudKit (`CKModifyRecordsOperation.RecordSavePolicy`), Swift Testing with `FakeCloudServer`/`FakeCloudDatabase`/`TripPhones`/`SeatPhones`, Git branches off `dev`, `xcodebuild` on iPhone 17 Pro OS 27.0.
**Spec:** docs/design/2026-11-29-audit-382-427-remediation-design.md

## Global Constraints

- Sebelum kode, jalankan Context7 check untuk API yang dipakai task dan catat hasilnya di PR (lihat `docs/design/2026-11-29-audit-context7-best-practices.md`).

- iOS 26.0+, Xcode 27.1.
- SwiftUI for UI; this wave changes no views.
- Swift Testing (`@Test`, `#expect`, `#require`) for unit tests; XCTest with lowercase `test...` only for UI tests (none in this wave).
- MVVM layer-first; service logic stays in `Lezgo/Services/`, never in a view.
- PascalCase function and method names; camelCase variables and cases; team rule overrides Apple naming advice.
- String Catalog for all user copy; `TripServiceError.message` already supplies `.conflict` and `.noNetwork` copy (`Lezgo/Services/TripServiceError.swift:29-40`), so no new strings are needed.
- No force unwrap or `try!`; use `#require` in tests.
- TDD red → green → refactor with separate `test:`, `feat:`/`fix:` and `refactor:` commits; every commit builds.
- No third-party dependencies.
- Shared code (`Services/`, `Models/`, `TripService` contract, `TripSync.md`) is announced to the team before it changes; Home (R) and Siri (N) owners are told about the `.conflict` join outcome before Task 10 merges.
- Verify with `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0'` (plus `-only-testing:` commands below).
- Continue `bugfix/issue-382-deterministic-participant-id` (commits `8dca0f4`, `9d74d9c`) and canonical `bugfix/issue-383-conditional-trip-save-clean` (commits `abe254b`…`dd381dc`); never recreate them. `bugfix/issue-383-conditional-trip-save` (without `-clean`) is left untouched.
- Rebase onto `dev` with `git pull --rebase origin dev` and push with `--force-with-lease`; never force-push a trunk branch, never merge your own PR.

## Review Focus

- Deterministic member IDs vs. the pre-seat participant query: `TwoPhonesJoiningTheSameTripAtOnceKeepOneCar` (Task 1) must still pass with `FreezeQueryIndex()`.
- A refused seat claim whose rollback delete fails: `RefusedSeatClaimRetriesCleanupAndDeletesTheOrphan` (Task 2) must leave no joinable orphan and must not report success.
- Stale `Trip` records overwriting a newer route version or reopening an ended trip: `ConcurrentCheckpointAndRouteChangeKeepTheNewRouteVersion` and `RouteChangeAfterEndTripDoesNotReopenTheTrip` (Task 4) already encode the race.
- `SetLeader`/`RemoveParticipants` reading a lagging query: `SetLeaderFindsAMemberWhoJoinedAfterTheQueryIndexFroze` (Task 5) pins the fix that `NewlyJoinedMemberIsRemovedEvenWhenTheQueryIndexLags` (Task 7) relies on.
- Other-account resume and duplicate room codes: `AnotherAccountCannotResumeSomeoneElsesParticipant` (Task 8) and `TwoOpenTripsWithTheSameRoomCodeRefuseJoining` (Task 10) pin the contract changes screens depend on.

---

### Task 1: #382 — one car per account when two phones join at once

**Files:**
- Modify: `Lezgo/Models/Participant.swift:8` (import), `:41-48` (insert helper), `:50-65` (`Joining` signature)
- Modify: `Lezgo/Services/LiveTripService.swift:99-102`, `Lezgo/Services/InMemoryTripService.swift:94-100`
- Test: `LezgoTests/Models/ParticipantTests.swift:47`, `LezgoTests/Services/TripServiceSeatTests.swift:116`
- Modify: `CloudKit/TripSync.md:95`

**Interfaces:**
- Consumes: `Participant.Joining(tripID:userRecordID:profile:isLeader:at:)`, `SeatPhones.server` (`LezgoTests/Mocks/SeatPhones.swift:21,46`).
- Produces: `Participant.MemberID(forAccount:in:) -> UUID` and `Joining(id: UUID? = nil, ...)` — Task 2 uses `id:` to build an orphan record.

- [ ] **Step 1: Recover the failing tests** — do not retype them; bring commit `8dca0f4` onto the task branch. `MemberIDIsStablePerAccountAndTrip` asserts `id == MemberID(forAccount:in:)` for the same account+trip and `!=` for another account and another trip. `TwoPhonesJoiningTheSameTripAtOnceKeepOneCar` freezes the query index after `phones.other.CreateTrip`, runs both `phones.first` and `phones.second` joins with `async let`, and asserts identical `myParticipantID` and `state.participants.count == 2` after `CatchUpQueryIndex()`.
- [ ] **Step 2: Verify red** — `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/TripServiceSeatTests/TwoPhonesJoiningTheSameTripAtOnceKeepOneCar` on parent `cf40bf3` fails: two member records with the same `userRecordID`.
- [ ] **Step 3: Implement `Participant.MemberID(forAccount:in:)`** — SHA-256 of account bytes + `tripID.uuid` prefixed to 16 bytes, used as the `id:` argument in both `JoinTrip` implementations (already in commit `9d74d9c`; rebase, do not rewrite).
- [ ] **Step 4: Verify green** — rerun Step 2 and the full `LezgoTests/Services` suite; both `TripPhones.Kind` variants still pass.
- [ ] **Step 5: Commit** — existing history is `test(seat): reproduce two phones joining one trip at once` then `fix(seat): derive a member id from the account and trip`; add only a new commit if rebase resolution changed a file.

### Task 2: #389 — a refused seat claim must not leave a joinable orphan trip

**Files:**
- Modify: `Lezgo/Services/LiveTripService+Seat.swift:88-95` (`ClaimSeat`), `:117` (new constant)
- Test: `LezgoTests/Services/LiveTripServiceTests.swift:128` (append after `LocationIsSavedWithOneRequest`); helper next to `GatedCloudDatabase` at branch `:47-73`
- Modify: `CloudKit/TripSync.md:277`

**Interfaces:**
- Consumes: `ClaimSeat(tripID:participantID:undoingWith:)` (`:88`) and `Participant.Joining(id:)` from Task 1.
- Produces: no signature change; cleanup retries and rethrows a translated `TripServiceError` after all retries fail.

- [ ] **Step 1: Write the failing tests** — add a private `CleanupFailureCloudDatabase` forwarding every `CloudDatabase` method to `FakeCloudDatabase` like `GatedCloudDatabase`, failing `Delete` `failuresBeforeSuccess` times and counting `deleteAttempts`. Then:

```swift
@Test func RefusedSeatClaimRetriesCleanupAndDeletesTheOrphan() async throws {
    let server = FakeCloudServer()
    let database = CleanupFailureCloudDatabase(
        fake: FakeCloudDatabase(server: server, userRecordName: "_agus0001"), failuresBeforeSuccess: 1
    )
    let phone = LiveTripService(database: database, clock: { TripFixtures.now })
    let created = try await phone.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
    database.FailDeletes()
    let orphanID = UUID()
    let orphan = TripRecordMapper.MakeRecord(Participant.Joining(
        id: orphanID, tripID: UUID(), userRecordID: "_agus0001", profile: nil, isLeader: false, at: TripFixtures.now
    ))
    await #expect(throws: TripServiceError.alreadyInTrip) {
        try await phone.ClaimSeat(tripID: UUID(), participantID: UUID(), undoingWith: [orphan])
    }
    #expect(database.deleteAttempts == 2)
    #expect(server.records[TripRecordMapper.RecordID(orphanID)] == nil)
    #expect(try await phone.MyTrip()?.state.trip.id == created.state.trip.id)
}

@Test func RefusedSeatClaimReportsCleanupFailureAfterRetries() async throws {
    let server = FakeCloudServer()
    let database = CleanupFailureCloudDatabase(
        fake: FakeCloudDatabase(server: server, userRecordName: "_agus0001"), failuresBeforeSuccess: 3
    )
    let phone = LiveTripService(database: database, clock: { TripFixtures.now })
    _ = try await phone.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
    database.FailDeletes()
    let orphan = TripRecordMapper.MakeRecord(Participant.Joining(
        id: UUID(), tripID: UUID(), userRecordID: "_agus0001", profile: nil, isLeader: false, at: TripFixtures.now
    ))
    await #expect(throws: TripServiceError.noNetwork) {
        try await phone.ClaimSeat(tripID: UUID(), participantID: UUID(), undoingWith: [orphan])
    }
}
```
- [ ] **Step 2: Verify red** — `-only-testing:LezgoTests/LiveTripServiceTests/RefusedSeatClaimRetriesCleanupAndDeletesTheOrphan`; expected failure: `deleteAttempts == 1`, orphan still in `server.records`, and the second test sees no error because `try?` swallowed it.
- [ ] **Step 3: Implement cleanup in `ClaimSeat`** — in the `catch` (`:91-94`), skip the loop when `records.isEmpty`; retry `database.Delete(records.map(\.recordID))` up to `Self.cleanupAttempts = 3`, then rethrow `TripServiceError(cloudKitError: lastCleanupError)` if cleanup never succeeded, otherwise rethrow the original claim error.
- [ ] **Step 4: Verify green** — rerun Steps 1–2; confirm `JoinedTheSameTripFromAnotherPhoneKeepsOneCar` (`TripServiceSeatTests.swift:108`) and `TwoPhonesCreatingAtTheSameTimeCannotBothWin` (`:70`) still pass.
- [ ] **Step 5: Commit** — `test(seat): reproduce a seat claim whose rollback delete fails`, then `fix(seat): retry seat cleanup and propagate its failure`.

### Task 3: #387 — participant profile saves must not restore stale coordinates

**Files:**
- Modify: `Lezgo/Services/TripRecordMapper.swift:16` (nested `ParticipantField`), `:91-107` (field-scoped `Write`)
- Modify: `Lezgo/Services/LiveTripService.swift:204-212`, `:244-250`, `:265-277`, `:320-327`, `:330-338`
- Test: `LezgoTests/Services/TripRecordMapperTests.swift:156`
- Modify: `CloudKit/TripSync.md:256,286`

**Interfaces:**
- Consumes: `TripRecordMapper.Write(_:into:)` (`:92`) and `WriteLocation(_:into:)` (`:137`).
- Produces: `TripRecordMapper.ParticipantField` (cases `.alert`, `.wayBack`, `.arrivedAtWaypointID`, `.profile`) and `TripRecordMapper.Write(_ participant: Participant, fields: Set<ParticipantField>, into record: CKRecord)`; `ChangeParticipant(_:tripID:fields:_:)` — Task 6's `SetLeader` uses the `.alert` case indirectly through `SetAlert`.

- [ ] **Step 1: Write the failing test** — append to `TripRecordMapperTests.swift`:

```swift
@Test func ProfileWriteKeepsTheLatestLocation() {
    let record = TripRecordMapper.MakeRecord(TripFixtures.Participant())
    record["latitude"] = -7.25
    record["longitude"] = 112.75
    record["speedKmh"] = 55
    record["course"] = 90.0
    var stale = TripFixtures.Participant()
    stale.coordinate = TripFixtures.ciputraWorld
    stale.speedKmh = 0
    stale.course = nil
    stale.displayName = "New name"
    TripRecordMapper.Write(stale, fields: [.profile], into: record)
    #expect(record["displayName"] as? String == "New name")
    #expect(record["latitude"] as? Double == -7.25)
    #expect(record["longitude"] as? Double == 112.75)
    #expect(record["speedKmh"] as? Double == 55)
    #expect(record["course"] as? Double == 90.0)
}
```
- [ ] **Step 2: Verify red** — `-only-testing:LezgoTests/TripRecordMapperTests/ProfileWriteKeepsTheLatestLocation`; expected compile failure on the missing `ParticipantField`/overload, then assertion failure on `latitude` if the old all-fields `Write` is called.
- [ ] **Step 3: Implement field-scoped writes** — add nested `enum ParticipantField: String` and `Write(_:fields:into:)` switching on the set: `.profile` writes `displayName`, `carDescription`, `avatar`; `.alert`, `.wayBack`, `.arrivedAtWaypointID` write only their keys with the same encoding as the current `Write`. Add `fields:` to `ChangeParticipant` (`:265`) and pass `[.alert]` from `SetAlert`, `[.wayBack]` from `SetWayBack`, `[.arrivedAtWaypointID]` from `MarkArrived`, `[.profile]` from `UpdateProfile`.
- [ ] **Step 4: Verify green** — rerun Step 2 and `LezgoTests/Services/TripServiceNameTests.swift` plus `TripServiceWayBackTests.swift`; a position save followed by a profile save keeps the fresh coordinate.
- [ ] **Step 5: Commit** — `test(sync): reproduce profile save overwriting a newer position`, then `fix(sync): write only the participant fields that changed`.

### Task 4: #383 — conditional trip save with retry (continue the `-clean` branch)

**Files:**
- Modify: `Lezgo/Services/LiveTripService.swift:255-263` (`ChangeTrip`), `:363-395` (`ReplaceRoute` moved out)
- Create (already on branch): `Lezgo/Services/LiveTripService+ReplaceRoute.swift`
- Test (already on branch): `LezgoTests/Services/LiveTripServiceTests.swift:16-28,129-246`
- Modify: `CloudKit/TripSync.md:282,288`

**Interfaces:**
- Consumes: `FakeCloudServer.FreezeQueryIndex()` and the `TripSaveGate`/`GatedCloudDatabase` helpers already committed at branch `:18-73`.
- Produces: `static let tripSaveAttempts = 3` and internal `ReplaceRoute(_:with:by:allowing:keepsDestination:_:)`; these names are referenced by the docs row and by no other task.

- [ ] **Step 1: Recover the failing tests** — from `bugfix/issue-383-conditional-trip-save-clean` commit `abe254b` take `ConcurrentCheckpointAndRouteChangeKeepTheNewRouteVersion` (asserts `state.trip.routeVersion == 2 && state.route?.version == 2`) and from `95d9f99` take `RouteChangeAfterEndTripDoesNotReopenTheTrip` (asserts `state.trip.status == .ended`). Do not retype them; do not use the non-`-clean` branch, whose `24fdb51` duplicates Task 1's join test.
- [ ] **Step 2: Verify red** — on `cf40bf3` without the fix commits, `-only-testing:LezgoTests/LiveTripServiceTests/ConcurrentCheckpointAndRouteChangeKeepTheNewRouteVersion` fails with route version 1 after the stale checkpoint save wins.
- [ ] **Step 3: Apply the existing implementation commits** — `64dc9ca` makes `ChangeTrip` save with `.ifServerRecordUnchanged` and retry on `.conflict`; `bb87d62` does the same for `ReplaceRoute`; `429118c`/`dd381dc` move it to its own file; `6fc6952` updates `TripSync.md`. Rebase them onto the Task 1/2 branch; resolve conflicts in `LiveTripService.swift` by keeping both `tripSaveAttempts` and the Task 2 `ClaimSeat` cleanup.
- [ ] **Step 4: Verify green** — rerun both `-only-testing:` commands for the two tests plus the whole `LiveTripServiceTests` suite.
- [ ] **Step 5: Commit** — history is already `test:`, `fix:`, `test:`, `fix:`, `docs:`, `refactor:`, `fix:`; add a commit only for rebase conflict resolution.

### Task 5: #385 — hand over to a member the query index cannot see yet

**Files:**
- Modify: `Lezgo/Services/TripRecordReader.swift:162-168` (`KnownParticipant`)
- Modify: `Lezgo/Services/LiveTripService.swift:142-161` (membership check at `:146`)
- Test: `LezgoTests/Services/LiveTripServiceTests.swift:246` (append); `LezgoTests/Mocks/TripPhones.swift:29-55` (expose `server` for Task 7)
- Modify: `CloudKit/TripSync.md:283`

**Interfaces:**
- Consumes: `FakeCloudServer.FreezeQueryIndex()`, `Phone(_:makeRoomCode:)` (`LiveTripServiceTests.swift:18-28`).
- Produces: `TripRecordReader.KnownParticipant(_ id: UUID, of tripID: UUID) async throws -> Participant?` used by `SetLeader`, and `TripPhones.server: FakeCloudServer?` used by Task 7's test.

- [ ] **Step 1: Write the failing test** — append to `LiveTripServiceTests.swift`:

```swift
@Test func SetLeaderFindsAMemberWhoJoinedAfterTheQueryIndexFroze() async throws {
    let agus = Phone("_agus0001")
    let budi = Phone("_budi7F3A")
    let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
    server.FreezeQueryIndex()          // the trip is visible, Budi's new participant is not
    let joined = try await budi.JoinTrip(roomCode: created.state.trip.roomCode, profile: nil)
    try await agus.SetLeader(joined.myParticipantID, tripID: created.state.trip.id,
                             replacing: created.myParticipantID)
    #expect(try await agus.FetchTrip(tripID: created.state.trip.id).leader?.id == joined.myParticipantID)
}
```
- [ ] **Step 2: Verify red** — `-only-testing:LezgoTests/LiveTripServiceTests/SetLeaderFindsAMemberWhoJoinedAfterTheQueryIndexFroze`; expected `.notFound` from `:146-148`.
- [ ] **Step 3: Implement fresh membership lookup** — add `KnownParticipant(_:of:)` fetching `TripRecordMapper.RecordID(id)` and returning the participant only when `tripID` matches; refactor `KnownParticipants` (`:164`) to call it; replace `reader.Participants(of:)` in `SetLeader` with `try await reader.KnownParticipant(newLeaderID, of: tripID) != nil`.
- [ ] **Step 4: Verify green** — rerun Step 2 and `TripServiceGroupTests/LeaderHandsOverTheLead` / `NewLeaderMustBeInTheTrip` for both kinds.
- [ ] **Step 5: Commit** — `test(sync): reproduce a handover hidden by a lagging member query`, then `fix(sync): check SetLeader membership by record ID`.

### Task 6: #388 — clearing the old leader's alert is best-effort with retry

**Files:**
- Modify: `Lezgo/Services/LiveTripService.swift:153-160` (alert clear), `:266` (new constant)
- Test: `LezgoTests/Services/LiveTripServiceTests.swift` (append after Task 5's test)
- Modify: `CloudKit/TripSync.md:283`

**Interfaces:**
- Consumes: `SetLeader` (after Task 5), `FormationAlert.none`, `ChangeParticipant(..., fields: [.alert], ...)` from Task 3.
- Produces: no signature change; a failed alert save never throws from `SetLeader`.

- [ ] **Step 1: Write the failing test** — add `AlertClearFailureCloudDatabase` (same forwarding shape as `CleanupFailureCloudDatabase`, failing only the first `Save` whose record holds `alert == FormationAlert.none.rawValue`, counting `alertClearAttempts`):

```swift
@Test func HandoverSucceedsWhenTheFirstAlertClearFails() async throws {
    let server = FakeCloudServer()
    let database = AlertClearFailureCloudDatabase(
        fake: FakeCloudDatabase(server: server, userRecordName: "_agus0001")
    )
    let agus = LiveTripService(database: database, clock: { TripFixtures.now })
    let budi = LiveTripService(database: FakeCloudDatabase(server: server, userRecordName: "_budi7F3A"),
                               clock: { TripFixtures.now })
    let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
    let joined = try await budi.JoinTrip(roomCode: created.state.trip.roomCode, profile: nil)
    try await budi.SetAlert(.offRoute, participantID: joined.myParticipantID, tripID: created.state.trip.id)
    try await agus.SetLeader(joined.myParticipantID, tripID: created.state.trip.id,
                             replacing: created.myParticipantID)
    let state = try await agus.FetchTrip(tripID: created.state.trip.id)
    #expect(state.leader?.id == joined.myParticipantID)
    #expect(state.participants.first { $0.id == joined.myParticipantID }?.alert == .none)
    #expect(database.alertClearAttempts == 2)
}
```
- [ ] **Step 2: Verify red** — `-only-testing:LezgoTests/LiveTripServiceTests/HandoverSucceedsWhenTheFirstAlertClearFails`; expected `SetLeader` to throw `.noNetwork` while the trip already shows the new leader.
- [ ] **Step 3: Implement best-effort clear** — replace the single save at `:160` with `for _ in 0..<Self.alertClearAttempts` (3) around the same `.changedKeys` save of the `alert` key only; return on success and ignore every failure after the last attempt. Never rethrow, so a completed handover stays reported as success, and never write other participant fields (ADR 0024 stale-alert risk).
- [ ] **Step 4: Verify green** — rerun Step 2; `SecondPickOfANewLeaderLoses` (`TripServiceGroupTests.swift:79`) still throws `.conflict` from the conditional trip save, not from the alert clear.
- [ ] **Step 5: Commit** — `test(sync): reproduce a failed alert clear after a successful handover`, then `fix(sync): make leader alert clearing best-effort with retry`.

### Task 7: #386 — remove the exact requested participants, not a stale query result

**Files:**
- Modify: `Lezgo/Services/LiveTripService.swift:130-137`
- Test: `LezgoTests/Services/TripServiceGroupTests.swift:46` (append; uses `TripPhones.server` from Task 5)
- Modify: `CloudKit/TripSync.md:284`

**Interfaces:**
- Consumes: `reader.OpenTrip`, `database.Delete`, `FakeCloudServer.FreezeQueryIndex()`.
- Produces: no signature change.

- [ ] **Step 1: Write the failing test** — append to `TripServiceGroupTests.swift`:

```swift
@Test func NewlyJoinedMemberIsRemovedEvenWhenTheQueryIndexLags(kind: TripPhones.Kind) async throws {
    let phones = TripPhones(kind)
    let created = try await phones.agus.CreateTrip(
        plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil
    )
    phones.server?.FreezeQueryIndex()
    let joined = try await phones.budi.JoinTrip(roomCode: created.state.trip.roomCode, profile: nil)
    try await phones.agus.RemoveParticipants(
        [joined.myParticipantID], tripID: created.state.trip.id, by: created.myParticipantID
    )
    let state = try await phones.agus.FetchTrip(tripID: created.state.trip.id)
    #expect(state.participants.contains { $0.id == joined.myParticipantID } == false)
}
```
- [ ] **Step 2: Verify red** — `-only-testing:LezgoTests/TripServiceGroupTests/NewlyJoinedMemberIsRemovedEvenWhenTheQueryIndexLags`; `.live` case fails because `reader.Participants` (`:134`) cannot see Budi.
- [ ] **Step 3: Implement** — in `RemoveParticipants`, keep `OpenTrip` and the leader guard (`:132-133`), then call `database.Delete(participantIDs.map { TripRecordMapper.RecordID($0) })` directly; `FakeCloudServer.Delete` and CloudKit both tolerate already-deleted IDs.
- [ ] **Step 4: Verify green** — rerun Step 2 and `LeaderRemovesMembers` / `LeaderCannotRemoveThemselves` (`:38,59`) for both kinds.
- [ ] **Step 5: Commit** — `test(sync): reproduce a removal lost to a lagging member query`, then `fix(sync): delete the requested participant IDs directly`.

### Task 8: #384 — `ResumeTrip` must verify account ownership (Live + InMemory)

**Files:**
- Modify: `Lezgo/Services/LiveTripService+Seat.swift:24-33`
- Modify: `Lezgo/Services/InMemoryTripService+Seat.swift:20-30`
- Modify: `Lezgo/Services/TripService.swift:41-45` (contract doc)
- Test: `LezgoTests/Services/TripServiceSeatTests.swift:233`
- Modify: `CloudKit/TripSync.md:279`

**Interfaces:**
- Consumes: `SeatPhones.first/second` share `_agus0001`, `other` is `_budi7F3A` (`SeatPhones.swift:15,30-46`).
- Produces: no signature change; an account mismatch throws `.notFound`, matching the removed-member case at `TripServiceSeatTests.swift:211`.

- [ ] **Step 1: Write the failing test** — append to `TripServiceSeatTests.swift`:

```swift
@Test func AnotherAccountCannotResumeSomeoneElsesParticipant(kind: TripPhones.Kind) async throws {
    let phones = SeatPhones(kind)
    let created = try await phones.other.CreateTrip(plan: plan, profile: nil)
    let joined = try await phones.first.JoinTrip(roomCode: created.state.trip.roomCode, profile: nil)
    let tripID = created.state.trip.id
    await #expect(throws: TripServiceError.notFound) {
        try await phones.second.ResumeTrip(tripID: tripID, participantID: joined.myParticipantID)
    }
    #expect(try await phones.other.FetchTrip(tripID: tripID).participants.count == 2)
}
```
- [ ] **Step 2: Verify red** — `-only-testing:LezgoTests/TripServiceSeatTests/AnotherAccountCannotResumeSomeoneElsesParticipant`; expected no error and a stolen seat.
- [ ] **Step 3: Implement in both services** — Live: replace `:28-30` with `guard let participant = state.participants.first(where: { $0.id == participantID }), participant.userRecordID == try await UserRecordName() else { throw TripServiceError.notFound }` before `ClaimSeat`. InMemory: same check at `:24` using the `userRecordID` property (`:23`), before `ClaimSeat` (`:28`). Document the ownership rule in `TripService.swift:41-45`.
- [ ] **Step 4: Verify green** — rerun Step 2 for both kinds and `ResumingTakesTheSeatBackWithoutAddingACar` (`:194`).
- [ ] **Step 5: Commit** — `test(seat): reproduce resuming another account's car`, then `fix(seat): refuse resume without account ownership`.

### Task 9: #390 — `EndTrip` checks the role before the status (Live + InMemory)

**Files:**
- Modify: `Lezgo/Services/LiveTripService.swift:174-185`
- Modify: `Lezgo/Services/InMemoryTripService.swift:156-165`
- Test: `LezgoTests/Services/TripServiceGroupTests.swift:154`
- Modify: `CloudKit/TripSync.md:282`

**Interfaces:**
- Consumes: `TripService.EndTrip`, `TripStatus.isOpen` (member-only calls already covered at `TripServiceGroupTests.swift:157`).
- Produces: no signature change; a non-leader on an ended trip now gets `.notAllowed` instead of a silent success.

- [ ] **Step 1: Write the failing test** — append to `TripServiceGroupTests.swift`:

```swift
@Test func MemberCannotEndAnAlreadyEndedTrip(kind: TripPhones.Kind) async throws {
    let phones = TripPhones(kind)
    let group = try await phones.MakeGroup()
    try await phones.agus.EndTrip(tripID: group.tripID, by: group.agusID)
    await #expect(throws: TripServiceError.notAllowed) {
        try await phones.budi.EndTrip(tripID: group.tripID, by: group.budiID)
    }
}
```
- [ ] **Step 2: Verify red** — `-only-testing:LezgoTests/TripServiceGroupTests/MemberCannotEndAnAlreadyEndedTrip`; both kinds currently return silently.
- [ ] **Step 3: Implement in both services** — Live: at `:179-180`, put `guard trip.leaderParticipantID == leaderID else { throw .notAllowed }` before `guard trip.status.isOpen else { return }`. InMemory: at `:157-161`, read `store.trips[tripID]`, check the leader first, then `status.isOpen`, then call `Change` for the status/endedAt write.
- [ ] **Step 4: Verify green** — rerun Step 2 and `EndingAnEndedTripChangesNothing` (`:146`) to confirm the leader's idempotent no-op is preserved.
- [ ] **Step 5: Commit** — `test(sync): reproduce a member ending an already ended trip`, then `fix(sync): check EndTrip role before status`.

### Task 10: #391 — duplicate room codes are join-time conflicts (Live + InMemory)

**Files:**
- Modify: `Lezgo/Services/LiveTripService.swift:45-78` (`CreateTrip`: `:60,:74`), `:81-108` (`JoinTrip`: `:84-88`), `:298-305` (`UnusedRoomCode`)
- Modify: `Lezgo/Services/InMemoryTripService.swift:82-105` (`:84-86`), `:294-302`
- Modify: `Lezgo/Services/TripService.swift:27-34` (contract doc)
- Test: `LezgoTests/Services/LiveTripServiceTests.swift` (append), `LezgoTests/Services/TripServiceJoinTests.swift:88` (append)
- Modify: `CloudKit/TripSync.md:277-279`

**Interfaces:**
- Consumes: `Phone(_:makeRoomCode:)` (`LiveTripServiceTests.swift:18-28`), `InMemoryTripStore` (`Lezgo/Services/InMemoryTripStore.swift:14,26`).
- Produces: `JoinTrip` now throws `.conflict` when more than one open trip shares the code; `TripServiceError.message:35` already maps it to user copy. Callers `JoinTripViewModel.swift:110-118`, `HomeViewModel.swift:163-166` and `JoinTripIntent.swift:53-61` need no code change — announce the contract change to R and N before merging.

- [ ] **Step 1: Write the failing tests** — in `LiveTripServiceTests.swift`, with a `ConflictingFirstTripSave` wrapper that throws `CKError(.serverRecordChanged)` once on the first `Trip` save and forwards the rest:

```swift
@Test func TwoOpenTripsWithTheSameRoomCodeRefuseJoining() async throws {
    let first = try await Phone("_agus0001", makeRoomCode: { "111111" })
        .CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
    var duplicate = first.state.trip
    duplicate.id = UUID()
    try server.Save(TripRecordMapper.MakeRecord(duplicate), savePolicy: .allKeys)
    await #expect(throws: TripServiceError.conflict) {
        try await Phone("_citra42C").JoinTrip(roomCode: "111111", profile: nil)
    }
}

@Test func CreateTripRegeneratesTheCodeWhenTheConditionalSaveConflicts() async throws {
    var codes = ["111111", "222222"]
    let database = ConflictingFirstTripSave(
        fake: FakeCloudDatabase(server: server, userRecordName: "_agus0001")
    )
    let session = try await LiveTripService(database: database, clock: { TripFixtures.now },
                                            makeRoomCode: { codes.removeFirst() })
        .CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
    #expect(session.state.trip.roomCode == "222222")
    #expect(server.records.values.filter { $0.recordType == TripRecordMapper.tripType }.count == 1)
}
```

In `TripServiceJoinTests.swift`:

```swift
@Test func DuplicateOpenCodesAreReportedAsConflict() async throws {
    let store = InMemoryTripStore()
    let agus = InMemoryTripService(store: store, userRecordID: "_agus0001",
                                   clock: { TripFixtures.now }, makeRoomCode: { "111111" })
    let created = try await agus.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
    var duplicate = created.state
    duplicate.trip.id = UUID()
    store.Save(duplicate)
    let budi = InMemoryTripService(store: store, userRecordID: "_budi7F3A", clock: { TripFixtures.now })
    await #expect(throws: TripServiceError.conflict) {
        try await budi.JoinTrip(roomCode: "111111", profile: nil)
    }
}
```
- [ ] **Step 2: Verify red** — run the three `-only-testing:` commands; current `JoinTrip` takes the first open trip and succeeds, while `CreateTrip` gives up after 20 identical codes with `.conflict`.
- [ ] **Step 3: Implement** — Live `JoinTrip` (`:84-88`): count open trips and `throw .conflict` before choosing one, keeping `.notFound`/`.tripEnded` for zero. InMemory `JoinTrip` (`:84-86`): same check on `matches.filter { $0.trip.status.isOpen }`. Live `CreateTrip`: build each attempt with a fresh `UnusedRoomCode()` candidate, save the record set with `.ifServerRecordUnchanged`, and on `.conflict` delete that attempt's saved records and retry with a new code up to `Self.tripSaveAttempts` (from Task 4); never claim the seat on a failed attempt. InMemory `UnusedRoomCode()` stays as-is. Document the new throw in `TripService.swift:27-34`.
- [ ] **Step 4: Verify green** — rerun Step 2 plus `RoomCodeInUseIsNotGivenTwice` (`LiveTripServiceTests.swift:30`), `UnknownRoomCodeIsNotFound` and `ClosedTripCannotBeJoined` (`TripServiceJoinTests.swift:83,90`) for both kinds.
- [ ] **Step 5: Commit** — `test(sync): reproduce arbitrary joins on duplicate room codes`, then `fix(sync): reject duplicate open codes and retry conflicting creates`.

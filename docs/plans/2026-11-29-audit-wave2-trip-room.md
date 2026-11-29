# Trip Room audit fixes (#392–#396) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Perbaiki lima temuan audit di layar Trip Room: dialog kritis tertutup sheet, tombol Start Trip tetap aktif saat exit, overlay avatar tidak menahan fokus VoiceOver, tombol leave hanya ikon, dan takeover tidak menghentikan pemantauan trip.

**Architecture:** Empat perubahan kecil di `TripRoomView`/komponen dan view model yang sudah ada, tanpa layar atau service baru. Perilaku SwiftUI murni diuji dengan XCTest UI test memakai state `DebugScreen`; logika view model diuji dengan Swift Testing. Satu perbaikan (#395) murni perubahan spec, bukan kode.

**Tech Stack:** SwiftUI, Swift Testing, XCTest UI tests, `@Observable`, String Catalog, SwiftData-free in-memory test services.

**Spec:** docs/design/2026-11-29-audit-382-427-remediation-design.md

## Global Constraints

- Sebelum kode, jalankan Context7 check untuk API yang dipakai task dan catat hasilnya di PR (lihat `docs/design/2026-11-29-audit-context7-best-practices.md`).

- iOS 26.0+, Xcode 27.1, SwiftUI tanpa UIKit kecuali diminta.
- Unit test memakai Swift Testing (`@Test`, `#expect`); UI test memakai XCTest dengan nama diawali `test`.
- MVVM layer-first: view tipis, logika di `TripRoomViewModel` (`@Observable final class`).
- Fungsi dan method PascalCase; variabel camelCase; satu tipe utama per file.
- Semua teks pengguna lewat String Catalog dan harus cocok kata demi kata dengan `specs/UserStories.md`.
- Tidak ada force unwrap/try!; tidak ada dependency pihak ketiga; tidak ada `print` debugging.
- TDD: commit `test:` terpisah dari `feat:`/`fix:`, lalu `refactor:`; setiap commit harus build.
- Branch `feature/issue-<number>-<slug>` dari `dev`, PR ke `dev`, `Closes #<number>`, tidak merge sendiri.
- Verifikasi: `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0'`.
- Kelima issue ini ada di layar milik O; tidak ada perubahan kode bersama.

## Review Focus

- Sheet Invite/Edit Profile/Edit Route terbuka saat leader mengakhiri trip → dialog "The leader ended the trip." harus tetap terlihat dan bisa ditekan (Task 1).
- Tombol Start Trip ditekan dua kali cepat setelah End Trip dikonfirmasi → harus ditolak, bukan memunculkan konfirmasi kedua (Task 2).
- VoiceOver menjelajah melewati overlay avatar → tombol Start/End Trip dan grid peserta tidak boleh bisa diaktifkan (Task 3).
- Takeover diikuti snapshot END/CANCEL atau removed → tidak boleh muncul dialog kedua sebelum OK takeover (Task 4).
- Teks tombol leave vs hi-fi yang saling bertentangan → spec yang diperbarui, bukan perubahan huruf di UI (Task 5).

---

### Task 1: #392 — dialog kritis di atas sheet

**Files:**
- Modify: `Lezgo/Views/Screens/TripRoomView.swift:132-145`
- Test: `LezgoUITests/TripRoomExitUITests.swift` (tambah test setelah `:59`)

**Interfaces:**
- Consumes: `TripRoomAlertsModifier` (`:132-138`), `.sheet(showingInviteSheet)` (`:139`), `.sheet(participantToEdit)` (`:142`), `EditRouteCover` (`:145`), state debug `tripRoomMemberLeaderEndsTrip`.
- Produces: urutan modifier tempat alert menjadi lapisan teratas; tidak ada API baru.

- [ ] **Step 1: Write the failing UI test**

Dalam `TripRoomExitUITests.swift`, tambah:

```swift
@MainActor
func testCriticalAlertAppearsAboveTheInviteSheet() throws {
    Launch(debugScreen: "tripRoomMemberLeaderEndsTrip")
    app.buttons["Add participants"].tap()
    XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 3))

    let alert = app.Dialog("The leader ended the trip.")
    XCTAssertTrue(alert.waitForExistence(timeout: 10))
    alert.buttons["OK"].tap()
    XCTAssertFalse(app.dialog.waitForExistence(timeout: 1))
}
```

`Add participants` adalah accessibility label di `TripRoomParticipantsSection.swift:40`.

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoUITests/TripRoomExitUITests/testCriticalAlertAppearsAboveTheInviteSheet`
Expected: FAIL — dialog tidak pernah muncul karena tertutup sheet. Bila delay 1 detik di `SimulatedTripRoomScreen.swift:57` membuat test tidak deterministik, panjangi delay itu di Task ini dan sebutkan alasannya di PR.

- [ ] **Step 3: Move the alerts modifier below every sheet and cover**

Pindahkan blok `.modifier(TripRoomAlertsModifier(...))` dari `:132-138` ke setelah `.modifier(EditRouteCover(viewModel: viewModel))` (`:145`), sebelum `.preferredColorScheme(.dark)`. Jangan ubah isi modifier atau logikanya.

- [ ] **Step 4: Run test to verify it passes**

Run perintah Step 2.
Expected: PASS. Lalu jalankan seluruh `LezgoUITests/TripRoomExitUITests` untuk memastikan enam test lama tetap lolos.

- [ ] **Step 5: Commit**

```bash
git add Lezgo/Views/Screens/TripRoomView.swift LezgoUITests/TripRoomExitUITests.swift Lezgo/Debug/SimulatedTripRoomScreen.swift
git commit -m "test(trip-room): reproduce the critical dialog hidden behind a sheet"
git commit -m "fix(trip-room): put critical dialogs above sheets and covers"
```
Buat dua commit terpisah; sertakan file `SimulatedTripRoomScreen.swift` hanya bila delay diubah.

---

### Task 2: #393 — Start Trip dinonaktifkan selama Exit/End

**Files:**
- Modify: `Lezgo/ViewModels/TripRoomViewModel+StartTrip.swift:13-15`
- Modify: `Lezgo/Views/Screens/TripRoomView.swift:91-93`
- Test: `LezgoTests/ViewModels/TripRoomViewModelStartTripTests.swift`
- Test: `LezgoUITests/TripRoomStartTripUITests.swift`

**Interfaces:**
- Consumes: `isLeaving`, `hasLeft` dari `TripRoomViewModel`; pola `MockTripService.whileLeaving` di `TripRoomViewModelLeaveTests.swift:112-128`.
- Produces: `canStartTrip` dan `isTransitioning` yang sama-sama menolak start saat leave; `guard canStartTrip` di `TripRoomViewModel.swift:135` otomatis ikut.

- [ ] **Step 1: Write the failing view model test**

Tambah di `TripRoomViewModelStartTripTests.swift`:

```swift
@Test func CanStartTripIsFalseWhileLeavingAndAfterLeaving() async throws {
    let service = MockTripService(states: [SampleTrip.State(status: .lobby)])
    let viewModel = TripRoomViewModel(
        tripService: service,
        tripID: SampleTrip.tripID,
        myParticipantID: SampleTrip.agusID,
        activeTripStorage: FakeActiveTripStorage()
    )
    #expect(viewModel.isCurrentUserLeader)
    #expect(viewModel.canStartTrip == true)

    var wasDisabledDuringLeave = false
    service.whileLeaving = { wasDisabledDuringLeave = viewModel.canStartTrip == false }
    try await viewModel.LeaveTrip()

    #expect(wasDisabledDuringLeave)
    #expect(viewModel.hasLeft)
    #expect(viewModel.canStartTrip == false)
}
```

`SampleTrip.State` menempatkan `agusID` sebagai leader (lihat `TripRoomViewModelTests.swift:14-31`). `MockTripService.whileLeaving` dijalankan dari `SendWhileLeaving()` saat `ExitTrip`/`EndTrip` (`MockTripService.swift:80-97`), persis seperti pola di `TripRoomViewModelLeaveTests.swift:112-128`.

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/TripRoomViewModelStartTripTests/CanStartTripIsFalseWhileLeavingAndAfterLeaving`
Expected: FAIL di `#expect(wasDisabledDuringLeave)`.

- [ ] **Step 3: Extend both predicates**

Di `TripRoomViewModel+StartTrip.swift:13-15`, ubah menjadi `isCurrentUserLeader && !isStartingTrip && !hasTripStarted && !isLeaving && !hasLeft`.
Di `TripRoomView.swift:91-93`, ubah menjadi `viewModel?.isStartingTrip == true || viewModel?.hasTripStarted == true || viewModel?.isLeaving == true || viewModel?.hasLeft == true || hasFiredTripStarted`.

- [ ] **Step 4: Run tests to verify they pass**

Run perintah Step 2, lalu seluruh `LezgoTests/TripRoomViewModelStartTripTests` dan `TripRoomViewModelLeaveTests`.
Expected: PASS, termasuk `SecondStartTripTapIsIgnored` dan `MemberWhoExitedIsNotMovedToTheMap`.

- [ ] **Step 5: Add the UI test for the view predicate**

Di `TripRoomStartTripUITests.swift`, tambah `testStartTripIsUnavailableAfterEndTripConfirmation`: pakai `Launch(debugScreen: "tripRoomLeader")`, tekan tombol leave, konfirmasi, lalu pastikan tombol Start Trip tidak lagi `isEnabled`. Jalankan UI test itu dan pastikan gagal sebelum Step 3 bila dijalankan lebih dulu; karena predikat view tidak bisa di-unit-test, test ini yang menjadi bukti untuk bagian view.

- [ ] **Step 6: Commit**

```bash
git add Lezgo/ViewModels/TripRoomViewModel+StartTrip.swift Lezgo/Views/Screens/TripRoomView.swift LezgoTests/ViewModels/TripRoomViewModelStartTripTests.swift LezgoUITests/TripRoomStartTripUITests.swift
git commit -m "test(trip-room): reproduce start trip active while leaving"
git commit -m "fix(trip-room): disable start trip during exit and after leaving"
```

---

### Task 3: #394 — overlay avatar menahan fokus VoiceOver

**Files:**
- Modify: `Lezgo/Views/Screens/TripRoomView.swift:95-113`
- Modify: `Lezgo/Views/Components/HeldAvatarOverlay.swift:57-94` (opsional, hanya bila transfer fokus dipilih)
- Test: `LezgoUITests/TripRoomHoldMenuUITests.swift`

**Interfaces:**
- Consumes: `heldParticipant?.id`, `TripRoomContent`, `TripRoomStartAction`, `HeldAvatarOverlay`.
- Produces: konten lobby dan Start Action keluar dari accessibility tree saat `heldParticipant != nil`; tombol menu tetap ada.

- [ ] **Step 1: Write the failing UI test**

Tambah di `TripRoomHoldMenuUITests.swift`:

```swift
@MainActor
func testHeldAvatarMenuHidesBackgroundControlsFromAccessibility() throws {
    app.HoldAvatar(named: "Budi")
    XCTAssertTrue(app.buttons["Remove from Trip"].waitForExistence(timeout: 3))
    XCTAssertFalse(app.buttons["Start Trip"].exists)
    XCTAssertFalse(app.buttons["Add participants"].exists)
    XCTAssertFalse(app.buttons["End Trip"].exists)
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoUITests/TripRoomHoldMenuUITests/testHeldAvatarMenuHidesBackgroundControlsFromAccessibility`
Expected: FAIL — tombol latar masih ada.

- [ ] **Step 3: Hide the lobby content while the overlay is up**

Terapkan `.accessibilityHidden(heldParticipant != nil)` pada `TripRoomContent` (`:96-104`) dan pada `TripRoomStartAction` di safe-area inset (`:105-112`), sebelum `.overlay` di `:113`. Jangan menyembunyikan `HeldAvatarOverlay` itu sendiri. Bila transfer fokus ke aksi pertama ternyata diperlukan, tambahkan `@AccessibilityFocusState` di `HeldAvatarOverlay.swift` dan pindahkan fokus saat overlay muncul; ini opsional dan harus dibuktikan dengan VoiceOver di simulator.

- [ ] **Step 4: Run test to verify it passes**

Run perintah Step 2, lalu seluruh `TripRoomHoldMenuUITests`.
Expected: PASS dan enam test lama tetap lolos.

- [ ] **Step 5: Commit**

```bash
git add Lezgo/Views/Screens/TripRoomView.swift Lezgo/Views/Components/HeldAvatarOverlay.swift LezgoUITests/TripRoomHoldMenuUITests.swift
git commit -m "test(trip-room): reproduce accessible controls behind the hold menu"
git commit -m "fix(trip-room): hide lobby controls from VoiceOver while the menu is open"
```

---

### Task 4: #396 — takeover menghentikan FollowTrip

**Files:**
- Modify: `Lezgo/ViewModels/TripRoomViewModel.swift:353-381`
- Test: `LezgoTests/ViewModels/TripRoomViewModelSeatTests.swift`

**Interfaces:**
- Consumes: `wasTakenOver` dari `FollowSeat()` (`:345-351`), `TripUpdates`, `InMemoryTripService.EndTrip(tripID:by:)`.
- Produces: `FollowTrip()` berhenti setelah takeover; `wasRemovedFromTrip`, `wasEndedByLeader`, `hasTripStarted` tidak berubah sesudahnya.

- [ ] **Step 1: Write the failing test**

Tambah di `TripRoomViewModelSeatTests.swift`:

```swift
@Test func TakeoverStopsTripUpdatesAndKeepsRemovalDialogsHidden() async throws {
    let first = MakePhone()
    let second = MakePhone()
    let session = try await first.CreateTrip(plan: TripPlanFixtures.tunjunganToPakuwon, profile: nil)
    let viewModel = TripRoomViewModel(
        tripService: first,
        tripID: session.state.trip.id,
        myParticipantID: session.myParticipantID,
        initialState: session.state,
        activeTripStorage: FakeActiveTripStorage()
    )
    let listening = Task { await viewModel.Listen() }
    try await Task.sleep(for: .milliseconds(50))

    _ = try await second.JoinTrip(roomCode: session.state.trip.roomCode, profile: nil)
    try await WaitUntil { viewModel.wasTakenOver }
    try await first.EndTrip(tripID: session.state.trip.id, by: session.myParticipantID)
    try await Task.sleep(for: .milliseconds(150))
    listening.cancel()

    #expect(viewModel.wasTakenOver)
    #expect(viewModel.wasRemovedFromTrip == false)
    #expect(viewModel.wasEndedByLeader == false)
    #expect(viewModel.hasTripStarted == false)
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0' -only-testing:LezgoTests/TripRoomViewModelSeatTests/TakeoverStopsTripUpdatesAndKeepsRemovalDialogsHidden`
Expected: FAIL — `wasEndedByLeader` atau `hasTripStarted` berubah setelah takeover.

- [ ] **Step 3: Stop following on takeover and guard the snapshot predicates**

Di `FollowTrip()` (`:353-381`): `break` di awal loop bila `wasTakenOver == true`, lalu tambahkan `&& !wasTakenOver` pada tiga predikat di `:363`, `:369`, `:376`. Biarkan `Listen()` (`:332-341`) membatalkan task group saat `FollowTrip()` kembali.

- [ ] **Step 4: Run test to verify it passes**

Run perintah Step 2, lalu seluruh `TripRoomViewModelSeatTests` dan `TripRoomViewModelLeaveTests`.
Expected: PASS tanpa dialog ganda.

- [ ] **Step 5: Commit**

```bash
git add Lezgo/ViewModels/TripRoomViewModel.swift LezgoTests/ViewModels/TripRoomViewModelSeatTests.swift
git commit -m "test(trip-room): reproduce snapshot dialogs after a takeover"
git commit -m "fix(trip-room): stop following the trip once the seat is taken over"
```

---

### Task 5: #395 — selesaikan kontradiksi spec tombol leave

**Files:**
- Modify: `specs/UserStories.md:340`
- Tidak ada perubahan kode bila keputusan mengikuti rekomendasi desain.

**Interfaces:**
- Consumes: keputusan pemilik proyek (Gelombang 0, design doc bagian "Yang masih harus diputuskan pemilik proyek").
- Produces: spec yang tidak lagi bertentangan dengan hi-fi `:846`, `:848`, prioritas `:327`, dan `TripRoomExitUITests.swift:10`.

- [ ] **Step 1: Tulis keputusan tertulis**

Pastikan pemilik proyek memilih: ubah spec `:340` agar membolehkan tombol bulat bergaya Back, atau ubah komponen menjadi tombol teks. Rekomendasi desain: ubah spec, karena hi-fi menang (`:327`) dan UI test sudah mengharapkan tombol bulat.

- [ ] **Step 2: Edit spec bila keputusan mengikuti rekomendasi**

Ubah kalimat di `specs/UserStories.md:340` dari aturan "Text buttons, no icon" menjadi aturan yang secara eksplisit memperbolehkan tombol leave bulat bergaya Back di Trip Room, dengan mengutip hi-fi `:846`/`:848`. Jangan mengubah `TripRoomLeaveButton.swift` dalam cabang ini.

- [ ] **Step 3: Verifikasi**

Run: `grep -n "Text buttons, no icon\|round button" specs/UserStories.md`
Expected: tidak ada lagi kontradiksi untuk tombol leave Trip Room. Jalankan `LezgoUITests/TripRoomExitUITests`; semua test tetap lolos tanpa perubahan UI.

- [ ] **Step 4: Commit dan beri tahu tim**

```bash
git add specs/UserStories.md
git commit -m "docs(trip-room): align leave button rule with the hi-fi"
```
Sebutkan di PR bahwa spec berubah sesuai ADR 0016 dan `AGENTS.md` (spec adalah sumber kebenaran; perubahan harus diumumkan). Tutup issue #395 dengan PR ini.

---

## Urutan eksekusi

Task 1 → 2 → 3 → 4 dapat masing-masing menghasilkan PR sendiri, dalam satu branch `feature/issue-392-...` bila digabung. Task 5 menunggu keputusan Gelombang 0 dan boleh menyusul. Jalankan suite penuh dan `swiftlint lint --strict` sebelum setiap PR; lampirkan screenshot light/dark, Dynamic Type terbesar, dan iPhone 17e ke setiap PR.

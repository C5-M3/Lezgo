# Perbaikan audit kode #382–#427 — desain

Tanggal: 2026-11-29
Status: Proposed (menunggu persetujuan pemilik proyek)

## Intent dan mengapa

Issue #382–#427 adalah 46 temuan audit kode bertanggal 2026-11-28 yang semuanya di-assign ke oky faishal. Isinya bukan satu fitur, melainkan kumpulan cacat di seluruh lapisan: penyimpanan CloudKit, Trip Room, navigasi, CarPlay/Siri, Home/Set Route, dan CI/dokumentasi. Tujuannya menyelesaikan seluruh batch tanpa menciptakan konflik gabungan (merge conflicts) berulang, tanpa mengubah perilaku yang memang disengaja, dan tanpa mengambil alih layar orang lain diam-diam.

Issue #428 sengaja tidak termasuk: sudah ada PR terbuka #429 untuknya.

## Tujuan

- Menyelesaikan ke-46 issue dengan test yang gagal lebih dulu (red → green → refactor).
- Mengelompokkan perbaikan menjadi PR kecil yang masing-masing bisa di-review dan di-merge sendiri.
- Menjaga konsistensi `TripService` (live + in-memory), String Catalog, spec, dan ADR.
- Mendapat persetujuan pemilik layar sebelum mengubah layar mereka.

## Non-goal

- Menambah fitur baru, dependency baru, atau layar baru.
- Mengubah desain hi-fi yang sudah disetujui tanpa keputusan baru.
- Menyelesaikan #428 (sudah ada PR).
- Menjalankan `Promote` workflow atau aksi CI yang terlihat oleh tim tanpa izin.

## Anti-goal

- Mengganti status ADR menjadi `Accepted` tanpa persetujuan tim — itu memalsukan tata kelola.
- Memperbaiki #401 dengan mengubah perilaku yang memang disengaja tanpa keputusan produk.
- Membuat test eksisting #397 lulus dengan mempertahankan perilaku yang melanggar spec.

## Batasan

- `AGENTS.md`: oky hanya memiliki layar Home/Insert Code/Draft Trip → R, Set Route → F, Trip Room → oky, Trip Started → N. Perubahan di luar Trip Room harus ditanyakan ke owner-nya.
- Kode bersama (`Services/`, `Models/`, komponen yang dipakai 2+ layar) harus diumumkan ke tim sebelum diubah.
- TDD wajib: commit `test:` terpisah dari `feat:`/`fix:`, lalu `refactor:`.
- Setiap perubahan arsitektur, workflow, atau keputusan yang sulit dibatalkan butuh ADR baru berstatus Proposed dan persetujuan.
- Branch lokal `bugfix/issue-382-deterministic-participant-id` dan `bugfix/issue-383-conditional-trip-save` sudah berisi commit test+fix tetapi remote masih di `cf40bf3` dan belum ada PR. Keduanya harus dilanjutkan (fetch/rebase/push), bukan dibuat ulang.
- Verifikasi: `xcodebuild test -project Lezgo.xcodeproj -scheme Lezgo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0'`; simulator 17 Pro, Pro Max, dan 17e tersedia.

## Pendekatan yang dipertimbangkan

| Opsi | Trade-off |
| --- | --- |
| A — hanya #392–#396 | Cepat dan tanpa koordinasi, tapi 41 issue tetap open dan HH HIGH storage tidak terselesaikan. |
| B — semua 46, urut dependensi | Paling benar menurut AGENTS.md; urutan mengikuti rantai dependensi sehingga tidak ada konflik gabungan. Biayanya: ~20 PR dan menunggu R/F/N serta keputusan ADR. |
| C — semua 46, urut severity | Antrean sederhana, tapi #383 dan #382 akan diulang dari nol, dan perubahan `Services/` bentrok antar PR. |

**Pilihan: B.** Urutan mengikuti dependensi, bukan severity murni; severity dipakai untuk menentukan PR mana yang lebih dulu dalam satu gelombang.

## Keputusan desain

1. **Gelombang 0 adalah gate keputusan, bukan kode.** Enam issue tidak bisa langsung dikerjakan: #395 (spec vs hi-fi), #397 (test eksisting bertentangan spec), #401 (perilaku disengaja), #418 (layar dilarang spec), #419 (persetujuan ADR), #423 (bertentangan ADR 0035).
2. **Storage dikerjakan sebelum layar**, karena hampir semua gejala di Home, Trip Room, dan navigasi bergantung pada save semantics yang sama. Urutan di dalamnya:
   - #382 + #389 → keduanya mengubah `ClaimSeat`/`TakeSeat`.
   - #387 → #383 → #388 → writer field-scoped di participant jadi pola untuk trip; conditional-save jadi preseden untuk `SetLeader`. #385 menyentuh `SetLeader` juga, jadi dikerjakan sebelum #388 kalau keduanya masih bertabrakan.
   - #385 + #386 → akar indeks query CloudKit yang melag; bisa paralel tapi tidak saling memblokir.
   - #384 + #390 + #391 → mandiri, tapi wajib mengubah `Live` dan `InMemory` bersamaan.
3. **Trip Room dikerjakan setelah storage**, dalam 3 PR: #392+#393+#396 (satu PR logika+layering), #394 (aksesibilitas), #395 (spec-only setelah keputusan).
4. **Satu PR per pemilik layar.** PR Home/Set Route (#411–#420) request review dari R/F; PR NAV/CarPlay (#397–#410, #422) request review dari N. Tidak menggabungkan dua owner dalam satu PR. Oky yang menulis kode dan test untuk semua gelombang; persetujuan owner sudah diminta sebelum rencana ini dibuat, sehingga koordinasi bukan lagi penghalang.
5. **Perbaikan CI terakhir**, karena mengubah required checks akan membuat promosi gagal sampai semua PR lain merge.
6. **Setiap PR menyertakan failing test yang sesuai lapisannya.** Untuk perilaku SwiftUI murni (#392, #393 bagian view, #394) yang tidak bisa di-unit-test, pakai XCTest UI test di `LezgoUITests/` dengan state dari `DebugScreen`.
7. **#404 memakai `resumeTrip(updatedRouteInformation:)`**, yang tersedia sejak iOS 17.4 dan masih bisa dipakai pada deployment target 26.0. API `resumeTrip(updatedRouteSegments:currentSegment:rerouteReason:)` baru iOS 26.4 dan `resumeNavigation(updatedTrip:…)` baru iOS 27, jadi keduanya harus berada di balik `if #available(iOS 26.4, *)` bila dipakai. Deployment target tidak diubah. Nama `resumeTrip(for:)` yang ada di desain awal tidak ada di API Apple.
8. **Branch #383 yang kanonik adalah `bugfix/issue-383-conditional-trip-save-clean`** — ini cherry-pick lima commit yang sama tanpa duplikasi test #382. Branch `bugfix/issue-383-conditional-trip-save` (tanpa `-clean`) mengandung salinan lama test join yang akan bertabrakan dengan PR #382; dibiarkan apa adanya, tidak dihapus tanpa permintaan.
9. **#391 memakai deteksi konflik saat join**: bila ada lebih dari satu trip open dengan kode kamar sama, `JoinTrip` melempar `.conflict`. Generator `UnusedRoomCode()` tetap memakai conditional save. Ini mengubah kontrak `TripService` dan caller-nya di Home/Siri, jadi masuk koordinasi shared code gelombang 1.
10. **#388 menjadikan clear alert best-effort dengan retry**, tidak menggagalkan handover yang sudah berhasil dilihat semua phone. Ini mencegah UI melaporkan kegagalan setelah leader baru sudah aktif; retry menutupi risiko alert basi (ADR 0024).
11. **#412 memakai copy "Your last trip has ended."** (`specs/UserStories.md:262`) untuk leader, bukan "The leader ended the trip." (`:96`, itu pesan CarPlay untuk member).

## Urutan gelombang

| Gelombang | Issue | Owner / koordinasi | Bentuk PR | Verifikasi |
| --- | --- | --- | --- | --- |
| 0 — keputusan | #395, #397, #401, #418, #419, #423 | tim + R + N | diskusi / ADR Proposed / perubahan spec | persetujuan tertulis |
| 1 — storage | #382, #389; #387, #383, #388; #385, #386; #384, #390, #391 | tim (shared code) | 4 PR, lanjutkan branch lokal #382/#383 | `TripService*Tests`, `FakeCloudServer.FreezeQueryIndex()` |
| 2 — Trip Room | #392, #393, #396; #394; #395 | oky | 3 PR | `TripRoomViewModel*Tests`, `LezgoUITests/TripRoom*` |
| 3 — Home/Set Route | #411–#414; #415, #417; #416; #420 | R, F | 4 PR | `DraftTripViewModelTests`, `HomeViewModel*Tests`, `MapViewModel*Tests`, UI test planner |
| 4 — NAV | #397–#400; #401; #402, #403; #422 | N | 4 PR | `TripMapAnnouncerTests`, `FormationAlertDetectorTests`, footprint/way-back tests |
| 5 — CarPlay/Siri | #404, #406, #408; #405, #409, #410 | N | 2–3 PR | guidance, panel, activity, intent tests + cek device |
| 6 — CI/docs | #421, #424, #425; #426, #427; #423 | tim | 3 PR | script tests, `Scripts/CheckDecisionRecords.sh`, inspeksi workflow |

## Yang masih harus diputuskan pemilik proyek

1. **#395** — apakah spec `UserStories.md:340` diubah agar membolehkan tombol bulat Back-style (hi-fi dan UI test sudah mengharapkannya), atau tombol leave diubah jadi teks? Rekomendasi: ubah spec, karena `UserStories.md:327` menyatakan hi-fi menang dan `:846`/`:848` meminta tombol bulat.
2. **#397** — apakah ini bug atau keputusan desain? Spec `:661` meminta alert bersuara saat "terjadi lagi", tetapi test `TripMapAnnouncerTests.swift:127-137` menegaskan sebaliknya. Rekomendasi: ubah test sesuai spec, setelah N mengonfirmasi.
3. **#401** — apakah status "Online/Driving" saat GPS hilang memang disengaja? Dokumen `LocationSharer.swift:12-15` mengatakan iya; perbaikan akan mengubah kontrak.
4. **#418** — hapus layar Trip History/recap (sesuai spec) atau legalisasi dengan ADR baru? Layar ini milik R dan menghapusnya menyusutkan fitur yang sudah shipped.
5. **#419** — setujukah tim untuk menandai 10 ADR (0021, 0022, 0024, 0026, 0028, 0030, 0031, 0032, 0033, 0034) sebagai `Accepted`?
6. **#423** — reorder tag/PATCH bertentangan dengan ADR 0035 yang Accepted; setuju membuat ADR baru yang supersede?
7. **#427** — cukup hapus nilai UserDefaults yang basi saat encode gagal, atau ubah `SaveActiveTrip` menjadi throwing (menyentuh banyak caller)?

## Yang diserahkan ke pembangun (bukan keputusan desain)

- Test persis yang ditulis lebih dulu, nama test, dan fixture per issue.
- Detail implementasi per file dan baris, urutan refactor, serta commit message.
- Pilot UI: light/dark, Accessibility XXXL dan smallest, portrait/landscape, iPhone 17e dan 17 Pro Max, serta screenshot untuk PR.
- Mekanisme koordinasi dengan R/F/N (pesan, bukan perubahan kode theirs).

# Audit #382–#427 — pipeline analisis Context7

Tanggal: 2026-11-29

Dokumen ini adalah hasil pengecekan dokumentasi terbaru lewat Context7 sebelum rencana implementasi dieksekusi. Dipakai bersama `2026-11-29-audit-382-427-remediation-design.md` dan rencana di `docs/plans/`.

## Pipeline yang wajib dijalankan sebelum kode

Untuk setiap task, sebelum menulis failing test:

1. Tentukan API Apple yang dipakai task itu (SwiftUI, CloudKit, Swift Testing, MapKit, CarPlay, Live Activity).
2. Panggil Context7 `query-docs` dengan library ID dan pertanyaan spesifik satu topik. Simpan ID library dan poin yang dipakai.
3. Bandingkan dengan pola di repo. Bila dokumentasi terbaru bertentangan dengan kode lama, ikuti dokumentasi dan sebutkan di PR.
4. Tulis ringkasan 2–4 baris di body PR dengan judul `Context7 check`: library ID, topik, keputusan yang diambil.
5. Baru jalankan langkah TDD task (`test:` → `feat:`/`fix:` → `refactor:`).

Ini bukan pengganti AGENTS.md: aturan repo (MVVM layer-first, PascalCase function, String Catalog, TDD, aksesibilitas) tetap menang bila dokumentasi umum memberi pilihan lain.

## Hasil pengecekan awal

### SwiftUI — library `/websites/developer_apple_swiftui`

- `@AccessibilityFocusState` + `accessibilityFocused(_:equals:)` adalah cara resmi memindahkan fokus VoiceOver ke elemen. Untuk #394, menyembunyikan konten latar dengan `accessibilityHidden` sudah cukup; transfer fokus hanya bila pengujian VoiceOver membuktikan diperlukan.
- Urutan modifier menentukan lapisan presentasi. Ini dasar perbaikan #392: alert modifier harus dipasang setelah sheet/cover.

### Swift Testing — library `/websites/developer_apple_testing`, `/twostraws/swift-testing-agent-skill`

- `confirmation(expectedCount:)` lebih baik daripada `Task.sleep` untuk async work; test harus menunggu sampai kerja selesai, bukan menunggu waktu.
- `timeLimit` memiliki minimum satu menit dan tidak untuk timing presisi; jangan dipakai untuk menunggu update CloudKit sub-detik.
- Hindari test yang bergantung pada sleep tetap. Pola `WaitUntil` yang sudah ada di repo (mis. `TripRoomViewModelSeatTests.swift:22-26`) lebih stabil dan应当 dipertahankan.

### CloudKit — library `/websites/developer_apple_cloudkit`

- `CKModifyRecordsOperation.RecordSavePolicy.ifServerRecordUnchanged` hanya menyimpan bila change tag lokal cocok dengan server; konflik menghasilkan `CKError.Code.serverRecordChanged`.
- Ini mendukung desain Wave 1: #383, #388, dan #391 memakai conditional save + retry, bukan menimpa semua field dengan `.changedKeys`.
- Setelah conflict, ambil record server terbaru, gabungkan perubahan lokal, lalu simpan ulang. Jangan mengulang dengan data basi.

### MapKit — library `/websites/developer_apple_mapkit`

- `MKDirections.isCalculating` menandakan request berjalan; memanggil `calculate` saat request lain aktif menghasilkan error. `cancel()` membatalkan request yang tertunda dan membolehkan `calculate` lagi.
- Ini dasar #415 dan #417: simpan handle `Task`/request dan batalkan saat Back atau picker ditutup; jangan menampilkan angka hasil saat request dibatalkan atau gagal (#416).

### CarPlay — verified dari CarPlay Developer Guide October 2026 dan SDK header

- `CPNavigationSession.resumeTrip(updatedRouteInformation:)` tersedia sejak iOS 17.4 (deprecated di 26.4); `resumeTrip(updatedRouteSegments:currentSegment:rerouteReason:)` baru iOS 26.4; `resumeNavigation(updatedTrip:…)` baru iOS 27. Deployment target 26.0 tidak diubah.
- Guidance otomatis berhenti bila navigasi mobil lain mengambil alih; app harus mengakhiri sesi dan menyediakan tombol Resume. Ini konteks #404.
- Library Context7 `/websites/developer_apple_carplay` tidak mengembalikan dokumentasi untuk query `resumeTrip`, jadi sumber dipakai adalah Apple Developer Guide dan header SDK (`CPNavigationSession.h:61`).

## Daftar library ID untuk task

| Topik | Library ID |
| --- | --- |
| SwiftUI, aksesibilitas, sheet, overlay | `/websites/developer_apple_swiftui` |
| Swift Testing async, `@Test`, `#expect` | `/websites/developer_apple_testing` |
| CloudKit save/conflict | `/websites/developer_apple_cloudkit` |
| MapKit directions/cancel | `/websites/developer_apple_mapkit` |
| CarPlay navigation session | `/websites/developer_apple_carplay` (fallback: Apple Developer Guide / SDK header) |
| Swift best practice tambahan | `/twostraws/swift-testing-agent-skill` |

//
//  LiveTripService+Seat.swift
//  Lezgo
//
//  Created by Oky Faishal on 16/11/26.
//

import CloudKit
import Foundation

/// One iCloud account is in one trip at a time, kept in one seat record per account (ADR 0031).
extension LiveTripService {
    /// A phone in a trip reads the seat every this many polls (about every 3 seconds).
    static let seatPollEvery = 3

    func MyTrip() async throws -> TripSession? {
        try await Run {
            guard let seat = try await LiveSeat() else { return nil }
            let state = try await reader.LoadState(tripID: seat.tripID)
            return TripSession(myParticipantID: seat.participantID, state: state)
        }
    }

    func ResumeTrip(tripID: UUID, participantID: UUID) async throws -> TripSession {
        try await Run {
            let state = try await reader.LoadState(tripID: tripID)
            guard state.trip.status.isOpen else { throw TripServiceError.tripEnded }
            // #384: participant IDs are shared with every member, so the account must own the car too.
            guard let participant = state.participants.first(where: { $0.id == participantID }),
                  participant.userRecordID == (try await UserRecordName()) else {
                throw TripServiceError.notFound
            }
            try await ClaimSeat(tripID: tripID, participantID: participantID)
            return TripSession(myParticipantID: participantID, state: state)
        }
    }

    func AccountID() async throws -> String {
        try await Run { TripSeat.AccountToken(forAccount: try await UserRecordName()) }
    }

    func SeatTakenOver(tripID: UUID) async {
        while heldSessions[tripID] == nil, Task.isCancelled == false {
            // This phone did not join the trip: there is no seat of its own to lose.
            try? await Task.sleep(for: .seconds(1))
        }
        while let mine = heldSessions[tripID], Task.isCancelled == false {
            try? await Task.sleep(for: pollInterval * Self.seatPollEvery)
            // The seat is one per account: another trip in it is a later trip of this account, not a phone that took
            // this trip over.
            guard let seat = try? await SeatRecord().seat, seat.tripID == tripID, seat.sessionID != mine else {
                continue
            }
            heldSessions[tripID] = nil
            return
        }
    }

    /// The participant this account already has in the trip: the one in its seat, or one found by query (a member of
    /// a trip from before seats existed).
    func ExistingParticipantID(of account: String, in tripID: UUID, seat: TripSeat?) async throws -> UUID? {
        if let seat { return seat.participantID }
        let records = try await database.Query(
            recordType: TripRecordMapper.participantType,
            matching: ["tripID": TripRecordMapper.TripReference(tripID), "userRecordID": account]
        )
        return records.first.flatMap { try? TripRecordMapper.MakeParticipant(from: $0) }?.id
    }

    /// The account's seat when it is live: its trip is open and its participant is still in it. A seat that is not
    /// live counts as no seat, so nothing has to clean it up.
    func LiveSeat() async throws -> TripSeat? {
        guard let seat = try await SeatRecord().seat else { return nil }
        let tripRecordID = TripRecordMapper.RecordID(seat.tripID)
        let participantRecordID = TripRecordMapper.RecordID(seat.participantID)
        let records = try await database.Fetch([tripRecordID, participantRecordID])
        guard let tripRecord = records.first(where: { $0.recordID == tripRecordID }),
              let trip = try? TripRecordMapper.MakeTrip(from: tripRecord), trip.status.isOpen,
              let participantRecord = records.first(where: { $0.recordID == participantRecordID }),
              let participant = try? TripRecordMapper.MakeParticipant(from: participantRecord),
              participant.tripID == seat.tripID else { return nil }
        return seat
    }

    /// Takes the account's seat for this trip with a new session, saved only if nobody changed the seat since it was
    /// read. When two phones claim at the same moment, one save fails, and that phone reads the seat again.
    /// - Parameter records: the records this call's caller just saved for the trip. They are deleted only when a
    ///   live seat proves they are not another phone's car. With no live seat, or a failed seat check, that proof is
    ///   missing, so they are left in place rather than risk deleting a car another phone is about to claim.
    /// - Throws: `.alreadyInTrip` when the account's live seat is for another trip, `.seatConflict` when every seat
    ///   save conflicted, a translated CloudKit error when every cleanup delete fails, or the claim error that
    ///   triggered cleanup otherwise.
    func ClaimSeat(tripID: UUID, participantID: UUID, undoingWith records: [CKRecord] = []) async throws {
        do {
            try await TakeSeat(TripSeat(tripID: tripID, participantID: participantID, sessionID: UUID()))
        } catch {
            let claimError = error
            // #382: both phones of an account can save the same deterministic member record before claiming. If one
            // lost, that record is now the winner's car, so rolling it back would remove an active participant.
            // An absent live seat does not prove the winner has not claimed yet: it may still be about to store it.
            let isAnotherPhonesCar: Bool
            do {
                if let live = try await LiveSeat() {
                    isAnotherPhonesCar = live.tripID != tripID || live.participantID != participantID
                } else {
                    isAnotherPhonesCar = false
                }
            } catch {
                // The check itself failed: keep the record rather than risk deleting a car in use. A missing live
                // seat is not proof that another phone has not claimed it yet.
                throw claimError
            }
            guard isAnotherPhonesCar, records.isEmpty == false else { throw claimError }
            // #389: the live seat proved these records are unused, so a failed rollback must be retried and reported
            // rather than silently leaving a trip with no seat owner that another phone could join.
            try await RollBack(records)
            throw claimError
        }
    }

    /// Settles a failed `ClaimSeat` for a trip this phone just created. A failed response does not prove the seat was
    /// not stored, so the live seat decides: a matching seat means the trip is committed, no seat means the brand-new
    /// records are safe to roll back, and a failed check leaves them in place (review r3-3).
    /// - Returns: the committed session when the seat belongs to this leader, otherwise `nil`.
    func ResolveFailedCreateClaim(
        _ claimError: Error,
        tripID: UUID,
        participantID: UUID,
        records: [CKRecord],
        state: TripState
    ) async throws -> TripSession? {
        let seat: TripSeat?
        do {
            seat = try await LiveSeat()
        } catch {
            throw claimError // No proof about these records, so leave them for the next launch to resume.
        }
        if let seat {
            guard seat.tripID == tripID, seat.participantID == participantID else { return nil }
            heldSessions[tripID] = seat.sessionID
            return TripSession(myParticipantID: participantID, state: state)
        }
        try await RollBack(records)
        return nil
    }

    /// Deletes records a caller saved after a live seat proved they are unowned. Retries a failed delete and reports
    /// a failure that never cleared, so an orphan is not silently left behind (review r3-3).
    func RollBack(_ records: [CKRecord]) async throws {
        var cleanupError: (any Error)?
        for _ in 0..<Self.cleanupAttempts {
            do {
                try await database.Delete(records.map(\.recordID))
                return
            } catch {
                cleanupError = error
            }
        }
        if let cleanupError { throw TripServiceError(cloudKitError: cleanupError) }
    }

    private func TakeSeat(_ seat: TripSeat) async throws {
        let account = try await UserRecordName()
        for _ in 0..<Self.seatClaimAttempts {
            let current = try await SeatRecord()
            if let held = current.seat, held.tripID != seat.tripID, try await IsLive(held) {
                throw TripServiceError.alreadyInTrip
            }
            let record = current.record ?? TripRecordMapper.MakeSeatRecord(seat, forAccount: account)
            record["polyline"] = seat.bytes
            do {
                try await database.Save([record], savePolicy: .ifServerRecordUnchanged)
                heldSessions[seat.tripID] = seat.sessionID
                return
            } catch {
                guard TripServiceError(cloudKitError: error) == .conflict else { throw error }
            }
        }
        // A lost seat race is different from a duplicated room code: retrying the code can still work (r2-1).
        throw TripServiceError.seatConflict
    }

    private static let seatClaimAttempts = 3
    private static let cleanupAttempts = 3

    private func IsLive(_ seat: TripSeat) async throws -> Bool {
        try await LiveSeat() == seat
    }

    /// The account's seat record, fetched by ID, and the seat in it. A missing record means no seat.
    private func SeatRecord() async throws -> (record: CKRecord?, seat: TripSeat?) {
        let recordID = TripRecordMapper.SeatRecordID(forAccount: try await UserRecordName())
        let record = try await database.Fetch([recordID]).first
        return (record, record.flatMap(TripRecordMapper.MakeSeat))
    }
}

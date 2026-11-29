//
//  LiveTripService+RemoveParticipants.swift
//  Lezgo
//

import CloudKit
import Foundation

// MARK: Removing participants

extension LiveTripService {
    func RemoveParticipants(_ participantIDs: [UUID], tripID: UUID, by leaderID: UUID) async throws {
        try await Run {
            _ = try await reader.OpenTrip(tripID, by: leaderID)
            guard participantIDs.contains(leaderID) == false else { throw TripServiceError.notAllowed }
            try await DeleteVerifiedParticipants(participantIDs, tripID: tripID)
        }
    }

    /// Deletes only records that are participants of `tripID`. Reading fresh by record ID, instead of the lagging
    /// query, keeps a just-joined member removable; an ID from another trip or record type cannot remove that record
    /// (#445).
    private func DeleteVerifiedParticipants(_ participantIDs: [UUID], tripID: UUID) async throws {
        let records = try await database.Fetch(participantIDs.map { TripRecordMapper.RecordID($0) })
        let removable = records
            .filter { (try? TripRecordMapper.MakeParticipant(from: $0).tripID) == tripID }
            .map(\.recordID)
        try await database.Delete(removable)
    }
}

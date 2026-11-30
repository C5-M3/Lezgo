//
//  ActiveTripStorageTests.swift
//  LezgoTests
//
//  Created by Rizal Pratama on 27/10/26.
//

import Foundation
import Testing
@testable import Lezgo

@Suite("ActiveTripStorage Tests")
struct ActiveTripStorageTests {

    private struct StorageContext {
        let storage: UserDefaultsActiveTripStorage
        let userDefaults: UserDefaults
        let suiteName: String
        let key: String
    }

    private final class FailingJSONEncoder: JSONEncoder, @unchecked Sendable {
        override nonisolated init() { super.init() }

        override nonisolated func encode<T>(_ value: T) throws -> Data where T: Encodable {
            throw EncodingError.invalidValue(
                value,
                EncodingError.Context(codingPath: [], debugDescription: "Forced encode failure")
            )
        }
    }

    private func makeTemporaryStorage(encoder: JSONEncoder = JSONEncoder()) -> StorageContext {
        let suiteName = "test.suite.\(UUID().uuidString)"
        let userDefaults = UserDefaults(suiteName: suiteName) ?? .standard
        let key = "test_active_trip"
        let storage = UserDefaultsActiveTripStorage(userDefaults: userDefaults, storageKey: key, encoder: encoder)
        return StorageContext(storage: storage, userDefaults: userDefaults, suiteName: suiteName, key: key)
    }

    @Test("Saving and loading active trip summary round-trips successfully")
    func saveAndLoadActiveTrip() {
        let context = makeTemporaryStorage()
        defer { context.userDefaults.removePersistentDomain(forName: context.suiteName) }

        let original = ActiveTripSummary(
            tripID: UUID(),
            myParticipantID: UUID(),
            roomCode: "654321",
            startName: "Universitas Ciputra",
            destinationName: "Ciputra World",
            distanceText: "9 km",
            memberNames: ["Nathan", "Mathew"],
            status: .lobby,
            isLeader: true
        )

        context.storage.SaveActiveTrip(original)
        let loaded = context.storage.LoadActiveTrip()

        #expect(loaded != nil)
        #expect(loaded?.tripID == original.tripID)
        #expect(loaded?.myParticipantID == original.myParticipantID)
        #expect(loaded?.roomCode == "654321")
        #expect(loaded?.startName == "Universitas Ciputra")
        #expect(loaded?.destinationName == "Ciputra World")
        #expect(loaded?.distanceText == "9 km")
        #expect(loaded?.memberNames == ["Nathan", "Mathew"])
        #expect(loaded?.status == .lobby)
        #expect(loaded?.isLeader == true)
    }

    @Test("Failed encode clears the stale summary without throwing")
    func FailedEncodeClearsStaleSummary() {
        let context = makeTemporaryStorage(encoder: FailingJSONEncoder())
        defer { context.userDefaults.removePersistentDomain(forName: context.suiteName) }

        let summary = ActiveTripSummary(
            tripID: UUID(),
            myParticipantID: UUID(),
            roomCode: "654321",
            startName: "Universitas Ciputra",
            destinationName: "Ciputra World",
            distanceText: "9 km",
            memberNames: ["Nathan"],
            status: .lobby,
            isLeader: true
        )
        let seed = UserDefaultsActiveTripStorage(userDefaults: context.userDefaults, storageKey: context.key)
        seed.SaveActiveTrip(summary)
        #expect(context.storage.LoadActiveTrip() != nil)

        context.storage.SaveActiveTrip(summary)

        #expect(context.storage.LoadActiveTrip() == nil)
    }

    @Test("Clearing active trip removes stored data")
    func clearActiveTrip() {
        let context = makeTemporaryStorage()
        defer { context.userDefaults.removePersistentDomain(forName: context.suiteName) }

        let summary = ActiveTripSummary(
            tripID: UUID(),
            myParticipantID: UUID(),
            roomCode: "123456",
            startName: "Point A",
            destinationName: "Point B",
            memberNames: ["Driver"],
            status: .lobby,
            isLeader: false
        )

        context.storage.SaveActiveTrip(summary)
        #expect(context.storage.LoadActiveTrip() != nil)

        context.storage.ClearActiveTrip()
        #expect(context.storage.LoadActiveTrip() == nil)
    }
}

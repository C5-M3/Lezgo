//
//  ActiveTripStorage.swift
//  Lezgo
//
//  Created by Rizal Pratama on 27/10/26.
//

import Foundation

/// Local persistence protocol for the active or draft trip summary (US-03).
protocol ActiveTripStorage: Sendable {
    /// Persists the summary, clearing any cached one first when encoding fails so a stale trip is never shown.
    /// Stays nonthrowing because callers cannot recover from an encode failure; clearing is the safe fallback.
    func SaveActiveTrip(_ summary: ActiveTripSummary)
    func LoadActiveTrip() -> ActiveTripSummary?
    func ClearActiveTrip()
}

/// Stores the active trip summary in UserDefaults as JSON data.
final class UserDefaultsActiveTripStorage: ActiveTripStorage, @unchecked Sendable {
    private let userDefaults: UserDefaults
    private let storageKey: String
    private let encoder: JSONEncoder

    init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = "active_trip_summary",
        encoder: JSONEncoder = JSONEncoder()
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        self.encoder = encoder
    }

    func SaveActiveTrip(_ summary: ActiveTripSummary) {
        guard let data = try? encoder.encode(summary) else {
            ClearActiveTrip()
            return
        }
        userDefaults.set(data, forKey: storageKey)
    }

    func LoadActiveTrip() -> ActiveTripSummary? {
        guard let data = userDefaults.data(forKey: storageKey),
              let summary = try? JSONDecoder().decode(ActiveTripSummary.self, from: data) else {
            return nil
        }
        return summary
    }

    func ClearActiveTrip() {
        userDefaults.removeObject(forKey: storageKey)
    }
}

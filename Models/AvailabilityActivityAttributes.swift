// AvailabilityActivityAttributes.swift
// Findsiter
//
// Shared ActivityAttributes for the "I'm available NOW" broadcast Live Activity.
// This file is included in BOTH the main app target and the Widget Extension.
// Displays countdown timer to broadcast expiry in Dynamic Island + Lock Screen.

import ActivityKit
import Foundation

struct AvailabilityActivityAttributes: ActivityAttributes {

    // MARK: - Static Context (set once when activity starts)

    /// City name where the sitter is broadcasting (e.g. "תל אביב").
    let cityName: String?

    /// Optional message from the sitter (e.g. "זמינה להיום אחה״צ!").
    let message: String?

    /// When the broadcast was published.
    let broadcastStartTime: Date

    /// When the broadcast expires — the widget counts down to this.
    let expiresAt: Date

    /// Broadcast radius in kilometers.
    let radiusKm: Double

    // MARK: - Dynamic State (updated live)

    struct ContentState: Codable, Hashable {
        /// Descriptive status label.
        let status: String  // "משודר" | "הסתיים"
    }
}

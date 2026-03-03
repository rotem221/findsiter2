// ParentRequestActivityAttributes.swift
// Findsiter
//
// Shared ActivityAttributes for the parent "looking for babysitter" Live Activity.
// This file is included in BOTH the main app target and the Widget Extension.
// Displays countdown timer to request expiry in Dynamic Island + Lock Screen.
// Mirrors AvailabilityActivityAttributes but with parent-specific branding.

import ActivityKit
import Foundation

struct ParentRequestActivityAttributes: ActivityAttributes {

    // MARK: - Static Context (set once when activity starts)

    /// City name where the parent is looking (e.g. "תל אביב").
    let cityName: String?

    /// Optional message from the parent (e.g. "מחפש/ת בייביסיטר להיום אחה״צ!").
    let message: String?

    /// When the request was published.
    let requestStartTime: Date

    /// When the request expires — the widget counts down to this.
    let expiresAt: Date

    /// Request broadcast radius in kilometers.
    let radiusKm: Double

    // MARK: - Dynamic State (updated live)

    struct ContentState: Codable, Hashable {
        /// Descriptive status label.
        let status: String  // "משודר" | "הסתיים"
    }
}

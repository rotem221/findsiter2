// ShiftActivityAttributes.swift
// Findsiter
//
// Shared ActivityAttributes for the babysitting shift Live Activity.
// This file is included in BOTH the main app target and the Widget Extension.

import ActivityKit
import Foundation

struct ShiftActivityAttributes: ActivityAttributes {

    // MARK: - Static Context (set once when activity starts)

    /// Display name of the counterpart (parent for sitter, sitter for parent).
    let counterpartName: String

    /// Pre-downloaded profile image bytes (Live Activities can't use AsyncImage).
    let counterpartImageData: Data?

    /// When the shift started (arrival_time).
    let shiftStartTime: Date

    /// Scheduled end time of the shift.
    let scheduledEndTime: Date

    /// Role of the current user ("parent" or "sitter"), used for display labels.
    let userRole: String

    // MARK: - Dynamic State (updated live)

    struct ContentState: Codable, Hashable {
        /// Whether the shift has exceeded the scheduled end time.
        let isOvertime: Bool

        /// Descriptive status label.
        let status: String  // "פעיל" | "שעות נוספות" | "הסתיים"

        /// When overtime began (scheduledEndTime). Set only when isOvertime = true.
        /// The widget uses this to show an upward-counting overtime timer.
        let overtimeStartDate: Date?
    }
}

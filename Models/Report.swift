// Report.swift
// Findsiter
//
// Maps to the `reports` table in the Roshaket Supabase DB.
// Users can report other users for various reasons.

import Foundation
import SwiftUI

enum ReportReason: String, Codable, CaseIterable, Sendable {
    case inappropriateContent = "inappropriate_content"
    case fakeProfile = "fake_profile"
    case harassment = "harassment"
    case spam = "spam"
    case fraud = "fraud"
    case safetyConcern = "safety_concern"
    case inappropriateBehavior = "inappropriate_behavior"
    case other = "other"

    var label: String {
        switch self {
        case .inappropriateContent: "תוכן לא הולם"
        case .fakeProfile: "פרופיל מזויף"
        case .harassment: "הטרדה"
        case .spam: "ספאם"
        case .fraud: "הונאה"
        case .safetyConcern: "חשש לבטיחות"
        case .inappropriateBehavior: "התנהגות לא הולמת"
        case .other: "אחר"
        }
    }

    var priority: String {
        switch self {
        case .safetyConcern, .fraud: "high"
        case .harassment, .inappropriateBehavior: "medium"
        default: "low"
        }
    }
}

// MARK: - ReportInsert (Write Model)

struct ReportInsert: Codable, Sendable {
    let title: String
    let description: String?
    let reporter_id: String
    let reporter_type: String?
    let reporter_name: String?
    let reporter_email: String?
    let reported_user_id: String
    let reported_user_type: String
    let reported_user_name: String?
    let reported_user_email: String?
    let status: String
    let priority: String
    let category: String
}

// MARK: - Report (Read Model)

struct Report: Codable, Identifiable, Sendable {
    let id: String
    let title: String
    let description: String?
    let reporterID: String
    let reportedUserID: String?
    let reportedUserName: String?
    let reportedUserType: String?
    let status: String
    let priority: String
    let category: String?
    let isRead: Bool
    let readAt: String?
    let resolvedAt: String?
    let resolutionNotes: String?
    let createdAt: String?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case description
        case reporterID = "reporter_id"
        case reportedUserID = "reported_user_id"
        case reportedUserName = "reported_user_name"
        case reportedUserType = "reported_user_type"
        case status
        case priority
        case category
        case isRead = "is_read"
        case readAt = "read_at"
        case resolvedAt = "resolved_at"
        case resolutionNotes = "resolution_notes"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    /// Hebrew status display matching Roshaket DB values.
    var statusDisplay: String {
        switch status {
        case "pending": "ממתין לבדיקה"
        case "reviewing": "בבדיקה"
        case "resolved": "טופל"
        case "rejected": "נדחה"
        default: status
        }
    }

    var statusColor: Color {
        switch status {
        case "pending": .orange
        case "reviewing": .blue
        case "resolved": .green
        case "rejected": .gray
        default: .secondary
        }
    }

    var categoryDisplay: String {
        guard let category else { return "" }
        return ReportReason(rawValue: category)?.label ?? category
    }

    /// Whether the report has an admin update the user hasn't read yet.
    var hasUnreadUpdate: Bool {
        !isRead && status != "pending"
    }
}

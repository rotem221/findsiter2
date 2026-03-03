// SupportTicket.swift
// Findsiter
//
// Models for the support ticket system.
// Maps to `support_tickets` and `support_messages` tables in Supabase.

import Foundation
import SwiftUI

// MARK: - Ticket Status

enum TicketStatus: String, Codable, CaseIterable, Sendable {
    case open = "open"
    case inProgress = "in_progress"
    case resolved = "resolved"
    case closed = "closed"

    var label: String {
        switch self {
        case .open: "פתוח"
        case .inProgress: "בטיפול"
        case .resolved: "נפתר"
        case .closed: "סגור"
        }
    }

    var color: Color {
        switch self {
        case .open: .fsTint
        case .inProgress: .fsWarning
        case .resolved: .fsSuccess
        case .closed: .fsSecondaryLabel
        }
    }

    var icon: String {
        switch self {
        case .open: "circle.dotted"
        case .inProgress: "arrow.triangle.2.circlepath"
        case .resolved: "checkmark.circle.fill"
        case .closed: "xmark.circle.fill"
        }
    }

    /// Whether the user can still send messages in this ticket.
    var canReply: Bool {
        self == .open || self == .inProgress
    }
}

// MARK: - Ticket Category

enum TicketCategory: String, Codable, CaseIterable, Sendable {
    case general = "general"
    case technical = "technical"
    case billing = "billing"
    case safety = "safety"
    case feedback = "feedback"
    case other = "other"

    var label: String {
        switch self {
        case .general: "שאלה כללית"
        case .technical: "בעיה טכנית"
        case .billing: "חיוב ותשלום"
        case .safety: "בטיחות"
        case .feedback: "משוב והצעות"
        case .other: "אחר"
        }
    }

    var icon: String {
        switch self {
        case .general: "questionmark.circle"
        case .technical: "wrench.and.screwdriver"
        case .billing: "creditcard"
        case .safety: "shield.checkered"
        case .feedback: "lightbulb"
        case .other: "ellipsis.circle"
        }
    }
}

// MARK: - Ticket Priority

enum TicketPriority: String, Codable, CaseIterable, Sendable {
    case low = "low"
    case medium = "medium"
    case high = "high"
    case urgent = "urgent"

    var label: String {
        switch self {
        case .low: "נמוכה"
        case .medium: "בינונית"
        case .high: "גבוהה"
        case .urgent: "דחופה"
        }
    }
}

// MARK: - SupportTicket (Read Model)

struct SupportTicket: Codable, Identifiable, Sendable, Equatable, Hashable {
    let id: String
    let subject: String
    let status: String
    let userId: String?
    let userType: String?
    let assignedAdminId: String?
    let category: String?
    let priority: String?
    let source: String?
    let createdAt: String?
    let updatedAt: String?
    let resolvedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case subject
        case status
        case userId = "user_id"
        case userType = "user_type"
        case assignedAdminId = "assigned_admin_id"
        case category
        case priority
        case source
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case resolvedAt = "resolved_at"
    }

    var ticketStatus: TicketStatus {
        TicketStatus(rawValue: status) ?? .open
    }

    var ticketCategory: TicketCategory? {
        guard let category else { return nil }
        return TicketCategory(rawValue: category)
    }

    var categoryDisplay: String {
        ticketCategory?.label ?? category ?? ""
    }

    var formattedDate: String {
        guard let createdAt else { return "" }
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = isoFrac.date(from: createdAt)
            ?? ISO8601DateFormatter().date(from: createdAt)

        guard let date else { return "" }

        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "he")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    var formattedUpdatedDate: String {
        guard let updatedAt else { return formattedDate }
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = isoFrac.date(from: updatedAt)
            ?? ISO8601DateFormatter().date(from: updatedAt)
        guard let date else { return formattedDate }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "he")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func == (lhs: SupportTicket, rhs: SupportTicket) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - SupportTicketInsert (Write Model)

struct SupportTicketInsert: Encodable, Sendable {
    let subject: String
    let status: String
    let user_id: String
    let user_type: String
    let category: String
    let priority: String
    let source: String
}

// MARK: - SupportMessage (Read Model)

struct SupportMessage: Codable, Identifiable, Sendable, Equatable {
    let id: String
    let ticketId: String
    let senderType: String
    let senderId: String?
    let senderName: String?
    let senderAvatar: String?
    let message: String
    let isRead: Bool?
    let readAt: String?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case ticketId = "ticket_id"
        case senderType = "sender_type"
        case senderId = "sender_id"
        case senderName = "sender_name"
        case senderAvatar = "sender_avatar"
        case message
        case isRead = "is_read"
        case readAt = "read_at"
        case createdAt = "created_at"
    }

    var isFromUser: Bool {
        senderType == "user"
    }

    var isSystem: Bool {
        senderType == "system"
    }

    var senderAvatarURL: URL? {
        guard let senderAvatar else { return nil }
        return URL(string: senderAvatar)
    }

    var formattedTime: String {
        guard let createdAt else { return "" }
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = isoFrac.date(from: createdAt)
            ?? ISO8601DateFormatter().date(from: createdAt)
        guard let date else { return "" }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "he")
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            formatter.dateFormat = "HH:mm"
        } else if calendar.isDateInYesterday(date) {
            return "אתמול"
        } else {
            formatter.dateFormat = "dd/MM"
        }
        return formatter.string(from: date)
    }

    static func == (lhs: SupportMessage, rhs: SupportMessage) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - SupportMessageInsert (Write Model)

struct SupportMessageInsert: Encodable, Sendable {
    let ticket_id: String
    let sender_type: String
    let sender_id: String?
    let sender_name: String
    let sender_avatar: String?
    let message: String
    let is_read: Bool
}

// MARK: - Typing Indicator

struct SupportTyping: Codable, Sendable {
    let id: String?
    let ticketId: String
    let userType: String?
    let userId: String?
    let adminId: String?
    let isTyping: Bool
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case ticketId = "ticket_id"
        case userType = "user_type"
        case userId = "user_id"
        case adminId = "admin_id"
        case isTyping = "is_typing"
        case updatedAt = "updated_at"
    }
}

// MARK: - Agent Online Status

struct SupportAgentOnline: Codable, Sendable {
    let id: String
    let adminId: String
    let isOnline: Bool
    let lastSeen: String?

    enum CodingKeys: String, CodingKey {
        case id
        case adminId = "admin_id"
        case isOnline = "is_online"
        case lastSeen = "last_seen"
    }
}

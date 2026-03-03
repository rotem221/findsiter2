// Chat.swift
// Findsiter
//
// Maps to the `chats` table in the Roshaket Supabase DB.
// Each chat is a 1:1 conversation between a parent and a sitter.

import Foundation

// MARK: - Chat Errors

enum ChatError: LocalizedError, Sendable {
    case userBlocked

    var errorDescription: String? {
        switch self {
        case .userBlocked:
            "לא ניתן ליצור שיחה עם משתמש חסום."
        }
    }
}

struct Chat: Codable, Identifiable, Sendable, Hashable {
    let id: String
    var parentID: String?
    var sitterID: String?
    var lastMessageText: String?
    var lastMessageSenderID: String?
    var lastMessageAt: String?
    var unreadCountParent: Int
    var unreadCountSitter: Int
    var isPinned: Bool
    var isBlocked: Bool
    var blockedBy: String?
    var isArchived: Bool
    var createdAt: String?
    var updatedAt: String?

    // MARK: - Joined data (populated from joined query)
    var parentName: String?
    var parentImageURL: URL?
    var sitterName: String?
    var sitterImageURL: URL?

    // Private helper for decoding nested profile data
    private struct ProfilePreview: Codable {
        let name: String?
        let profile_image_url: String?
    }

    enum CodingKeys: String, CodingKey {
        case id
        case parentID = "parent_id"
        case sitterID = "sitter_id"
        case lastMessageText = "last_message_text"
        case lastMessageSenderID = "last_message_sender_id"
        case lastMessageAt = "last_message_at"
        case unreadCountParent = "unread_count_parent"
        case unreadCountSitter = "unread_count_sitter"
        case isPinned = "is_pinned"
        case isBlocked = "is_blocked"
        case blockedBy = "blocked_by"
        case isArchived = "is_archived"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case parent // Nested object from joined query
        case sitter // Nested object from joined query
    }

    // MARK: - Custom Decoder

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        parentID = try c.decodeIfPresent(String.self, forKey: .parentID)
        sitterID = try c.decodeIfPresent(String.self, forKey: .sitterID)
        lastMessageText = try c.decodeIfPresent(String.self, forKey: .lastMessageText)
        lastMessageSenderID = try c.decodeIfPresent(String.self, forKey: .lastMessageSenderID)
        lastMessageAt = try c.decodeIfPresent(String.self, forKey: .lastMessageAt)
        unreadCountParent = (try? c.decode(Int.self, forKey: .unreadCountParent)) ?? 0
        unreadCountSitter = (try? c.decode(Int.self, forKey: .unreadCountSitter)) ?? 0
        isPinned = (try? c.decode(Bool.self, forKey: .isPinned)) ?? false
        isBlocked = (try? c.decode(Bool.self, forKey: .isBlocked)) ?? false
        blockedBy = try c.decodeIfPresent(String.self, forKey: .blockedBy)
        isArchived = (try? c.decode(Bool.self, forKey: .isArchived)) ?? false
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)

        // Decode joined data
        if let parentObj = try? c.decodeIfPresent(ProfilePreview.self, forKey: .parent) {
            parentName = parentObj.name
            if let urlString = parentObj.profile_image_url {
                parentImageURL = URL(string: urlString)
            }
        }

        if let sitterObj = try? c.decodeIfPresent(ProfilePreview.self, forKey: .sitter) {
            sitterName = sitterObj.name
            if let urlString = sitterObj.profile_image_url {
                sitterImageURL = URL(string: urlString)
            }
        }
    }

    // MARK: - Encodable

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(parentID, forKey: .parentID)
        try container.encodeIfPresent(sitterID, forKey: .sitterID)
        try container.encodeIfPresent(lastMessageText, forKey: .lastMessageText)
        try container.encodeIfPresent(lastMessageSenderID, forKey: .lastMessageSenderID)
        try container.encodeIfPresent(lastMessageAt, forKey: .lastMessageAt)
        try container.encode(unreadCountParent, forKey: .unreadCountParent)
        try container.encode(unreadCountSitter, forKey: .unreadCountSitter)
        try container.encode(isPinned, forKey: .isPinned)
        try container.encode(isBlocked, forKey: .isBlocked)
        try container.encodeIfPresent(blockedBy, forKey: .blockedBy)
        try container.encode(isArchived, forKey: .isArchived)
        try container.encodeIfPresent(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(updatedAt, forKey: .updatedAt)
        
        // We do not encode 'parent' or 'sitter' nested objects as they are read-only joined data
    }

    // Memberwise init for previews
    init(
        id: String,
        parentID: String? = nil,
        sitterID: String? = nil,
        lastMessageText: String? = nil,
        lastMessageSenderID: String? = nil,
        lastMessageAt: String? = nil,
        unreadCountParent: Int = 0,
        unreadCountSitter: Int = 0,
        isPinned: Bool = false,
        isBlocked: Bool = false,
        isArchived: Bool = false
    ) {
        self.id = id
        self.parentID = parentID
        self.sitterID = sitterID
        self.lastMessageText = lastMessageText
        self.lastMessageSenderID = lastMessageSenderID
        self.lastMessageAt = lastMessageAt
        self.unreadCountParent = unreadCountParent
        self.unreadCountSitter = unreadCountSitter
        self.isPinned = isPinned
        self.isBlocked = isBlocked
        self.isArchived = isArchived
    }

    // MARK: - Hashable

    static func == (lhs: Chat, rhs: Chat) -> Bool {
        lhs.id == rhs.id
        && lhs.lastMessageText == rhs.lastMessageText
        && lhs.lastMessageAt == rhs.lastMessageAt
        && lhs.unreadCountParent == rhs.unreadCountParent
        && lhs.unreadCountSitter == rhs.unreadCountSitter
        && lhs.isArchived == rhs.isArchived
        && lhs.isBlocked == rhs.isBlocked
    }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    // MARK: - Convenience

    func unreadCount(for role: UserRole) -> Int {
        role == .parent ? unreadCountParent : unreadCountSitter
    }

    func counterpartName(for role: UserRole) -> String {
        (role == .parent ? sitterName : parentName) ?? "---"
    }

    func counterpartImageURL(for role: UserRole) -> URL? {
        role == .parent ? sitterImageURL : parentImageURL
    }

    var formattedLastMessageTime: String? {
        guard let iso = lastMessageAt else { return nil }
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = isoFormatter.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        guard let date else { return nil }

        let cal = Calendar.current
        if cal.isDateInToday(date) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "he_IL")
            f.dateFormat = "HH:mm"
            return f.string(from: date)
        } else if cal.isDateInYesterday(date) {
            return "אתמול"
        } else {
            let f = DateFormatter()
            f.locale = Locale(identifier: "he_IL")
            f.dateFormat = "dd/MM"
            return f.string(from: date)
        }
    }
}

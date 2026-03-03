// Message.swift
// Findsiter
//
// Maps to the `messages` table in the Roshaket Supabase DB.

import Foundation

struct Message: Codable, Identifiable, Sendable, Hashable {
    let id: String
    var chatID: String
    var senderID: String
    var senderType: String       // "parent" or "sitter"
    var text: String?
    var audioURI: String?
    var audioDuration: Double?
    var fileURI: String?
    var fileType: String?
    var isRead: Bool
    var readAt: String?
    var isDeleted: Bool
    var deletedAt: String?
    var createdAt: String?
    var updatedAt: String?

    // Runtime
    var senderName: String?
    var senderImageURL: URL?

    enum CodingKeys: String, CodingKey {
        case id
        case chatID = "chat_id"
        case senderID = "sender_id"
        case senderType = "sender_type"
        case text
        case audioURI = "audio_uri"
        case audioDuration = "audio_duration"
        case fileURI = "file_uri"
        case fileType = "file_type"
        case isRead = "is_read"
        case readAt = "read_at"
        case isDeleted = "is_deleted"
        case deletedAt = "deleted_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        chatID = try c.decode(String.self, forKey: .chatID)
        senderID = try c.decode(String.self, forKey: .senderID)
        senderType = (try? c.decode(String.self, forKey: .senderType)) ?? "parent"
        text = try c.decodeIfPresent(String.self, forKey: .text)
        audioURI = try c.decodeIfPresent(String.self, forKey: .audioURI)
        audioDuration = try c.decodeIfPresent(Double.self, forKey: .audioDuration)
        fileURI = try c.decodeIfPresent(String.self, forKey: .fileURI)
        fileType = try c.decodeIfPresent(String.self, forKey: .fileType)
        isRead = (try? c.decode(Bool.self, forKey: .isRead)) ?? false
        readAt = try c.decodeIfPresent(String.self, forKey: .readAt)
        isDeleted = (try? c.decode(Bool.self, forKey: .isDeleted)) ?? false
        deletedAt = try c.decodeIfPresent(String.self, forKey: .deletedAt)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
    }

    // Preview init
    init(
        id: String,
        chatID: String,
        senderID: String,
        senderType: String,
        text: String?,
        audioURI: String? = nil,
        audioDuration: Double? = nil,
        fileURI: String? = nil,
        fileType: String? = nil,
        createdAt: String? = nil,
        isRead: Bool = false,
        isDeleted: Bool = false
    ) {
        self.id = id
        self.chatID = chatID
        self.senderID = senderID
        self.senderType = senderType
        self.text = text
        self.audioURI = audioURI
        self.audioDuration = audioDuration
        self.fileURI = fileURI
        self.fileType = fileType
        self.createdAt = createdAt
        self.isRead = isRead
        self.isDeleted = isDeleted
    }

    // MARK: - Hashable
    static func == (lhs: Message, rhs: Message) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    // MARK: - Convenience

    var formattedTime: String {
        guard let iso = createdAt else { return "" }
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = isoFormatter.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        guard let date else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    var parsedDate: Date? {
        guard let iso = createdAt else { return nil }
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return isoFormatter.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
    }

    /// Check if sender is the current user
    func isMine(userID: String) -> Bool {
        senderID == userID
    }

    /// Whether this is a voice message
    var isVoiceMessage: Bool {
        guard let uri = audioURI, !uri.isEmpty else { return false }
        return true
    }

    /// Whether this is an image message.
    /// Accepts "images", "image" in file_type, OR any file_uri that looks like an image URL
    /// when file_type is nil (matches web app behavior which only checks file_uri existence).
    var isImageMessage: Bool {
        guard let uri = fileURI, !uri.isEmpty else { return false }

        // Explicit file_type check
        if let ft = fileType?.lowercased() {
            return ft == "images" || ft == "image"
        }

        // Fallback: if file_type is nil, check if file_uri looks like an image URL
        // (not audio, not other file types)
        let lower = uri.lowercased()
        let imageExtensions = [".jpg", ".jpeg", ".png", ".gif", ".webp", ".heic", ".heif"]
        if imageExtensions.contains(where: { lower.contains($0) }) {
            return true
        }

        return false
    }

    /// Parse fileURI into [URL] for image messages.
    /// Supports both a JSON array (e.g. `["url1","url2"]`) and a plain single URL string.
    var imageURLs: [URL] {
        guard let uri = fileURI, !uri.isEmpty else { return [] }
        guard let data = uri.data(using: .utf8) else { return [] }

        // Try JSON array first (Roshaket RN app stores as JSON array)
        if let array = try? JSONSerialization.jsonObject(with: data) as? [String] {
            return array.compactMap { urlString in
                // Handle URLs that might need percent-encoding
                if let url = URL(string: urlString) { return url }
                if let encoded = urlString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                   let url = URL(string: encoded) { return url }
                return nil
            }
        }

        // Fallback: single URL string (not JSON-wrapped)
        let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed) {
            return [url]
        }
        // Try percent-encoding as last resort
        if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: encoded) {
            return [url]
        }

        return []
    }

    /// Formatted audio duration string (e.g., "0:23")
    var formattedAudioDuration: String {
        guard let duration = audioDuration else { return "0:00" }
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - MessageInsert

struct MessageInsert: Codable, Sendable {
    let chatID: String
    let senderID: String
    let senderType: String
    var text: String?
    var audioURI: String?
    var audioDuration: Double?
    var fileURI: String?
    var fileType: String?

    enum CodingKeys: String, CodingKey {
        case chatID = "chat_id"
        case senderID = "sender_id"
        case senderType = "sender_type"
        case text
        case audioURI = "audio_uri"
        case audioDuration = "audio_duration"
        case fileURI = "file_uri"
        case fileType = "file_type"
    }
}

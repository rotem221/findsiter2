// Review.swift
// Findsiter
//
// Maps to the `reviews` table in the Roshaket Supabase DB.
// Parents write reviews about sitters after completed bookings.

import Foundation

struct Review: Codable, Identifiable, Sendable, Hashable {
    let id: String
    let parentID: String
    let sitterID: String
    let bookingID: String?
    let rating: Int           // 1–5
    let comment: String?
    let createdAt: String?

    // MARK: - Joined data (from nested query)
    var sitterName: String?
    var sitterImageURL: URL?
    var parentName: String?
    var parentImageURL: URL?

    private struct ProfilePreview: Codable {
        let name: String?
        let profile_image_url: String?
    }

    enum CodingKeys: String, CodingKey {
        case id
        case parentID = "parent_id"
        case sitterID = "sitter_id"
        case bookingID = "booking_id"
        case rating
        case comment
        case createdAt = "created_at"
        case sitter   // Nested join
        case parent   // Nested join
    }

    // MARK: - Custom Decoder

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        id = try c.decode(String.self, forKey: .id)
        parentID = try c.decode(String.self, forKey: .parentID)
        sitterID = try c.decode(String.self, forKey: .sitterID)
        bookingID = try c.decodeIfPresent(String.self, forKey: .bookingID)
        rating = (try? c.decode(Int.self, forKey: .rating)) ?? 0
        comment = try c.decodeIfPresent(String.self, forKey: .comment)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)

        // Decode joined sitter profile
        if let sitterObj = try? c.decodeIfPresent(ProfilePreview.self, forKey: .sitter) {
            sitterName = sitterObj.name
            if let urlStr = sitterObj.profile_image_url {
                sitterImageURL = URL(string: urlStr)
            }
        }

        // Decode joined parent profile
        if let parentObj = try? c.decodeIfPresent(ProfilePreview.self, forKey: .parent) {
            parentName = parentObj.name
            if let urlStr = parentObj.profile_image_url {
                parentImageURL = URL(string: urlStr)
            }
        }
    }

    // MARK: - Encodable

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(parentID, forKey: .parentID)
        try container.encode(sitterID, forKey: .sitterID)
        try container.encodeIfPresent(bookingID, forKey: .bookingID)
        try container.encode(rating, forKey: .rating)
        try container.encodeIfPresent(comment, forKey: .comment)
        try container.encodeIfPresent(createdAt, forKey: .createdAt)
    }

    // MARK: - Hashable

    static func == (lhs: Review, rhs: Review) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    // MARK: - Convenience

    /// Hebrew formatted date, e.g. "15 בינואר 2025"
    var formattedDate: String? {
        guard let createdAt else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = iso.date(from: createdAt) ?? ISO8601DateFormatter().date(from: createdAt)
        guard let date else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateFormat = "d בMMMM yyyy"
        return f.string(from: date)
    }

    /// Star display string, e.g. "★★★★☆"
    var starsDisplay: String {
        String(repeating: "★", count: rating) + String(repeating: "☆", count: max(0, 5 - rating))
    }
}

// MARK: - ReviewInsert (for creating new reviews)

struct ReviewInsert: Codable, Sendable {
    let parentID: String
    let sitterID: String
    let bookingID: String
    let rating: Int
    let comment: String?

    enum CodingKeys: String, CodingKey {
        case parentID = "parent_id"
        case sitterID = "sitter_id"
        case bookingID = "booking_id"
        case rating
        case comment
    }
}

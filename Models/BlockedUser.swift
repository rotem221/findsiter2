// BlockedUser.swift
// Findsiter
//
// Maps to the `blocked_users` table in Supabase.
// Parents can block sitters to hide them from the map and prevent messaging.

import Foundation

struct BlockedUser: Codable, Identifiable, Sendable, Hashable {
    let id: String
    let blockerID: String
    let blockedUserID: String
    let reason: String?
    let createdAt: String?

    // MARK: - Joined data (from nested query — sitter side)
    var blockedUserName: String?
    var blockedUserImageURL: URL?
    var blockedUserCity: String?

    private struct SitterPreview: Codable {
        let name: String?
        let profile_image_url: String?
        let city: String?
    }

    enum CodingKeys: String, CodingKey {
        case id
        case blockerID = "blocker_id"
        case blockedUserID = "blocked_user_id"
        case reason
        case createdAt = "created_at"
        case sitter   // Nested join
    }

    // MARK: - Custom Decoder

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        id = try c.decode(String.self, forKey: .id)
        blockerID = try c.decode(String.self, forKey: .blockerID)
        blockedUserID = try c.decode(String.self, forKey: .blockedUserID)
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)

        // Decode joined sitter profile
        if let sitterObj = try? c.decodeIfPresent(SitterPreview.self, forKey: .sitter) {
            blockedUserName = sitterObj.name
            blockedUserCity = sitterObj.city
            if let urlStr = sitterObj.profile_image_url {
                blockedUserImageURL = URL(string: urlStr)
            }
        }
    }

    // MARK: - Encodable

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(blockerID, forKey: .blockerID)
        try container.encode(blockedUserID, forKey: .blockedUserID)
        try container.encodeIfPresent(reason, forKey: .reason)
        try container.encodeIfPresent(createdAt, forKey: .createdAt)
    }

    // MARK: - Hashable

    static func == (lhs: BlockedUser, rhs: BlockedUser) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    // MARK: - Convenience

    /// Hebrew city display for blocked user.
    var blockedUserCityDisplay: String? {
        guard let blockedUserCity, !blockedUserCity.isEmpty else { return nil }
        return CityGeocoder.hebrewName(for: blockedUserCity)
    }
}

// MARK: - BlockedUserInsert

struct BlockedUserInsert: Codable, Sendable {
    let blockerID: String
    let blockedUserID: String
    let reason: String?

    enum CodingKeys: String, CodingKey {
        case blockerID = "blocker_id"
        case blockedUserID = "blocked_user_id"
        case reason
    }
}

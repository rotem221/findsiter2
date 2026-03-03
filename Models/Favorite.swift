// Favorite.swift
// Findsiter
//
// Maps to the `favorites` table in the Roshaket Supabase DB.
// Parents can favorite sitters for quick access later.

import Foundation

struct Favorite: Codable, Identifiable, Sendable, Hashable {
    let id: String
    let parentID: String
    let sitterID: String
    let createdAt: String?

    // MARK: - Joined data (from nested query — sitter side)
    var sitterName: String?
    var sitterImageURL: URL?
    var sitterCity: String?
    var sitterRating: Double?
    var sitterReviewCount: Int?

    // MARK: - Joined data (from nested query — parent side, for sitter's favorites view)
    var parentName: String?
    var parentImageURL: URL?
    var parentCity: String?

    private struct SitterPreview: Codable {
        let name: String?
        let profile_image_url: String?
        let city: String?
        let rating: Double?
        let review_count: Int?
    }

    private struct ParentPreview: Codable {
        let name: String?
        let profile_image_url: String?
        let city: String?
    }

    enum CodingKeys: String, CodingKey {
        case id
        case parentID = "parent_id"
        case sitterID = "sitter_id"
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
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)

        // Decode joined sitter profile
        if let sitterObj = try? c.decodeIfPresent(SitterPreview.self, forKey: .sitter) {
            sitterName = sitterObj.name
            sitterCity = sitterObj.city
            sitterRating = sitterObj.rating
            sitterReviewCount = sitterObj.review_count
            if let urlStr = sitterObj.profile_image_url {
                sitterImageURL = URL(string: urlStr)
            }
        }

        // Decode joined parent profile
        if let parentObj = try? c.decodeIfPresent(ParentPreview.self, forKey: .parent) {
            parentName = parentObj.name
            parentCity = parentObj.city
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
        try container.encodeIfPresent(createdAt, forKey: .createdAt)
    }

    // MARK: - Hashable

    static func == (lhs: Favorite, rhs: Favorite) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    // MARK: - Convenience

    /// Hebrew city display for sitter.
    var sitterCityDisplay: String? {
        guard let sitterCity, !sitterCity.isEmpty else { return nil }
        return CityGeocoder.hebrewName(for: sitterCity)
    }

    /// Hebrew city display for parent.
    var parentCityDisplay: String? {
        guard let parentCity, !parentCity.isEmpty else { return nil }
        return CityGeocoder.hebrewName(for: parentCity)
    }
}

// MARK: - FavoriteInsert

struct FavoriteInsert: Codable, Sendable {
    let parentID: String
    let sitterID: String

    enum CodingKeys: String, CodingKey {
        case parentID = "parent_id"
        case sitterID = "sitter_id"
    }
}

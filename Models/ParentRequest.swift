// ParentRequest.swift
// Findsiter
//
// Represents a parent's "looking for a babysitter" broadcast.
// Stored in the `parent_requests` Supabase table
// with an expiration timestamp.
// Mirrors InstantAvailability but for parents.

import Foundation

struct ParentRequest: Codable, Identifiable, Sendable, Hashable {

    let id: String
    let parentID: String
    let latitude: Double
    let longitude: Double
    let radiusKm: Double
    let city: String?
    let message: String?
    let expiresAt: String    // ISO 8601 timestamptz
    let createdAt: String?

    // Joined parent data (for sitter-side display)
    var parentName: String?
    var parentImageURL: URL?

    // MARK: - Coding Keys

    enum CodingKeys: String, CodingKey {
        case id
        case parentID = "parent_id"
        case latitude, longitude
        case radiusKm = "radius_km"
        case city, message
        case expiresAt = "expires_at"
        case createdAt = "created_at"
        case parent  // Nested join
    }

    private struct ParentPreview: Codable {
        let name: String?
        let profile_image_url: String?
    }

    // MARK: - Custom Decoder

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        parentID = try c.decode(String.self, forKey: .parentID)
        latitude = try c.decode(Double.self, forKey: .latitude)
        longitude = try c.decode(Double.self, forKey: .longitude)
        radiusKm = (try? c.decode(Double.self, forKey: .radiusKm)) ?? 5.0
        city = try c.decodeIfPresent(String.self, forKey: .city)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        expiresAt = try c.decode(String.self, forKey: .expiresAt)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)

        if let preview = try? c.decodeIfPresent(ParentPreview.self, forKey: .parent) {
            parentName = preview.name
            if let url = preview.profile_image_url {
                parentImageURL = URL(string: url)
            }
        }
    }

    // MARK: - Encodable

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(parentID, forKey: .parentID)
        try c.encode(latitude, forKey: .latitude)
        try c.encode(longitude, forKey: .longitude)
        try c.encode(radiusKm, forKey: .radiusKm)
        try c.encodeIfPresent(city, forKey: .city)
        try c.encodeIfPresent(message, forKey: .message)
        try c.encode(expiresAt, forKey: .expiresAt)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
    }

    // MARK: - Hashable

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    // MARK: - Computed

    var isExpired: Bool {
        guard let date = parsedExpiresAt else { return true }
        return date < Date()
    }

    var remainingMinutes: Int? {
        guard let date = parsedExpiresAt else { return nil }
        let diff = date.timeIntervalSince(Date())
        return diff > 0 ? Int(diff / 60) : nil
    }

    private var parsedExpiresAt: Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: expiresAt) { return date }
        // Retry without fractional seconds
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: expiresAt)
    }
}

// MARK: - Insert Payload

struct ParentRequestInsert: Codable, Sendable {
    let parentID: String
    let latitude: Double
    let longitude: Double
    let radiusKm: Double
    let city: String?
    let message: String?
    let expiresAt: String

    enum CodingKeys: String, CodingKey {
        case parentID = "parent_id"
        case latitude, longitude
        case radiusKm = "radius_km"
        case city, message
        case expiresAt = "expires_at"
    }
}

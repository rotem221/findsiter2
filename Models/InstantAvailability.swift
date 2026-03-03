// InstantAvailability.swift
// Findsiter
//
// Represents a sitter's "I'm available NOW" broadcast.
// Stored in the `instant_availability` Supabase table
// with an expiration timestamp.

import Foundation

struct InstantAvailability: Codable, Identifiable, Sendable, Hashable {

    let id: String
    let sitterID: String
    let latitude: Double
    let longitude: Double
    let radiusKm: Double
    let city: String?
    let message: String?
    let expiresAt: String    // ISO 8601 timestamptz
    let createdAt: String?

    // Joined sitter data (for parent-side display)
    var sitterName: String?
    var sitterImageURL: URL?
    var sitterRating: Double?

    // MARK: - Coding Keys

    enum CodingKeys: String, CodingKey {
        case id
        case sitterID = "sitter_id"
        case latitude, longitude
        case radiusKm = "radius_km"
        case city, message
        case expiresAt = "expires_at"
        case createdAt = "created_at"
        case sitter  // Nested join
    }

    private struct SitterPreview: Codable {
        let name: String?
        let profile_image_url: String?
        let rating: Double?
    }

    // MARK: - Custom Decoder

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        sitterID = try c.decode(String.self, forKey: .sitterID)
        latitude = try c.decode(Double.self, forKey: .latitude)
        longitude = try c.decode(Double.self, forKey: .longitude)
        radiusKm = (try? c.decode(Double.self, forKey: .radiusKm)) ?? 5.0
        city = try c.decodeIfPresent(String.self, forKey: .city)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        expiresAt = try c.decode(String.self, forKey: .expiresAt)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)

        if let preview = try? c.decodeIfPresent(SitterPreview.self, forKey: .sitter) {
            sitterName = preview.name
            sitterRating = preview.rating
            if let url = preview.profile_image_url {
                sitterImageURL = URL(string: url)
            }
        }
    }

    // MARK: - Encodable

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(sitterID, forKey: .sitterID)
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

struct InstantAvailabilityInsert: Codable, Sendable {
    let sitterID: String
    let latitude: Double
    let longitude: Double
    let radiusKm: Double
    let city: String?
    let message: String?
    let expiresAt: String

    enum CodingKeys: String, CodingKey {
        case sitterID = "sitter_id"
        case latitude, longitude
        case radiusKm = "radius_km"
        case city, message
        case expiresAt = "expires_at"
    }
}

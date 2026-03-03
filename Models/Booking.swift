// Booking.swift
// Findsiter
//
// Maps to the `bookings` table in the Roshaket Supabase DB.

import Foundation

struct Booking: Codable, Identifiable, Sendable, Hashable {
    let id: String
    var parentID: String
    var sitterID: String
    var bookingDate: String       // "YYYY-MM-DD"
    var startTime: String         // "HH:MM"
    var endTime: String           // "HH:MM"
    var status: BookingStatus
    var totalPrice: Double
    var kidsIDs: [String]
    var notes: String?
    var arrivalTime: String?      // ISO timestamp
    var finishTime: String?       // ISO timestamp
    var expectedArrivalTime: String?
    var cancellationReason: String?
    var endRequestedAt: String?
    var endRequestStatus: String?
    var createdAt: String?
    var updatedAt: String?

    // MARK: - Joined data (set from joined query)
    var parentName: String?
    var sitterName: String?
    var parentImageURL: URL?
    var sitterImageURL: URL?
    var parentCity: String?
    var sitterCity: String?
    var sitterRating: Double?
    var parentRating: Double?
    var parentLatitude: Double?
    var parentLongitude: Double?

    // Private helper for decoding nested profile data
    private struct ProfilePreview: Decodable {
        let name: String?
        let profile_image_url: String?
        let city: String?
        let rating: Double?
        let latitude: Double?
        let longitude: Double?

        enum CodingKeys: String, CodingKey {
            case name, profile_image_url, city, rating, latitude, longitude
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decodeIfPresent(String.self, forKey: .name)
            profile_image_url = try c.decodeIfPresent(String.self, forKey: .profile_image_url)
            city = try c.decodeIfPresent(String.self, forKey: .city)
            latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
            longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
            // rating may arrive as Double, Int, or String
            if let d = try? c.decodeIfPresent(Double.self, forKey: .rating) {
                rating = d
            } else if let i = try? c.decodeIfPresent(Int.self, forKey: .rating) {
                rating = Double(i)
            } else if let s = try? c.decodeIfPresent(String.self, forKey: .rating),
                      let d = Double(s) {
                rating = d
            } else {
                rating = nil
            }
        }
    }

    enum CodingKeys: String, CodingKey {
        case id
        case parentID = "parent_id"
        case sitterID = "sitter_id"
        case bookingDate = "booking_date"
        case startTime = "start_time"
        case endTime = "end_time"
        case status
        case totalPrice = "total_price"
        case kidsIDs = "kids_ids"
        case notes
        case arrivalTime = "arrival_time"
        case finishTime = "finish_time"
        case expectedArrivalTime = "expected_arrival_time"
        case cancellationReason = "cancellation_reason"
        case endRequestedAt = "end_requested_at"
        case endRequestStatus = "end_request_status"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case parent // Nested object
        case sitter // Nested object
    }
    
    // MARK: - Custom Decoder

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        // Primary key — required
        id = try c.decode(String.self, forKey: .id)

        // Foreign keys — required but handle UUID/String flexibly
        parentID = try c.decode(String.self, forKey: .parentID)
        sitterID = try c.decode(String.self, forKey: .sitterID)

        // Core booking fields
        bookingDate = try c.decode(String.self, forKey: .bookingDate)
        startTime = (try? c.decode(String.self, forKey: .startTime)) ?? "00:00"
        endTime = (try? c.decode(String.self, forKey: .endTime)) ?? "00:00"

        // Status — fallback to .pending if unknown value from DB
        if let rawStatus = try? c.decode(String.self, forKey: .status),
           let parsed = BookingStatus(rawValue: rawStatus) {
            status = parsed
        } else {
            status = (try? c.decode(BookingStatus.self, forKey: .status)) ?? .pending
        }

        // Price — handle both Double and Int representations
        if let d = try? c.decode(Double.self, forKey: .totalPrice) {
            totalPrice = d
        } else if let i = try? c.decode(Int.self, forKey: .totalPrice) {
            totalPrice = Double(i)
        } else {
            totalPrice = 0
        }

        kidsIDs = (try? c.decode([String].self, forKey: .kidsIDs)) ?? []
        notes = try? c.decodeIfPresent(String.self, forKey: .notes)
        arrivalTime = try? c.decodeIfPresent(String.self, forKey: .arrivalTime)
        finishTime = try? c.decodeIfPresent(String.self, forKey: .finishTime)
        expectedArrivalTime = try? c.decodeIfPresent(String.self, forKey: .expectedArrivalTime)
        cancellationReason = try? c.decodeIfPresent(String.self, forKey: .cancellationReason)
        endRequestedAt = try? c.decodeIfPresent(String.self, forKey: .endRequestedAt)
        endRequestStatus = try? c.decodeIfPresent(String.self, forKey: .endRequestStatus)
        createdAt = try? c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try? c.decodeIfPresent(String.self, forKey: .updatedAt)

        // Decode joined data (nested profile objects from Supabase join)
        // PostgREST may return a single object or an array depending on FK cardinality
        if let parentObj = Self.decodeProfile(from: c, forKey: .parent) {
            parentName = parentObj.name
            parentCity = parentObj.city
            parentRating = parentObj.rating
            parentLatitude = parentObj.latitude
            parentLongitude = parentObj.longitude
            if let urlString = parentObj.profile_image_url {
                parentImageURL = URL(string: urlString)
            }
        }

        if let sitterObj = Self.decodeProfile(from: c, forKey: .sitter) {
            sitterName = sitterObj.name
            sitterCity = sitterObj.city
            sitterRating = sitterObj.rating
            if let urlString = sitterObj.profile_image_url {
                sitterImageURL = URL(string: urlString)
            }
        }
    }

    /// Decodes a joined profile from a Supabase response.
    /// Handles both single-object `{...}` and array `[{...}]` responses.
    private static func decodeProfile(
        from c: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> ProfilePreview? {
        // Try single object first (many-to-one FK)
        if let obj = try? c.decodeIfPresent(ProfilePreview.self, forKey: key) {
            return obj
        }
        // Try array (one-to-many FK or ambiguous relationship)
        if let arr = try? c.decodeIfPresent([ProfilePreview].self, forKey: key),
           let first = arr.first {
            return first
        }
        return nil
    }

    // MARK: - Encodable

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(parentID, forKey: .parentID)
        try container.encode(sitterID, forKey: .sitterID)
        try container.encode(bookingDate, forKey: .bookingDate)
        try container.encode(startTime, forKey: .startTime)
        try container.encode(endTime, forKey: .endTime)
        try container.encode(status, forKey: .status)
        try container.encode(totalPrice, forKey: .totalPrice)
        try container.encode(kidsIDs, forKey: .kidsIDs)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encodeIfPresent(arrivalTime, forKey: .arrivalTime)
        try container.encodeIfPresent(finishTime, forKey: .finishTime)
        try container.encodeIfPresent(expectedArrivalTime, forKey: .expectedArrivalTime)
        try container.encodeIfPresent(cancellationReason, forKey: .cancellationReason)
        try container.encodeIfPresent(endRequestedAt, forKey: .endRequestedAt)
        try container.encodeIfPresent(endRequestStatus, forKey: .endRequestStatus)
        try container.encodeIfPresent(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(updatedAt, forKey: .updatedAt)

        // We do not encode 'parent' or 'sitter' nested objects
    }

    // MARK: - Hashable

    static func == (lhs: Booking, rhs: Booking) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    // MARK: - Convenience

    /// Whether there's a pending end request from the parent.
    var hasActiveEndRequest: Bool { endRequestStatus == "pending" }

    /// Parsed booking date as Foundation Date.
    var date: Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "he_IL")
        return f.date(from: bookingDate)
    }

    /// Hebrew formatted date, e.g. "יום שני, 15 בינואר"
    var formattedDate: String {
        guard let d = date else { return bookingDate }
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateFormat = "EEEE, d בMMMM"
        return f.string(from: d)
    }

    /// Time range display, e.g. "09:00 - 14:00"
    var timeRange: String {
        "\(startTime) - \(endTime)"
    }

    /// Duration in hours.
    var durationHours: Double? {
        guard let s = parseTime(startTime), let e = parseTime(endTime) else { return nil }
        let diff = e.timeIntervalSince(s)
        return diff > 0 ? diff / 3600 : nil
    }

    /// Price display.
    var priceDisplay: String {
        "₪\(Int(totalPrice))"
    }

    /// City display name for the parent.
    var parentCityDisplay: String? {
        guard let parentCity else { return nil }
        return CityGeocoder.hebrewName(for: parentCity)
    }

    /// City display name for the sitter.
    var sitterCityDisplay: String? {
        guard let sitterCity else { return nil }
        return CityGeocoder.hebrewName(for: sitterCity)
    }

    private func parseTime(_ time: String) -> Date? {
        let trimmed = String(time.prefix(5)) // "HH:mm:ss" → "HH:mm"
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.date(from: trimmed)
    }
}

// MARK: - Booking Status

enum BookingStatus: String, Codable, Sendable, CaseIterable {
    case pending
    case confirmed
    case inProgress = "in_progress"
    case cancelled
    case expired

    var displayName: String {
        switch self {
        case .pending:    "ממתין לאישור"
        case .confirmed:  "מאושר"
        case .inProgress: "בביצוע"
        case .cancelled:  "בוטל"
        case .expired:    "פג תוקף"
        }
    }

    var systemImage: String {
        switch self {
        case .pending:    "clock"
        case .confirmed:  "checkmark.circle.fill"
        case .inProgress: "figure.walk"
        case .cancelled:  "xmark.circle.fill"
        case .expired:    "exclamationmark.triangle"
        }
    }

    var tintColor: String {
        switch self {
        case .pending:    "fsWarning"
        case .confirmed:  "fsSuccess"
        case .inProgress: "fsTint"
        case .cancelled:  "fsDestructive"
        case .expired:    "fsTertiaryLabel"
        }
    }

    /// Whether this status represents an active/ongoing shift.
    var isActiveShift: Bool {
        self == .inProgress || self == .confirmed
    }
}

// MARK: - BookingInsert (for creating new bookings)

struct BookingInsert: Codable, Sendable {
    let parentID: String
    let sitterID: String
    let bookingDate: String
    let startTime: String
    let endTime: String
    let totalPrice: Double
    let kidsIDs: [String]
    var notes: String?
    var status: String = "pending"

    enum CodingKeys: String, CodingKey {
        case parentID = "parent_id"
        case sitterID = "sitter_id"
        case bookingDate = "booking_date"
        case startTime = "start_time"
        case endTime = "end_time"
        case totalPrice = "total_price"
        case kidsIDs = "kids_ids"
        case notes
        case status
    }
}

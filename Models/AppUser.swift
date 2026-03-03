// AppUser.swift
// Findsiter
//
// Unified domain model that maps to BOTH the `parents` and `sitters`
// tables in the Roshaket Supabase DB. Fields that only exist on one
// table are optional. Uses a custom decoder so that ANY missing or
// null column is handled gracefully (no crash, no silent empty array).

import Foundation

/// Represents an authenticated Findsiter user — parent or sitter.
struct AppUser: Codable, Identifiable, Sendable, Equatable {
    let id: String
    var authUserID: String?
    var name: String
    var email: String?
    var phone: String?
    var profileImageURL: URL?
    var gender: String?
    var city: String?
    var address: String?
    var latitude: Double?
    var longitude: Double?
    var termsAccepted: Bool?

    // MARK: - Sitter-only fields

    var birthdate: String?
    var experience: String?
    var minPrice: Double?
    var maxPrice: Double?
    var skills: [String]?
    var bio: String?
    var availability: [String: Bool]?
    var availabilityHours: [String: [String]]?
    var idVerified: Bool?
    var subscriptionActive: Bool?
    var subscriptionType: String?
    var subscriptionStartDate: String?
    var subscriptionEndDate: String?
    var subscriptionCancelled: Bool?
    var subscriptionCancellationReason: String?
    var subscriptionCancelledAt: String?
    var premiumOverrideUntil: String?

    var weekendPremiumEnabled: Bool?
    var weekendPremiumPercent: Double?

    var rating: Double?
    var reviewCount: Int?
    var likes: Int?

    var createdAt: String?
    var updatedAt: String?

    // MARK: - Runtime (not from DB)

    /// Set by the app after login; not decoded from DB.
    var role: UserRole = .parent

    enum CodingKeys: String, CodingKey {
        case id
        case authUserID = "auth_user_id"
        case name
        case email
        case phone
        case profileImageURL = "profile_image_url"
        case gender
        case city
        case address
        case latitude
        case longitude
        case termsAccepted = "terms_accepted"
        case birthdate
        case experience
        case minPrice = "min_price"
        case maxPrice = "max_price"
        case skills
        case bio
        case availability
        case availabilityHours = "availability_hours"
        case weekendPremiumEnabled = "weekend_premium_enabled"
        case weekendPremiumPercent = "weekend_premium_percent"
        case idVerified = "id_verified"
        case subscriptionActive = "subscription_active"
        case subscriptionType = "subscription_type"
        case subscriptionStartDate = "subscription_start_date"
        case subscriptionEndDate = "subscription_end_date"
        case subscriptionCancelled = "subscription_cancelled"
        case subscriptionCancellationReason = "subscription_cancellation_reason"
        case subscriptionCancelledAt = "subscription_cancelled_at"
        case premiumOverrideUntil = "premium_override_until"
        case rating
        case reviewCount = "review_count"
        case likes
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    // MARK: - Custom Decoder (graceful handling of missing/null columns)

    /// DB may return availability as JSON object or as JSON string; accept both.
    private static func decodeAvailability(_ c: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) throws -> [String: Bool]? {
        do {
            if let dict = try c.decodeIfPresent([String: Bool].self, forKey: key) { return dict }
        } catch {
            if let raw = try? c.decode(String.self, forKey: key),
               let data = raw.data(using: .utf8),
               let dict = try? JSONDecoder().decode([String: Bool].self, from: data) {
                return dict
            }
            return nil
        }
        return nil
    }

    /// DB may return availability_hours as JSON object or as JSON string; accept both.
    private static func decodeAvailabilityHours(_ c: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) throws -> [String: [String]]? {
        do {
            if let dict = try c.decodeIfPresent([String: [String]].self, forKey: key) { return dict }
        } catch {
            if let raw = try? c.decode(String.self, forKey: key),
               let data = raw.data(using: .utf8),
               let dict = try? JSONDecoder().decode([String: [String]].self, from: data) {
                return dict
            }
            return nil
        }
        return nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        id = try c.decode(String.self, forKey: .id)
        authUserID = try c.decodeIfPresent(String.self, forKey: .authUserID)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        email = try c.decodeIfPresent(String.self, forKey: .email)
        phone = try c.decodeIfPresent(String.self, forKey: .phone)
        profileImageURL = try c.decodeIfPresent(URL.self, forKey: .profileImageURL)
        gender = try c.decodeIfPresent(String.self, forKey: .gender)
        city = try c.decodeIfPresent(String.self, forKey: .city)
        address = try c.decodeIfPresent(String.self, forKey: .address)
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
        termsAccepted = try c.decodeIfPresent(Bool.self, forKey: .termsAccepted)
        birthdate = try c.decodeIfPresent(String.self, forKey: .birthdate)
        experience = try c.decodeIfPresent(String.self, forKey: .experience)
        minPrice = try c.decodeIfPresent(Double.self, forKey: .minPrice)
        maxPrice = try c.decodeIfPresent(Double.self, forKey: .maxPrice)
        skills = try c.decodeIfPresent([String].self, forKey: .skills)
        bio = try c.decodeIfPresent(String.self, forKey: .bio)
        availability = try Self.decodeAvailability(c, forKey: .availability)
        availabilityHours = try Self.decodeAvailabilityHours(c, forKey: .availabilityHours)
        weekendPremiumEnabled = try c.decodeIfPresent(Bool.self, forKey: .weekendPremiumEnabled)
        weekendPremiumPercent = try c.decodeIfPresent(Double.self, forKey: .weekendPremiumPercent)
        idVerified = try c.decodeIfPresent(Bool.self, forKey: .idVerified)
        subscriptionActive = try c.decodeIfPresent(Bool.self, forKey: .subscriptionActive)
        subscriptionType = try c.decodeIfPresent(String.self, forKey: .subscriptionType)
        subscriptionStartDate = try c.decodeIfPresent(String.self, forKey: .subscriptionStartDate)
        subscriptionEndDate = try c.decodeIfPresent(String.self, forKey: .subscriptionEndDate)
        subscriptionCancelled = try c.decodeIfPresent(Bool.self, forKey: .subscriptionCancelled)
        subscriptionCancellationReason = try c.decodeIfPresent(String.self, forKey: .subscriptionCancellationReason)
        subscriptionCancelledAt = try c.decodeIfPresent(String.self, forKey: .subscriptionCancelledAt)
        premiumOverrideUntil = try c.decodeIfPresent(String.self, forKey: .premiumOverrideUntil)
        // rating may arrive as Double, Int, or String from different DB setups
        if let d = try? c.decodeIfPresent(Double.self, forKey: .rating) {
            rating = (d > 0) ? d : nil
        } else if let i = try? c.decodeIfPresent(Int.self, forKey: .rating) {
            rating = (i > 0) ? Double(i) : nil
        } else if let s = try? c.decodeIfPresent(String.self, forKey: .rating),
                  let d = Double(s), d > 0 {
            rating = d
        } else {
            rating = nil
        }
        // review_count may also arrive as String
        if let i = try? c.decodeIfPresent(Int.self, forKey: .reviewCount) {
            reviewCount = i
        } else if let s = try? c.decodeIfPresent(String.self, forKey: .reviewCount),
                  let i = Int(s) {
            reviewCount = i
        } else {
            reviewCount = nil
        }
        likes = try? c.decodeIfPresent(Int.self, forKey: .likes)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
        // role is runtime-only
        role = .parent
    }

    /// Memberwise init for previews / unit tests.
    init(
        id: String,
        name: String,
        email: String? = nil,
        phone: String? = nil,
        termsAccepted: Bool? = true
    ) {
        self.id = id
        self.name = name
        self.email = email
        self.phone = phone
        self.termsAccepted = termsAccepted
    }

    // MARK: - Premium Override

    /// Returns `true` when the sitter has been granted a manual premium override
    /// (from the Supabase dashboard) that has not yet expired.
    var hasPremiumOverride: Bool {
        guard let date = parsedPremiumOverrideUntil else { return false }
        return date > Date()
    }

    // MARK: - Subscription Date Helpers

    /// Parses an ISO 8601 string (with or without fractional seconds) into a Date.
    private static func parseISO8601(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = f.date(from: raw) { return date }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: raw)
    }

    /// Parsed subscription end/renewal date.
    var parsedSubscriptionEndDate: Date? {
        Self.parseISO8601(subscriptionEndDate)
    }

    /// Parsed subscription start date.
    var parsedSubscriptionStartDate: Date? {
        Self.parseISO8601(subscriptionStartDate)
    }

    /// Parsed premium override expiration date.
    var parsedPremiumOverrideUntil: Date? {
        Self.parseISO8601(premiumOverrideUntil)
    }

    /// Parsed subscription cancellation date.
    var parsedSubscriptionCancelledAt: Date? {
        Self.parseISO8601(subscriptionCancelledAt)
    }

    /// Localized plan name based on `subscriptionType`.
    var subscriptionPlanName: String? {
        switch subscriptionType {
        case "monthly": return "חודשי"
        case "yearly":  return "שנתי"
        default:        return subscriptionType
        }
    }

    // MARK: - Convenience

    /// Hebrew display name for the city (converts English slugs from DB).
    var cityDisplayName: String? {
        guard let city, !city.isEmpty else { return nil }
        return CityGeocoder.hebrewName(for: city)
    }

    /// Price range display string (sitters only).
    var priceRangeDisplay: String? {
        guard let min = minPrice, let max = maxPrice else { return nil }
        return "\u{20AA}\(Int(min))\u{2013}\(Int(max))"
    }

    /// Human-readable experience (sitters only).
    var experienceDisplay: String? {
        guard let exp = experience else { return nil }
        switch exp {
        case "<1": return "פחות משנה"
        case "1-2": return "1-2 שנים"
        case "3-5": return "3-5 שנים"
        case "5+": return "5+ שנים"
        default: return exp
        }
    }

    /// Helper for immediate availability bubble on map.
    var immediateAvailabilityText: String? {
        guard let availability = availability, !availability.isEmpty else { return nil }
        // Check if any slot is true
        let hasAvailable = availability.values.contains(true)
        return hasAvailable ? "זמינה עכשיו" : nil
    }

    // MARK: - Weekend Premium Logic

    /// Returns true if the given date falls on an Israeli weekend:
    /// Friday from 16:00 onwards, or any time on Saturday.
    func isIsraeliWeekend(_ date: Date) -> Bool {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: date) // 1=Sun...7=Sat
        if weekday == 7 { return true } // Saturday — all day
        if weekday == 6 { // Friday — from 16:00
            let hour = cal.component(.hour, from: date)
            return hour >= 16
        }
        return false
    }

    /// Returns true if a booking date string ("yyyy-MM-dd") falls on the Israeli weekend.
    /// Uses 16:00 Friday threshold — dates on Friday are considered weekend, Saturday always.
    func isIsraeliWeekendDate(_ dateStr: String) -> Bool {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: dateStr) else { return false }
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: date) // 1=Sun...7=Sat
        return weekday == 7 || weekday == 6 // Friday or Saturday
    }

    /// Returns the weekend multiplier for a given date.
    /// 1.0 for regular days, 1.0 + (percent/100) for weekends (e.g. 1.2 for 20%).
    func weekendMultiplier(for dateStr: String) -> Double {
        guard weekendPremiumEnabled == true,
              isIsraeliWeekendDate(dateStr) else { return 1.0 }
        let percent = weekendPremiumPercent ?? 20
        return 1.0 + (percent / 100.0)
    }

    // MARK: - Availability Logic

    func isAvailable(on date: Date) -> Bool {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: date)
        let dayKeys = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        let dayKey = dayKeys[weekday - 1]
        let slotKeys = ["morning", "afternoon", "evening", "night"]

        // 1. Check general keys (e.g. "sunday_morning": true)
        for slot in slotKeys {
            let key = "\(dayKey)_\(slot)"
            if availability?[key] == true { return true }
        }

        // 2. Check general hours
        if let hours = availabilityHours?[dayKey], !hours.isEmpty {
            return true
        }

        // 3. Check if the PREVIOUS day's night slot spans into this day (00:00-05:00)
        let previousWeekday = weekday == 1 ? 7 : weekday - 1
        let prevDayKey = dayKeys[previousWeekday - 1]
        if availability?["\(prevDayKey)_night"] == true {
            // The previous day's night slot includes hours on this calendar day
            return true
        }

        return false
    }

    func availableHours(on date: Date) -> [String] {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: date)
        let dayKeys = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        let dayKey = dayKeys[weekday - 1]

        var hoursSet = Set<String>()

        // Full hour ranges for each slot
        let slotKeyToHours: [String: [String]] = [
            "morning": ["06:00", "07:00", "08:00", "09:00", "10:00", "11:00"],
            "afternoon": ["12:00", "13:00", "14:00", "15:00", "16:00", "17:00"],
            "evening": ["18:00", "19:00", "20:00", "21:00"],
            "night": ["22:00", "23:00", "00:00", "01:00", "02:00", "03:00", "04:00", "05:00"]
        ]

        // Night hours in logical order for range calculations
        let nightHoursOrdered = [22, 23, 0, 1, 2, 3, 4, 5]

        // Helper: generate hours within a custom range for a slot
        func hoursInRange(slot: String, startStr: String, endStr: String) -> [String] {
            guard let startH = Int(startStr.prefix(while: { $0 != ":" })),
                  let endH = Int(endStr.prefix(while: { $0 != ":" })) else {
                return slotKeyToHours[slot] ?? []
            }
            if slot == "night" {
                // Night uses logical order: 22,23,0,1,2,3,4,5
                // endH=6 means "up to 06:00" i.e. include all up to 05:00
                let endInSequence = nightHoursOrdered + [6] // [22,23,0,1,2,3,4,5,6]
                guard let startIdx = endInSequence.firstIndex(of: startH),
                      let endIdx = endInSequence.firstIndex(of: endH),
                      endIdx > startIdx else {
                    return slotKeyToHours[slot] ?? []
                }
                // Include hours from startIdx up to (but not including) endIdx
                return endInSequence[startIdx..<endIdx].map { String(format: "%02d:00", $0) }
            } else {
                // Normal slots: startH ..< endH
                return (startH..<endH).map { String(format: "%02d:00", $0) }
            }
        }

        // 1. Check active slots — respect custom hour ranges from availabilityHours
        for (slot, defaultHours) in slotKeyToHours {
            if availability?["\(dayKey)_\(slot)"] == true {
                // Check if there's a custom hour range for this slot
                let hoursKey = "\(dayKey)_\(slot)_hours"
                if let customRange = availabilityHours?[hoursKey], customRange.count >= 2 {
                    let rangeHours = hoursInRange(slot: slot, startStr: customRange[0], endStr: customRange[1])
                    rangeHours.forEach { hoursSet.insert($0) }
                } else {
                    // No custom range — use full slot hours
                    defaultHours.forEach { hoursSet.insert($0) }
                }
            }
        }

        // 2. Check explicit hours (legacy / direct hour entries)
        if let explicitHours = availabilityHours?[dayKey] {
            explicitHours.forEach { h in
                if h.contains(":") {
                    hoursSet.insert(h)
                } else if let wideHours = slotKeyToHours[h] {
                    wideHours.forEach { hoursSet.insert($0) }
                }
            }
        }

        // 3. Also check if the PREVIOUS day's night slot covers small hours (00:00-05:00)
        //    that belong to THIS calendar day
        let previousWeekday = weekday == 1 ? 7 : weekday - 1
        let prevDayKey = dayKeys[previousWeekday - 1]
        if availability?["\(prevDayKey)_night"] == true {
            let hoursKey = "\(prevDayKey)_night_hours"
            if let customRange = availabilityHours?[hoursKey], customRange.count >= 2 {
                // Only add hours from the range that fall in 00:00-05:00 (this day's portion)
                let rangeHours = hoursInRange(slot: "night", startStr: customRange[0], endStr: customRange[1])
                for h in rangeHours {
                    if let hour = Int(h.prefix(while: { $0 != ":" })), hour < 6 {
                        hoursSet.insert(h)
                    }
                }
            } else {
                // Full night slot — add small hours
                ["00:00", "01:00", "02:00", "03:00", "04:00", "05:00"].forEach { hoursSet.insert($0) }
            }
        }

        // Sort with night-awareness: daytime hours (06-21) first in order,
        // then night hours (22, 23, 00, 01, 02, 03, 04, 05) in logical order
        return Array(hoursSet).sorted { a, b in
            func nightLinear(_ timeStr: String) -> Int {
                guard let h = Int(timeStr.prefix(while: { $0 != ":" })) else { return 0 }
                // Map hours so 06:00-21:00 stay as-is, but 00-05 become 24-29
                return h < 6 ? h + 24 : h
            }
            return nightLinear(a) < nightLinear(b)
        }
    }
}

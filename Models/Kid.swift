// Kid.swift
// Findsiter
//
// Maps to the `kids` table in the Roshaket Supabase DB.
// Each kid belongs to a parent.

import Foundation

struct Kid: Codable, Identifiable, Sendable, Hashable {
    let id: String
    let parentID: String
    var name: String
    var age: String?
    var gender: String?     // "male", "female", "prefer_not_to_say"
    var allergies: String?
    var createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case parentID = "parent_id"
        case name
        case age
        case gender
        case allergies
        case createdAt = "created_at"
    }

    // MARK: - Convenience

    /// Hebrew gender display.
    var genderDisplay: String? {
        switch gender {
        case "male":   return "בן"
        case "female": return "בת"
        default:       return nil
        }
    }

    /// Display string: "name (age)" or just "name"
    var displayName: String {
        if let age, !age.isEmpty {
            return "\(name) (\(age))"
        }
        return name
    }
}

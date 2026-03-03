// UserRole.swift
// Findsiter

import Foundation

/// שני הפרסונות הראשיות בשוק — הורה ובייביסיטר.
enum UserRole: String, Codable, Sendable, CaseIterable, Identifiable {
    case parent
    case sitter

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .parent: "הורה"
        case .sitter: "בייביסיטר"
        }
    }

    var systemImage: String {
        switch self {
        case .parent: "figure.and.child.holdinghands"
        case .sitter: "person.badge.shield.checkmark"
        }
    }

    /// The Supabase table name for this role.
    var tableName: String {
        switch self {
        case .parent: "parents"
        case .sitter: "sitters"
        }
    }
}

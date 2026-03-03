// JobListing.swift
// Findsiter

import Foundation

struct JobListing: Codable, Identifiable, Sendable {
    let id: String
    let parentID: String?
    let sitterID: String?
    let title: String
    let description: String
    let city: String?
    let address: String?
    let date: String // YYYY-MM-DD
    let startTime: String
    let endTime: String
    let status: String
    let isAvailable: Bool
    let createdAt: String
    
    enum CodingKeys: String, CodingKey {
        case id
        case parentID = "parent_id"
        case sitterID = "sitter_id"
        case title
        case description
        case city
        case address
        case date
        case startTime = "start_time"
        case endTime = "end_time"
        case status
        case isAvailable = "is_available"
        case createdAt = "created_at"
    }
}

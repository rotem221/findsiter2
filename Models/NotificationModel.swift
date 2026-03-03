// NotificationModel.swift
// Findsiter
//
// Represents a user notification.

import Foundation

struct AppNotification: Codable, Identifiable, Sendable {
    let id: UUID
    let type: NotificationType
    let title: String
    let message: String
    let createdAt: Date
    let isRead: Bool
    let status: String?
    let bookingId: UUID?
    let jobListingId: UUID?
    let relatedUserId: UUID?
    
    // UI Helpers (computed properties based on logic in Roshaket)
    
    var iconName: String {
        switch type {
        case .review: return "star.fill"
        case .booking, .bookingStatus, .bookingApproaching: return "calendar.badge.clock"
        case .message: return "message.fill"
        case .jobListing: return "briefcase.fill"
        case .newSitterNearby: return "person.badge.plus"
        case .endRequested: return "hand.raised.fill"
        case .endRequestApproved: return "checkmark.circle.fill"
        case .endRequestDeclined: return "xmark.circle.fill"
        case .subscriptionGift: return "gift.fill"
        case .system: return "bell.fill"
        }
    }

    enum NotificationType: String, Codable, Sendable {
        case review
        case booking
        case bookingStatus = "booking_status"
        case bookingApproaching = "booking_approaching"
        case message
        case jobListing = "job_listing"
        case newSitterNearby = "new_sitter_nearby"
        case endRequested = "end_requested"
        case endRequestApproved = "end_request_approved"
        case endRequestDeclined = "end_request_declined"
        case subscriptionGift = "subscription_gift"
        case system
    }
    
    enum CodingKeys: String, CodingKey {
        case id
        case type
        case title
        case message
        case createdAt = "created_at"
        case isRead = "is_read"
        case status
        case bookingId = "booking_id"
        case jobListingId = "job_listing_id"
        case relatedUserId = "related_user_id"
    }
}

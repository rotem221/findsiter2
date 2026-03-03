// NotificationRepository.swift
// Findsiter
//
// Handles fetching and updating notifications from Supabase.

import Foundation
import Supabase

protocol NotificationRepositoryProtocol: Sendable {
    func fetchNotifications(userID: String, role: UserRole) async throws -> [AppNotification]
    func markAsRead(id: UUID) async throws
    func markAllAsRead(userID: String) async throws
    func delete(id: UUID) async throws
    func fetchRelatedUserImages(ids: [UUID], userRole: UserRole) async throws -> [UUID: String]
    func createNotification(userID: String, type: String, title: String, message: String,
                            status: String?, bookingId: String?, relatedUserId: String?) async throws
}

final class NotificationRepository: NotificationRepositoryProtocol {
    private let client: SupabaseClient
    
    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }
    
    func fetchNotifications(userID: String, role: UserRole) async throws -> [AppNotification] {
        let response: [AppNotification] = try await client
            .from("notifications")
            .select()
            .eq("user_id", value: userID)
            .order("created_at", ascending: false)
            .limit(50) // Load last 50 notifications initially
            .execute()
            .value
        
        return response
    }
    
    func markAsRead(id: UUID) async throws {
        try await client
            .from("notifications")
            .update(["is_read": true])
            .eq("id", value: id)
            .execute()
    }
    
    func markAllAsRead(userID: String) async throws {
        try await client
            .from("notifications")
            .update(["is_read": true])
            .eq("user_id", value: userID)
            .eq("is_read", value: false)
            .execute()
    }
    
    func delete(id: UUID) async throws {
        try await client
            .from("notifications")
            .delete()
            .eq("id", value: id)
            .execute()
    }
    
    func createNotification(userID: String, type: String, title: String, message: String,
                            status: String?, bookingId: String?, relatedUserId: String?) async throws {
        struct NotificationInsert: Codable {
            let user_id: String
            let type: String
            let title: String
            let message: String
            let status: String?
            let booking_id: String?
            let related_user_id: String?
            let is_read: Bool
        }

        let insert = NotificationInsert(
            user_id: userID,
            type: type,
            title: title,
            message: message,
            status: status,
            booking_id: bookingId,
            related_user_id: relatedUserId,
            is_read: false
        )

        try await client
            .from("notifications")
            .insert(insert)
            .execute()
    }

    func fetchRelatedUserImages(ids: [UUID], userRole: UserRole) async throws -> [UUID: String] {
        guard !ids.isEmpty else { return [:] }
        
        // Define primary table based on role (Sitter needs Parent images, Parent needs Sitter images)
        let primaryTable = userRole == .parent ? "sitters" : "parents"
        let fallbackTable = userRole == .parent ? "parents" : "sitters"
        
        struct UserImage: Decodable {
            let id: UUID
            let profileImageURL: String?
            
            enum CodingKeys: String, CodingKey {
                case id
                case profileImageURL = "profile_image_url"
            }
        }
        
        var images: [UUID: String] = [:]
        
        // 1. Fetch from primary table
        do {
            let primaryResults: [UserImage] = try await client
                .from(primaryTable)
                .select("id, profile_image_url")
                .in("id", value: ids)
                .execute()
                .value
                
            for user in primaryResults {
                if let url = user.profileImageURL {
                    images[user.id] = url
                }
            }
        } catch {
            print("[NotificationRepository] Error fetching from \(primaryTable): \(error)")
        }
        
        // 2. Fetch missing IDs from fallback table (in case of mix, though unlikely)
        let foundIDs = Set(images.keys)
        let missingIDs = ids.filter { !foundIDs.contains($0) }
        
        if !missingIDs.isEmpty {
            do {
                let fallbackResults: [UserImage] = try await client
                    .from(fallbackTable)
                    .select("id, profile_image_url")
                    .in("id", value: missingIDs)
                    .execute()
                    .value
                    
                for user in fallbackResults {
                    if let url = user.profileImageURL {
                        images[user.id] = url
                    }
                }
            } catch {
                print("[NotificationRepository] Error fetching from \(fallbackTable): \(error)")
            }
        }
        
        return images
    }
}

// MARK: - Mock Repository

final class MockNotificationRepository: NotificationRepositoryProtocol {
    func fetchNotifications(userID: String, role: UserRole) async throws -> [AppNotification] {
        // Simulate network delay
        try? await Task.sleep(nanoseconds: 500_000_000)
        
        return [
            AppNotification(
                id: UUID(),
                type: .booking,
                title: "בקשה לתיאום חדש",
                message: "נועה כהן שלחה בקשה לתיאום ב-15/02/2026",
                createdAt: Date(),
                isRead: false,
                status: "pending",
                bookingId: UUID(),
                jobListingId: nil,
                relatedUserId: UUID()
            ),
            AppNotification(
                id: UUID(),
                type: .bookingStatus,
                title: "תיאום אושר",
                message: "התיאום שלך עם דנה לוי אושר.",
                createdAt: Date().addingTimeInterval(-3600),
                isRead: true,
                status: "confirmed",
                bookingId: UUID(),
                jobListingId: nil,
                relatedUserId: UUID()
            ),
            AppNotification(
                id: UUID(),
                type: .message,
                title: "הודעה חדשה",
                message: "היי, האם את פנויה ביום חמישי?",
                createdAt: Date().addingTimeInterval(-86400),
                isRead: false,
                status: nil,
                bookingId: nil,
                jobListingId: nil,
                relatedUserId: UUID()
            )
        ]
    }
    
    func markAsRead(id: UUID) async throws {}
    func markAllAsRead(userID: String) async throws {}
    func delete(id: UUID) async throws {}
    
    func fetchRelatedUserImages(ids: [UUID], userRole: UserRole) async throws -> [UUID: String] {
        return [:]
    }

    func createNotification(userID: String, type: String, title: String, message: String,
                            status: String?, bookingId: String?, relatedUserId: String?) async throws {}
}

// NotificationsViewModel.swift
// Findsiter
//
// Manages the list of notifications, marking as read, and deleting.
// Supports realtime updates via Supabase.

import Foundation
import Observation
import Supabase
import SwiftUI

@Observable
@MainActor
final class NotificationsViewModel {
    
    // MARK: - State
    
    private(set) var notifications: [AppNotification] = []
    private(set) var userImages: [UUID: String] = [:]
    private(set) var isLoading = true
    var errorMessage: String?
    
    // MARK: - Dependencies
    
    private let repository: NotificationRepositoryProtocol
    private var realtimeChannel: RealtimeChannelV2?
    
    init(repository: NotificationRepositoryProtocol = NotificationRepository()) {
        self.repository = repository
    }
    
    // MARK: - Loading
    
    func loadNotifications(userID: String, role: UserRole) async {
        isLoading = true
        errorMessage = nil
        
        do {
            var fetched = try await repository.fetchNotifications(userID: userID, role: role)
            // Don't show message notifications in this list (user sees those in Chats)
            notifications = fetched.filter { $0.type != .message }
            
            // Fetch related user images
            let relatedIDs = notifications.compactMap { $0.relatedUserId }
            if !relatedIDs.isEmpty {
                userImages = try await repository.fetchRelatedUserImages(ids: relatedIDs, userRole: role)
            }
            
            if realtimeChannel == nil {
                await subscribeToRealtime(userID: userID, role: role)
            }
            
        } catch {
            print("[NotificationsVM] Error loading: \(error)")
            errorMessage = error.localizedDescription
        }
        
        isLoading = false
    }
    
    func refresh(userID: String, role: UserRole) async {
        await loadNotifications(userID: userID, role: role)
    }
    
    // MARK: - Actions
    
    func markAsRead(_ notification: AppNotification) async {
        // Optimistic update
        if let index = notifications.firstIndex(where: { $0.id == notification.id }) {
            notifications[index] = AppNotification(
                id: notification.id,
                type: notification.type,
                title: notification.title,
                message: notification.message,
                createdAt: notification.createdAt,
                isRead: true,
                status: notification.status,
                bookingId: notification.bookingId,
                jobListingId: notification.jobListingId,
                relatedUserId: notification.relatedUserId
            )
        }
        
        do {
            try await repository.markAsRead(id: notification.id)
        } catch {
            print("[NotificationsVM] Error marking as read: \(error)")
        }
    }
    
    func delete(_ notification: AppNotification) async {
        // Optimistic update
        withAnimation {
            notifications.removeAll { $0.id == notification.id }
        }
        
        do {
            try await repository.delete(id: notification.id)
        } catch {
            print("[NotificationsVM] Error deleting: \(error)")
        }
    }
    
    func markAllAsRead(userID: String) async {
        // Optimistic update
        notifications = notifications.map {
            AppNotification(
                id: $0.id,
                type: $0.type,
                title: $0.title,
                message: $0.message,
                createdAt: $0.createdAt,
                isRead: true,
                status: $0.status,
                bookingId: $0.bookingId,
                jobListingId: $0.jobListingId,
                relatedUserId: $0.relatedUserId
            )
        }

        do {
            try await repository.markAllAsRead(userID: userID)
        } catch {
            print("[NotificationsVM] Error marking all as read: \(error)")
        }
    }

    func markSelectedAsRead(ids: Set<UUID>) async {
        // Optimistic update
        for i in notifications.indices {
            if ids.contains(notifications[i].id) {
                notifications[i] = AppNotification(
                    id: notifications[i].id,
                    type: notifications[i].type,
                    title: notifications[i].title,
                    message: notifications[i].message,
                    createdAt: notifications[i].createdAt,
                    isRead: true,
                    status: notifications[i].status,
                    bookingId: notifications[i].bookingId,
                    jobListingId: notifications[i].jobListingId,
                    relatedUserId: notifications[i].relatedUserId
                )
            }
        }

        // Backend updates
        for id in ids {
            do {
                try await repository.markAsRead(id: id)
            } catch {
                print("[NotificationsVM] Error marking \(id) as read: \(error)")
            }
        }
    }
    
    // MARK: - Realtime

    func subscribeToRealtime(userID: String, role: UserRole) async {
        guard realtimeChannel == nil else { return }

        let client = SupabaseClientFactory.shared
        let channel = client.realtimeV2.channel("notifications_list_\(userID)")

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "notifications",
            filter: "user_id=eq.\(userID)"
        )

        await channel.subscribe()
        self.realtimeChannel = channel

        Task { [weak self] in
            for await change in changes {
                guard let self else { return }
                await self.handleRealtimeChange(change, userID: userID, role: role)
            }
        }
    }

    private static let realtimeDecoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let str = try container.decode(String.self)
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = isoFrac.date(from: str) { return date }
            if let date = ISO8601DateFormatter().date(from: str) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Cannot decode date: \(str)")
        }
        return d
    }()

    private func handleRealtimeChange(_ change: AnyAction, userID: String, role: UserRole) async {
        let decoder = Self.realtimeDecoder

        switch change {
        case .insert(let action):
            if let newNotif = try? action.decodeRecord(as: AppNotification.self, decoder: decoder),
               newNotif.type != .message {
                if !notifications.contains(where: { $0.id == newNotif.id }) {
                    withAnimation {
                        notifications.insert(newNotif, at: 0)
                    }
                    // Fetch related user image if needed
                    if let relatedID = newNotif.relatedUserId {
                        if let images = try? await repository.fetchRelatedUserImages(ids: [relatedID], userRole: role) {
                            userImages.merge(images) { _, new in new }
                        }
                    }
                }
            }

        case .update(let action):
            if let updated = try? action.decodeRecord(as: AppNotification.self, decoder: decoder) {
                if let idx = notifications.firstIndex(where: { $0.id == updated.id }) {
                    notifications[idx] = updated
                }
            }

        case .delete(let action):
            if let deleted = try? action.decodeOldRecord(as: AppNotification.self, decoder: decoder) {
                withAnimation {
                    notifications.removeAll { $0.id == deleted.id }
                }
            }
        }
    }

    func unsubscribe() async {
        if let channel = realtimeChannel {
            await channel.unsubscribe()
            realtimeChannel = nil
        }
    }
}

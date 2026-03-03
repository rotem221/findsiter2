// BadgeManager.swift
// Findsiter
//
// Manages real-time badge counts for the main tab bar.
// Subscribes to Supabase Realtime changes on bookings, chats, notifications, and messages.
// Also triggers in-app toast notifications for new events.

import Foundation
import Observation
import Supabase

@Observable
@MainActor
final class BadgeManager {

    // MARK: - State

    var bookingBadge: Int = 0
    var messageBadge: Int = 0
    var notificationBadge: Int = 0
    var supportBadge: Int = 0

    private var channels: [RealtimeChannelV2] = []
    private var userID: String?
    private var authUserID: String?
    private var userRole: UserRole?

    /// Set by AppEntry after creation to allow toast triggering.
    var toastManager: ToastManager?

    /// The chat ID currently being viewed. When set, message toasts for this chat are suppressed.
    var activeChatID: String?

    /// Set before marking arrival so the sitter doesn't see their own arrival toast.
    var suppressedBookingID: String?

    // MARK: - Dependencies

    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    // MARK: - Public API

    func startListening(userID: String, role: UserRole, authUserID: String? = nil) async {
        // Prevent double subscription
        guard self.userID != userID || self.channels.isEmpty else { return }

        self.userID = userID
        self.authUserID = authUserID
        self.userRole = role

        // Initial fetch
        await fetchBadges()

        // Subscribe to changes
        await subscribeToBookings()
        await subscribeToChats()
        await subscribeToNotifications()
        await subscribeToMessages()
        await subscribeToSupportMessages()
    }

    func stopListening() async {
        for channel in channels {
            await channel.unsubscribe()
        }
        channels.removeAll()
        userID = nil
        authUserID = nil
        userRole = nil

        // Reset badges on logout
        bookingBadge = 0
        messageBadge = 0
        notificationBadge = 0
        supportBadge = 0
    }

    func refreshBadges() async {
        await fetchBadges()
    }

    // MARK: - Fetching

    private func fetchBadges() async {
        guard let userID, let userRole else { return }

        // Parallel fetch
        async let bookings = fetchPendingBookingsCount(userID: userID, role: userRole)
        async let messages = fetchUnreadMessagesCount(userID: userID, role: userRole)
        async let notifications = fetchUnreadNotificationsCount(userID: userID)
        async let support = fetchUnreadSupportCount(userID: authUserID ?? userID)

        let (b, m, n, s) = await (bookings, messages, notifications, support)

        self.bookingBadge = b
        self.messageBadge = m
        self.notificationBadge = n
        self.supportBadge = s
    }

    private func fetchPendingBookingsCount(userID: String, role: UserRole) async -> Int {
        let column = role == .parent ? "parent_id" : "sitter_id"

        do {
            let count = try await client
                .from("bookings")
                .select("*", head: true, count: .exact)
                .eq(column, value: userID)
                .eq("status", value: "pending")
                .execute()
                .count

            return count ?? 0
        } catch {
            print("[BadgeManager] Error fetching booking count: \(error)")
            return 0
        }
    }

    private func fetchUnreadMessagesCount(userID: String, role: UserRole) async -> Int {
        let column = role == .parent ? "parent_id" : "sitter_id"
        let unreadColumn = role == .parent ? "unread_count_parent" : "unread_count_sitter"

        do {
            struct CountRow: Decodable {
                let unread_count_parent: Int?
                let unread_count_sitter: Int?
            }

            let rows: [CountRow] = try await client
                .from("chats")
                .select("unread_count_parent, unread_count_sitter")
                .eq(column, value: userID)
                .eq("is_archived", value: false)
                .eq("is_blocked", value: false)
                .gt(unreadColumn, value: 0)
                .execute()
                .value

            let total = rows.reduce(0) { sum, row in
                let count = role == .parent ? (row.unread_count_parent ?? 0) : (row.unread_count_sitter ?? 0)
                return sum + count
            }

            return total
        } catch {
            print("[BadgeManager] Error fetching message count: \(error)")
            return 0
        }
    }

    private func fetchUnreadNotificationsCount(userID: String) async -> Int {
        do {
            let count = try await client
                .from("notifications")
                .select("*", head: true, count: .exact)
                .eq("user_id", value: userID)
                .eq("is_read", value: false)
                .execute()
                .count

            return count ?? 0
        } catch {
            print("[BadgeManager] Error fetching notification count: \(error)")
            return 0
        }
    }

    // MARK: - Name Lookup

    private func fetchUserName(id: String, table: String) async -> (String, URL?) {
        struct NameRow: Decodable {
            let name: String?
            let profile_image_url: String?
        }

        if let row: NameRow = try? await client
            .from(table)
            .select("name, profile_image_url")
            .eq("id", value: id)
            .single()
            .execute()
            .value {
            return (row.name ?? "משתמש", row.profile_image_url.flatMap { URL(string: $0) })
        }
        return ("משתמש", nil)
    }

    // MARK: - Subscriptions

    private func subscribeToBookings() async {
        guard let userID, let userRole else { return }

        let channel = client.realtimeV2.channel("badges_bookings_\(userID)")
        let column = userRole == .parent ? "parent_id" : "sitter_id"

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "bookings",
            filter: "\(column)=eq.\(userID)"
        )

        await channel.subscribe()
        channels.append(channel)

        Task {
            for await change in changes {
                self.bookingBadge = await fetchPendingBookingsCount(userID: userID, role: userRole)

                // Fire toast for booking changes
                await self.handleBookingChange(change, userRole: userRole)
            }
        }
    }

    private func subscribeToChats() async {
        guard let userID, let userRole else { return }

        let channel = client.realtimeV2.channel("badges_chats_\(userID)")
        let column = userRole == .parent ? "parent_id" : "sitter_id"

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "chats",
            filter: "\(column)=eq.\(userID)"
        )

        await channel.subscribe()
        channels.append(channel)

        Task {
            for await _ in changes {
                self.messageBadge = await fetchUnreadMessagesCount(userID: userID, role: userRole)
            }
        }
    }

    private func subscribeToNotifications() async {
        guard let userID else { return }

        let channel = client.realtimeV2.channel("badges_notifications_\(userID)")

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "notifications",
            filter: "user_id=eq.\(userID)"
        )

        await channel.subscribe()
        channels.append(channel)

        Task {
            for await change in changes {
                self.notificationBadge = await fetchUnreadNotificationsCount(userID: userID)

                // Fire toast for new notifications
                await self.handleNotificationChange(change)
            }
        }
    }

    /// Subscribes to the messages table for new incoming messages — triggers toasts.
    private func subscribeToMessages() async {
        guard let userID else { return }

        let channel = client.realtimeV2.channel("badges_messages_\(userID)")

        // Listen for all message inserts (we filter client-side by sender)
        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "messages"
        )

        await channel.subscribe()
        channels.append(channel)

        Task {
            for await change in changes {
                await self.handleMessageChange(change, currentUserID: userID)
            }
        }
    }

    // MARK: - Toast Handlers

    private func handleMessageChange(_ change: AnyAction, currentUserID: String) async {
        // Only handle inserts (new messages)
        guard case .insert(let action) = change else { return }
        guard let msg = try? action.decodeRecord(as: Message.self, decoder: JSONDecoder()) else { return }

        // Don't process our own messages
        guard msg.senderID != currentUserID else { return }

        // If the user is currently viewing this chat, skip toast and badge increment
        // (the ConversationViewModel handles marking as read in real-time)
        guard msg.chatID != activeChatID else { return }

        // Optimistically increment the message badge immediately
        self.messageBadge += 1

        // Fire toast
        if let toastManager {
            let table = msg.senderType == "parent" ? "parents" : "sitters"
            let (name, imageURL) = await fetchUserName(id: msg.senderID, table: table)

            // Determine preview text: image / voice / text
            let previewText: String
            if msg.isImageMessage {
                previewText = msg.text ?? "📷 תמונה"
            } else if msg.isVoiceMessage {
                previewText = "🎤 הודעה קולית"
            } else {
                previewText = msg.text ?? "הודעה חדשה"
            }

            toastManager.showNewMessage(
                from: name,
                text: previewText,
                imageURL: imageURL,
                chatID: msg.chatID
            )
        }

        // After a delay, re-fetch the accurate count from the DB
        if let userRole {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            self.messageBadge = await fetchUnreadMessagesCount(userID: currentUserID, role: userRole)
        }
    }

    private func handleBookingChange(_ change: AnyAction, userRole: UserRole) async {
        guard let toastManager else { return }

        // Decode booking for update events
        switch change {
        case .insert(let action):
            guard let booking = try? action.decodeRecord(as: Booking.self, decoder: JSONDecoder()) else { return }
            let counterpartID = userRole == .parent ? booking.sitterID : booking.parentID
            let table = userRole == .parent ? "sitters" : "parents"
            let (name, imageURL) = await fetchUserName(id: counterpartID, table: table)

            toastManager.showBookingUpdate(
                title: "תיאום חדש",
                message: "\(name) · \(booking.formattedDate)",
                imageURL: imageURL,
                bookingID: booking.id
            )

        case .update(let action):
            guard let booking = try? action.decodeRecord(as: Booking.self, decoder: JSONDecoder()) else { return }

            // Skip toast if this booking was suppressed (e.g. sitter marking own arrival)
            if booking.id == suppressedBookingID {
                suppressedBookingID = nil
                return
            }

            let counterpartID = userRole == .parent ? booking.sitterID : booking.parentID
            let table = userRole == .parent ? "sitters" : "parents"
            let (name, imageURL) = await fetchUserName(id: counterpartID, table: table)

            toastManager.showBookingUpdate(
                title: booking.status.displayName,
                message: "\(name) · \(booking.formattedDate)",
                imageURL: imageURL,
                bookingID: booking.id
            )

        case .delete:
            break
        }
    }

    private func handleNotificationChange(_ change: AnyAction) async {
        guard let toastManager else { return }
        guard case .insert(let action) = change else { return }

        let decoder: JSONDecoder = {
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

        guard let notif = try? action.decodeRecord(as: AppNotification.self, decoder: decoder) else { return }

        // Fetch related user image if available
        var imageURL: URL?
        if let relatedID = notif.relatedUserId, let userRole {
            let table = userRole == .parent ? "sitters" : "parents"
            (_, imageURL) = await fetchUserName(id: relatedID.uuidString, table: table)
        }

        toastManager.showNotification(
            title: notif.title,
            message: notif.message,
            imageURL: imageURL
        )
    }

    // MARK: - Support

    private func fetchUnreadSupportCount(userID: String) async -> Int {
        do {
            let repo = SupportRepository(client: client)
            return try await repo.fetchUnreadCount(userID: userID)
        } catch {
            print("[BadgeManager] Error fetching support count: \(error)")
            return 0
        }
    }

    private func subscribeToSupportMessages() async {
        guard let userID else { return }
        let supportUserID = authUserID ?? userID

        let channel = client.realtimeV2.channel("badges_support_\(supportUserID)")

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "support_messages"
        )

        await channel.subscribe()
        channels.append(channel)

        Task {
            for await change in changes {
                await self.handleSupportMessageChange(change, supportUserID: supportUserID)
            }
        }
    }

    private func handleSupportMessageChange(_ change: AnyAction, supportUserID: String) async {
        guard case .insert(let action) = change else { return }
        guard let msg = try? action.decodeRecord(as: SupportMessage.self, decoder: JSONDecoder()) else { return }

        // Only handle admin/system messages, not our own
        guard msg.senderType != "user" else { return }

        // Refresh badge using auth user ID
        self.supportBadge = await fetchUnreadSupportCount(userID: supportUserID)

        // Fire toast for agent replies
        if msg.senderType == "admin", let toastManager {
            toastManager.showSupportReply(
                agentName: msg.senderName ?? "נציג תמיכה",
                message: msg.message,
                ticketID: msg.ticketId
            )
        }
    }
}

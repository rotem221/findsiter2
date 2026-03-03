// SupportChatViewModel.swift
// Findsiter
//
// ViewModel for a single support ticket conversation.
// Manages messages, Realtime subscriptions for live chat,
// typing indicators, and toast notifications for agent replies.

import Foundation
import Observation
import Supabase

@Observable
@MainActor
final class SupportChatViewModel {

    // MARK: - State

    var ticket: SupportTicket
    var messages: [SupportMessage] = []
    var isLoading = false
    var isSending = false
    var errorMessage: String?
    var messageText = ""
    var isAgentTyping = false

    // MARK: - Dependencies

    private let repository: SupportRepositoryProtocol
    private var messagesChannel: RealtimeChannelV2?
    private var typingChannel: RealtimeChannelV2?
    private var ticketChannel: RealtimeChannelV2?
    private var userID: String?

    /// Set externally to fire toasts when an agent sends a message
    /// while the user is NOT viewing this ticket.
    var toastManager: ToastManager?

    /// Whether this chat view is currently visible.
    var isViewActive = false

    init(ticket: SupportTicket, repository: SupportRepositoryProtocol = SupportRepository()) {
        self.ticket = ticket
        self.repository = repository
    }

    // MARK: - Load Messages

    func loadMessages(userID: String) async {
        self.userID = userID
        isLoading = messages.isEmpty
        errorMessage = nil

        do {
            messages = try await repository.fetchMessages(ticketID: ticket.id)
            // Mark all as read
            try await repository.markMessagesAsRead(ticketID: ticket.id, userID: userID)
        } catch {
            print("[SupportChatVM] Error loading messages: \(error)")
            errorMessage = "לא הצלחנו לטעון את ההודעות."
        }

        isLoading = false
    }

    // MARK: - Send Message

    func sendMessage(userID: String, userName: String, userAvatar: String?) async {
        let text = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        isSending = true
        let currentText = text
        messageText = ""

        do {
            let insert = SupportMessageInsert(
                ticket_id: ticket.id,
                sender_type: "user",
                sender_id: userID,
                sender_name: userName,
                sender_avatar: userAvatar,
                message: currentText,
                is_read: false
            )

            let sent = try await repository.sendMessage(insert)
            messages.append(sent)

            // If ticket was resolved/closed, re-open it
            if ticket.ticketStatus == .resolved || ticket.ticketStatus == .closed {
                try await repository.updateTicketStatus(ticketID: ticket.id, status: TicketStatus.open.rawValue)
                // Refresh ticket
                ticket = try await repository.fetchTicket(id: ticket.id)
            }

            // Stop typing indicator
            try? await repository.setTyping(ticketID: ticket.id, userID: userID, isTyping: false)

        } catch {
            print("[SupportChatVM] Error sending message: \(error)")
            messageText = currentText // Restore text
            errorMessage = "שליחת ההודעה נכשלה."
        }

        isSending = false
    }

    // MARK: - Typing

    func updateTyping(userID: String, isTyping: Bool) {
        Task {
            try? await repository.setTyping(ticketID: ticket.id, userID: userID, isTyping: isTyping)
        }
    }

    // MARK: - Realtime Subscriptions

    func startListening(userID: String) async {
        self.userID = userID
        let client = SupabaseClientFactory.shared

        // 1. Subscribe to new messages
        let msgCh = client.realtimeV2.channel("support_msg_\(ticket.id)")
        let msgChanges = msgCh.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "support_messages",
            filter: "ticket_id=eq.\(ticket.id)"
        )
        await msgCh.subscribe()
        self.messagesChannel = msgCh

        Task { [weak self] in
            for await change in msgChanges {
                guard let self else { break }
                await self.handleMessageChange(change, currentUserID: userID)
            }
        }

        // 2. Subscribe to typing indicator
        let typCh = client.realtimeV2.channel("support_typing_\(ticket.id)")
        let typChanges = typCh.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "support_typing",
            filter: "ticket_id=eq.\(ticket.id)"
        )
        await typCh.subscribe()
        self.typingChannel = typCh

        Task { [weak self] in
            for await change in typChanges {
                guard let self else { break }
                await self.handleTypingChange(change, currentUserID: userID)
            }
        }

        // 3. Subscribe to ticket status changes
        let ticketCh = client.realtimeV2.channel("support_ticket_\(ticket.id)")
        let ticketChanges = ticketCh.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "support_tickets",
            filter: "id=eq.\(ticket.id)"
        )
        await ticketCh.subscribe()
        self.ticketChannel = ticketCh

        Task { [weak self] in
            for await _ in ticketChanges {
                guard let self else { break }
                do {
                    self.ticket = try await self.repository.fetchTicket(id: self.ticket.id)
                } catch {
                    print("[SupportChatVM] Error refreshing ticket: \(error)")
                }
            }
        }
    }

    func stopListening() async {
        if let ch = messagesChannel { await ch.unsubscribe() }
        if let ch = typingChannel { await ch.unsubscribe() }
        if let ch = ticketChannel { await ch.unsubscribe() }
        messagesChannel = nil
        typingChannel = nil
        ticketChannel = nil

        // Clear typing on exit
        if let userID {
            try? await repository.setTyping(ticketID: ticket.id, userID: userID, isTyping: false)
        }
    }

    // MARK: - Realtime Handlers

    private func handleMessageChange(_ change: AnyAction, currentUserID: String) async {
        switch change {
        case .insert(let action):
            guard let msg = try? action.decodeRecord(as: SupportMessage.self, decoder: JSONDecoder()) else { return }
            // Avoid duplicates
            guard !messages.contains(where: { $0.id == msg.id }) else { return }
            messages.append(msg)

            // If message is from admin and view is active, mark as read
            if msg.senderType == "admin" && isViewActive {
                try? await repository.markMessagesAsRead(ticketID: ticket.id, userID: currentUserID)
            }

            // Fire toast if from admin and NOT currently viewing
            if msg.senderType == "admin" && !isViewActive {
                toastManager?.showSupportReply(
                    agentName: msg.senderName ?? "נציג תמיכה",
                    message: msg.message,
                    ticketID: ticket.id
                )
            }

        case .update, .delete:
            break
        }
    }

    private func handleTypingChange(_ change: AnyAction, currentUserID: String) async {
        switch change {
        case .insert(let action):
            guard let typing = try? action.decodeRecord(as: SupportTyping.self, decoder: JSONDecoder()) else { return }
            if typing.adminId != nil && typing.userType != "user" {
                isAgentTyping = typing.isTyping
            }
        case .update(let action):
            guard let typing = try? action.decodeRecord(as: SupportTyping.self, decoder: JSONDecoder()) else { return }
            if typing.adminId != nil && typing.userType != "user" {
                isAgentTyping = typing.isTyping
            }
        case .delete:
            isAgentTyping = false
        }
    }
}

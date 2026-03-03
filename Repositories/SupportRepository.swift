// SupportRepository.swift
// Findsiter
//
// Data access layer for the support ticket system.
// Queries `support_tickets`, `support_messages`, `support_agents_online`,
// and `support_typing` tables in Supabase.

import Foundation
import Supabase

protocol SupportRepositoryProtocol: Sendable {
    func fetchTickets(userID: String) async throws -> [SupportTicket]
    func fetchTicket(id: String) async throws -> SupportTicket
    func createTicket(_ ticket: SupportTicketInsert) async throws -> SupportTicket
    func updateTicketStatus(ticketID: String, status: String) async throws
    func fetchMessages(ticketID: String) async throws -> [SupportMessage]
    func sendMessage(_ message: SupportMessageInsert) async throws -> SupportMessage
    func markMessagesAsRead(ticketID: String, userID: String) async throws
    func fetchUnreadCount(userID: String) async throws -> Int
    func fetchOnlineAgents() async throws -> [SupportAgentOnline]
    func setTyping(ticketID: String, userID: String, isTyping: Bool) async throws
}

final class SupportRepository: SupportRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    // MARK: - Tickets

    func fetchTickets(userID: String) async throws -> [SupportTicket] {
        let tickets: [SupportTicket] = try await client
            .from("support_tickets")
            .select()
            .eq("user_id", value: userID)
            .order("updated_at", ascending: false)
            .execute()
            .value
        return tickets
    }

    func fetchTicket(id: String) async throws -> SupportTicket {
        let ticket: SupportTicket = try await client
            .from("support_tickets")
            .select()
            .eq("id", value: id)
            .single()
            .execute()
            .value
        return ticket
    }

    func createTicket(_ ticket: SupportTicketInsert) async throws -> SupportTicket {
        let created: SupportTicket = try await client
            .from("support_tickets")
            .insert(ticket)
            .select()
            .single()
            .execute()
            .value
        return created
    }

    func updateTicketStatus(ticketID: String, status: String) async throws {
        struct StatusUpdate: Encodable {
            let status: String
            let updated_at: String
        }
        try await client
            .from("support_tickets")
            .update(StatusUpdate(
                status: status,
                updated_at: ISO8601DateFormatter().string(from: Date())
            ))
            .eq("id", value: ticketID)
            .execute()
    }

    // MARK: - Messages

    func fetchMessages(ticketID: String) async throws -> [SupportMessage] {
        let messages: [SupportMessage] = try await client
            .from("support_messages")
            .select()
            .eq("ticket_id", value: ticketID)
            .order("created_at", ascending: true)
            .execute()
            .value
        return messages
    }

    func sendMessage(_ message: SupportMessageInsert) async throws -> SupportMessage {
        let sent: SupportMessage = try await client
            .from("support_messages")
            .insert(message)
            .select()
            .single()
            .execute()
            .value
        return sent
    }

    func markMessagesAsRead(ticketID: String, userID: String) async throws {
        struct ReadUpdate: Encodable {
            let is_read: Bool
            let read_at: String
        }
        try await client
            .from("support_messages")
            .update(ReadUpdate(
                is_read: true,
                read_at: ISO8601DateFormatter().string(from: Date())
            ))
            .eq("ticket_id", value: ticketID)
            .neq("sender_id", value: userID)
            .eq("is_read", value: false)
            .execute()
    }

    // MARK: - Unread Count

    func fetchUnreadCount(userID: String) async throws -> Int {
        // Count unread messages across all user's tickets where sender is not the user
        let count = try await client
            .from("support_messages")
            .select("*, support_tickets!inner(user_id)", head: true, count: .exact)
            .eq("support_tickets.user_id", value: userID)
            .neq("sender_type", value: "user")
            .eq("is_read", value: false)
            .execute()
            .count
        return count ?? 0
    }

    // MARK: - Online Agents

    func fetchOnlineAgents() async throws -> [SupportAgentOnline] {
        let agents: [SupportAgentOnline] = try await client
            .from("support_agents_online")
            .select()
            .eq("is_online", value: true)
            .execute()
            .value
        return agents
    }

    // MARK: - Typing

    func setTyping(ticketID: String, userID: String, isTyping: Bool) async throws {
        struct TypingUpsert: Encodable {
            let ticket_id: String
            let user_type: String
            let user_id: String
            let is_typing: Bool
            let updated_at: String
        }
        try await client
            .from("support_typing")
            .upsert(TypingUpsert(
                ticket_id: ticketID,
                user_type: "user",
                user_id: userID,
                is_typing: isTyping,
                updated_at: ISO8601DateFormatter().string(from: Date())
            ))
            .execute()
    }
}

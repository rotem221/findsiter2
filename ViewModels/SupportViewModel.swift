// SupportViewModel.swift
// Findsiter
//
// ViewModel for the Support Center — manages ticket list,
// creation, and Supabase Realtime subscriptions for live updates.

import Foundation
import Observation
import Supabase

@Observable
@MainActor
final class SupportViewModel {

    // MARK: - State

    var tickets: [SupportTicket] = []
    var isLoading = false
    var errorMessage: String?
    var selectedTicket: SupportTicket?
    var showNewTicketSheet = false

    // New ticket form
    var newSubject = ""
    var newCategory: TicketCategory = .general
    var newMessage = ""
    var isCreatingTicket = false
    var showTicketCreatedSuccess = false

    // MARK: - Dependencies

    private let repository: SupportRepositoryProtocol
    private var channel: RealtimeChannelV2?
    private var userID: String?

    init(repository: SupportRepositoryProtocol = SupportRepository()) {
        self.repository = repository
    }

    // MARK: - Load Tickets

    func loadTickets(userID: String) async {
        self.userID = userID
        isLoading = tickets.isEmpty
        errorMessage = nil

        do {
            tickets = try await repository.fetchTickets(userID: userID)
        } catch {
            print("[SupportVM] Error loading tickets: \(error)")
            errorMessage = "לא הצלחנו לטעון את הפניות."
        }

        isLoading = false
    }

    // MARK: - Create Ticket

    func createTicket(
        userID: String,
        userType: String,
        userName: String,
        userAvatar: String?
    ) async {
        guard !newSubject.trimmingCharacters(in: .whitespaces).isEmpty,
              !newMessage.trimmingCharacters(in: .whitespaces).isEmpty else { return }

        isCreatingTicket = true

        do {
            // Determine priority based on category
            let priority: String
            switch newCategory {
            case .safety: priority = TicketPriority.high.rawValue
            case .billing: priority = TicketPriority.medium.rawValue
            default: priority = TicketPriority.low.rawValue
            }

            // 1. Create the ticket
            let insert = SupportTicketInsert(
                subject: newSubject.trimmingCharacters(in: .whitespaces),
                status: TicketStatus.open.rawValue,
                user_id: userID,
                user_type: userType,
                category: newCategory.rawValue,
                priority: priority,
                source: "app"
            )

            let ticket = try await repository.createTicket(insert)

            // 2. Send the initial message
            let messageInsert = SupportMessageInsert(
                ticket_id: ticket.id,
                sender_type: "user",
                sender_id: userID,
                sender_name: userName,
                sender_avatar: userAvatar,
                message: newMessage.trimmingCharacters(in: .whitespaces),
                is_read: false
            )
            _ = try await repository.sendMessage(messageInsert)

            // 3. Check if agents are online and add system message
            let agents = try await repository.fetchOnlineAgents()
            let systemMessage: String
            if agents.isEmpty {
                systemMessage = "תודה על פנייתך! כרגע אין נציגים זמינים. נחזור אליך בהקדם האפשרי."
            } else {
                systemMessage = "תודה על פנייתך! נציג תמיכה יטפל בפנייתך בקרוב."
            }

            let systemInsert = SupportMessageInsert(
                ticket_id: ticket.id,
                sender_type: "system",
                sender_id: nil,
                sender_name: "מערכת",
                sender_avatar: nil,
                message: systemMessage,
                is_read: true
            )
            _ = try await repository.sendMessage(systemInsert)

            // 4. Reset form & refresh
            newSubject = ""
            newMessage = ""
            newCategory = .general
            showNewTicketSheet = false
            showTicketCreatedSuccess = true

            // Refresh list and auto-open the new ticket
            await loadTickets(userID: userID)
            selectedTicket = tickets.first { $0.id == ticket.id }

        } catch {
            print("[SupportVM] Error creating ticket: \(error)")
            errorMessage = "יצירת הפנייה נכשלה. נסה שוב."
        }

        isCreatingTicket = false
    }

    // MARK: - Realtime

    func startListening(userID: String) async {
        self.userID = userID
        let client = SupabaseClientFactory.shared
        let ch = client.realtimeV2.channel("support_tickets_\(userID)")

        let changes = ch.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "support_tickets",
            filter: "user_id=eq.\(userID)"
        )

        await ch.subscribe()
        self.channel = ch

        Task { [weak self] in
            for await _ in changes {
                guard let self, let userID = self.userID else { break }
                await self.loadTickets(userID: userID)
            }
        }
    }

    func stopListening() async {
        if let channel {
            await channel.unsubscribe()
        }
        channel = nil
    }

    // MARK: - Unread

    var totalUnread: Int {
        // Simple count based on tickets with recent updates
        tickets.filter { ticket in
            ticket.ticketStatus == .inProgress || ticket.ticketStatus == .resolved
        }.count
    }
}

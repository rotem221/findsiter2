// ChatsViewModel.swift
// Findsiter
//
// Drives the ChatsListView — loads user's chats, handles search,
// archive, and manages unread counts.

import Foundation
import Observation
import Supabase

@Observable
@MainActor
final class ChatsViewModel {

    enum ChatsFilter: String, CaseIterable {
        case active = "הודעות"
        case archived = "ארכיון"
        case blocked = "חסומים"
    }

    // MARK: - State

    private(set) var chats: [Chat] = []
    private(set) var isLoading = false
    var errorMessage: String?
    var searchText = ""
    var filteringMode: ChatsFilter = .active

    var selectedChat: Chat?

    // MARK: - Filtered

    var filteredChats: [Chat] {
        guard !searchText.isEmpty else { return chats }
        let query = searchText
        return chats.filter { chat in
            chat.counterpartName(for: userRole)
                .localizedCaseInsensitiveContains(query)
            || (chat.lastMessageText ?? "")
                .localizedCaseInsensitiveContains(query)
        }
    }

    var totalUnread: Int {
        chats.reduce(0) { $0 + $1.unreadCount(for: userRole) }
    }

    // MARK: - Dependencies

    private let repository: ChatRepositoryProtocol
    private var userID: String?
    private var userRole: UserRole = .parent

    init(repository: ChatRepositoryProtocol = ChatRepository()) {
        self.repository = repository
    }

    // MARK: - Loading

    func loadChats(userID: String, role: UserRole) async {
        self.userID = userID
        self.userRole = role
        isLoading = true
        errorMessage = nil

        do {
            chats = try await repository.fetchChats(
                userID: userID,
                userRole: role,
                isArchived: filteringMode == .archived,
                isBlocked: filteringMode == .blocked
            )
            
            if realtimeChannel == nil {
                await subscribeToRealtime()
            }
        } catch {
            errorMessage = "טעינת השיחות נכשלה. (\(error.localizedDescription))"
            print("[ChatsVM] Error: \(error)")
        }

        isLoading = false
    }

    func refresh() async {
        guard let userID else { return }
        await loadChats(userID: userID, role: userRole)
    }

    // MARK: - Actions

    func archiveChat(_ chat: Chat) async {
        do {
            try await repository.archiveChat(chatID: chat.id)
            if filteringMode != .archived {
                chats.removeAll { $0.id == chat.id }
            }
        } catch {
            errorMessage = "ארכוב השיחה נכשל."
        }
    }

    func unarchiveChat(_ chat: Chat) async {
        do {
            try await repository.unarchiveChat(chatID: chat.id)
            if filteringMode == .archived {
                chats.removeAll { $0.id == chat.id }
            }
        } catch {
            errorMessage = "ביטול הארכוב נכשל."
        }
    }

    func blockChat(_ chat: Chat) async {
        guard let userID else { return }
        do {
            try await repository.blockChat(chatID: chat.id, blockedBy: userID)
            chats.removeAll { $0.id == chat.id }
        } catch {
            errorMessage = "חסימת השיחה נכשלה."
        }
    }

    func deleteChat(_ chat: Chat) async {
        do {
            try await repository.deleteChat(chatID: chat.id)
            chats.removeAll { $0.id == chat.id }
        } catch {
            errorMessage = "מחיקת השיחה נכשלה."
        }
    }

    func markAsRead(_ chat: Chat) async {
        do {
            try await repository.markChatAsRead(chatID: chat.id, userRole: userRole)
            if let idx = chats.firstIndex(where: { $0.id == chat.id }) {
                if userRole == .parent {
                    chats[idx].unreadCountParent = 0
                } else {
                    chats[idx].unreadCountSitter = 0
                }
            }
        } catch {
            print("[ChatsVM] Failed to mark as read: \(error)")
        }
    }

    /// Creates or fetches an existing chat and navigates to it
    func openChat(parentID: String, sitterID: String) async -> Chat? {
        do {
            let chat = try await repository.getOrCreateChat(parentID: parentID, sitterID: sitterID)
            // Add to list if not already there
            if !chats.contains(where: { $0.id == chat.id }) {
                chats.insert(chat, at: 0)
            }
            return chat
        } catch {
            errorMessage = "לא ניתן לפתוח שיחה."
            print("[ChatsVM] Error opening chat: \(error)")
            return nil
        }
    }
    
    // MARK: - Realtime

    private var realtimeChannel: RealtimeChannelV2?

    func subscribeToRealtime() async {
        guard let userID else { return }
        guard realtimeChannel == nil else { return }

        let client = SupabaseClientFactory.shared
        let channel = client.realtimeV2.channel("chats_list_\(userID)")

        let column = userRole == .parent ? "parent_id" : "sitter_id"

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "chats",
            filter: "\(column)=eq.\(userID)"
        )

        await channel.subscribe()
        self.realtimeChannel = channel

        Task { [weak self] in
            for await change in changes {
                guard let self else { return }
                await self.handleRealtimeChange(change)
            }
        }
    }

    private func handleRealtimeChange(_ change: AnyAction) async {
        let decoder = JSONDecoder()

        switch change {
        case .insert(let action):
            // New chat appeared — decode and prepend
            if var newChat = try? action.decodeRecord(as: Chat.self, decoder: decoder) {
                if !chats.contains(where: { $0.id == newChat.id }) {
                    // Enrich names by doing a lightweight reload
                    if let userID {
                        if let enriched = try? await repository.fetchChats(
                            userID: userID, userRole: userRole,
                            isArchived: filteringMode == .archived,
                            isBlocked: filteringMode == .blocked
                        ).first(where: { $0.id == newChat.id }) {
                            newChat = enriched
                        }
                    }
                    chats.insert(newChat, at: 0)
                }
            }

        case .update(let action):
            // Chat updated (new message, unread count, etc.) — update in place
            if let updated = try? action.decodeRecord(as: Chat.self, decoder: decoder) {
                if let idx = chats.firstIndex(where: { $0.id == updated.id }) {
                    // Preserve enriched names/images from the existing chat
                    var merged = updated
                    merged.parentName = chats[idx].parentName
                    merged.parentImageURL = chats[idx].parentImageURL
                    merged.sitterName = chats[idx].sitterName
                    merged.sitterImageURL = chats[idx].sitterImageURL
                    chats[idx] = merged

                    // Re-sort: most recent message at top
                    chats.sort { ($0.lastMessageAt ?? "") > ($1.lastMessageAt ?? "") }
                }
            }

        case .delete(let action):
            if let deleted = try? action.decodeOldRecord(as: Chat.self, decoder: decoder) {
                chats.removeAll { $0.id == deleted.id }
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

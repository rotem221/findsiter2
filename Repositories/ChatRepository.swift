// ChatRepository.swift
// Findsiter
//
// Data access layer for chats and messages.
// Matches the Roshaket chatsDb and messagesDb implementations.

import Foundation
import Supabase

protocol ChatRepositoryProtocol: Sendable {
    // Chats
    func fetchChat(byID chatID: String) async throws -> Chat
    func fetchChats(userID: String, userRole: UserRole, isArchived: Bool, isBlocked: Bool) async throws -> [Chat]
    func getOrCreateChat(parentID: String, sitterID: String) async throws -> Chat
    func markChatAsRead(chatID: String, userRole: UserRole) async throws
    func archiveChat(chatID: String) async throws
    func unarchiveChat(chatID: String) async throws
    func blockChat(chatID: String, blockedBy: String) async throws
    func unblockChat(chatID: String) async throws
    func deleteChat(chatID: String) async throws

    // Messages
    func fetchMessages(chatID: String, limit: Int, offset: Int) async throws -> [Message]
    func sendMessage(_ insert: MessageInsert) async throws -> Message
    func markMessagesAsRead(chatID: String, senderID: String) async throws
    func deleteMessage(id: String) async throws
}

final class ChatRepository: ChatRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    // MARK: - Chats

    func fetchChat(byID chatID: String) async throws -> Chat {
        let chat: Chat = try await client
            .from("chats")
            .select()
            .eq("id", value: chatID)
            .single()
            .execute()
            .value
        return chat
    }

    func fetchChats(
        userID: String,
        userRole: UserRole,
        isArchived: Bool = false,
        isBlocked: Bool = false
    ) async throws -> [Chat] {
        let column = userRole == .parent ? "parent_id" : "sitter_id"

        var query = client
            .from("chats")
            .select()
            .eq(column, value: userID)

        if isArchived {
            query = query.eq("is_archived", value: true)
        } else if isBlocked {
            query = query.eq("is_blocked", value: true)
        } else {
            query = query
                .not("is_archived", operator: .eq, value: true)
                .not("is_blocked", operator: .eq, value: true)
        }

        var chats: [Chat] = try await query
            .order("last_message_at", ascending: false)
            .execute()
            .value

        // Enrich with counterpart names
        chats = await enrichChats(chats, userRole: userRole)

        return chats
    }

    func getOrCreateChat(parentID: String, sitterID: String) async throws -> Chat {
        // Check if either user is admin-blocked
        let blockRepo = BlockRepository(client: client)
        let blockedIDs = try await blockRepo.fetchBlockedUserIDs()
        if blockedIDs.contains(parentID) || blockedIDs.contains(sitterID) {
            throw ChatError.userBlocked
        }

        // Try existing
        let existing: [Chat] = try await client
            .from("chats")
            .select()
            .eq("parent_id", value: parentID)
            .eq("sitter_id", value: sitterID)
            .execute()
            .value

        if var chat = existing.first {
            chat = await enrichSingleChat(chat)
            return chat
        }

        // Create new
        let insert: [String: String] = [
            "parent_id": parentID,
            "sitter_id": sitterID
        ]

        var chat: Chat = try await client
            .from("chats")
            .insert(insert)
            .select()
            .single()
            .execute()
            .value

        chat = await enrichSingleChat(chat)
        return chat
    }

    func markChatAsRead(chatID: String, userRole: UserRole) async throws {
        struct ParentUnread: Encodable { let unread_count_parent: Int }
        struct SitterUnread: Encodable { let unread_count_sitter: Int }

        if userRole == .parent {
            _ = try await client.from("chats")
                .update(ParentUnread(unread_count_parent: 0))
                .eq("id", value: chatID).execute()
        } else {
            _ = try await client.from("chats")
                .update(SitterUnread(unread_count_sitter: 0))
                .eq("id", value: chatID).execute()
        }
    }

    func archiveChat(chatID: String) async throws {
        struct ArchiveUpdate: Encodable { let is_archived: Bool }
        _ = try await client.from("chats")
            .update(ArchiveUpdate(is_archived: true))
            .eq("id", value: chatID).execute()
    }

    func unarchiveChat(chatID: String) async throws {
        struct ArchiveUpdate: Encodable { let is_archived: Bool }
        _ = try await client.from("chats")
            .update(ArchiveUpdate(is_archived: false))
            .eq("id", value: chatID).execute()
    }

    func blockChat(chatID: String, blockedBy: String) async throws {
        struct BlockUpdate: Encodable {
            let is_blocked: Bool
            let blocked_by: String
        }
        _ = try await client.from("chats")
            .update(BlockUpdate(is_blocked: true, blocked_by: blockedBy))
            .eq("id", value: chatID).execute()
    }

    func unblockChat(chatID: String) async throws {
        struct BlockUpdate: Encodable {
            let is_blocked: Bool
            let blocked_by: String?
        }
        _ = try await client.from("chats")
            .update(BlockUpdate(is_blocked: false, blocked_by: nil))
            .eq("id", value: chatID).execute()
    }

    func deleteChat(chatID: String) async throws {
        _ = try await client.from("chats")
            .delete()
            .eq("id", value: chatID).execute()
    }

    // MARK: - Messages

    func fetchMessages(chatID: String, limit: Int = 50, offset: Int = 0) async throws -> [Message] {
        var messages: [Message] = try await client
            .from("messages")
            .select()
            .eq("chat_id", value: chatID)
            .eq("is_deleted", value: false)
            .order("created_at", ascending: true)
            .range(from: offset, to: offset + limit - 1)
            .execute()
            .value

        // Enrich with sender names
        messages = await enrichMessages(messages)
        return messages
    }

    func sendMessage(_ insert: MessageInsert) async throws -> Message {
        let message: Message = try await client
            .from("messages")
            .insert(insert)
            .select()
            .single()
            .execute()
            .value

        // Determine descriptive text for chat list preview
        let previewText: String
        if let text = insert.text, !text.isEmpty {
            previewText = text
        } else if insert.audioURI != nil {
            previewText = "🎤 הודעה קולית"
        } else if insert.fileType == "images" || insert.fileType == "image" {
            previewText = "📷 תמונה"
        } else {
            previewText = ""
        }

        // Update chat's last_message fields and unread count
        await updateChatLastMessage(
            chatID: insert.chatID,
            text: previewText,
            senderID: insert.senderID,
            senderType: insert.senderType
        )

        return message
    }

    func markMessagesAsRead(chatID: String, senderID: String) async throws {
        struct ReadUpdate: Encodable {
            let is_read: Bool
            let read_at: String
        }
        let payload = ReadUpdate(is_read: true, read_at: ISO8601DateFormatter().string(from: Date()))

        _ = try await client
            .from("messages")
            .update(payload)
            .eq("chat_id", value: chatID)
            .neq("sender_id", value: senderID)
            .eq("is_read", value: false)
            .execute()
    }

    func deleteMessage(id: String) async throws {
        struct DeleteUpdate: Encodable {
            let is_deleted: Bool
            let deleted_at: String
        }
        let payload = DeleteUpdate(is_deleted: true, deleted_at: ISO8601DateFormatter().string(from: Date()))

        _ = try await client
            .from("messages")
            .update(payload)
            .eq("id", value: id)
            .execute()
    }

    // MARK: - Helpers

    private func updateChatLastMessage(chatID: String, text: String, senderID: String, senderType: String) async {
        // Get current unread count for the receiver side
        do {
            struct CountRow: Decodable { let unread_count_parent: Int; let unread_count_sitter: Int }
            let row: CountRow = try await client
                .from("chats")
                .select("unread_count_parent, unread_count_sitter")
                .eq("id", value: chatID)
                .single()
                .execute()
                .value

            let currentCount = senderType == "parent" ? row.unread_count_sitter : row.unread_count_parent
            let now = ISO8601DateFormatter().string(from: Date())

            // Use two distinct structs to avoid sending null for the other role's unread count.
            // A nil Int? in Encodable can be sent as JSON null, which Supabase would interpret
            // as "set this field to null" — resetting the counter.
            if senderType == "parent" {
                struct UpdateForParentSender: Encodable {
                    let last_message_text: String
                    let last_message_sender_id: String
                    let last_message_at: String
                    let unread_count_sitter: Int
                }
                let update = UpdateForParentSender(
                    last_message_text: text,
                    last_message_sender_id: senderID,
                    last_message_at: now,
                    unread_count_sitter: currentCount + 1
                )
                _ = try await client.from("chats").update(update).eq("id", value: chatID).execute()
            } else {
                struct UpdateForSitterSender: Encodable {
                    let last_message_text: String
                    let last_message_sender_id: String
                    let last_message_at: String
                    let unread_count_parent: Int
                }
                let update = UpdateForSitterSender(
                    last_message_text: text,
                    last_message_sender_id: senderID,
                    last_message_at: now,
                    unread_count_parent: currentCount + 1
                )
                _ = try await client.from("chats").update(update).eq("id", value: chatID).execute()
            }
        } catch {
            print("[ChatRepository] Failed to update chat last message: \(error)")
        }
    }

    private func enrichChats(_ chats: [Chat], userRole: UserRole) async -> [Chat] {
        var result = chats

        // Collect counterpart IDs
        let counterpartIDs: [String]
        let table: String

        if userRole == .parent {
            counterpartIDs = chats.compactMap(\.sitterID)
            table = "sitters"
        } else {
            counterpartIDs = chats.compactMap(\.parentID)
            table = "parents"
        }

        guard !counterpartIDs.isEmpty else { return result }

        struct NameRow: Decodable {
            let id: String
            let name: String?
            let profile_image_url: String?
        }

        do {
            print("[ChatRepository] Enriching chats for role: \(userRole). Querying table: \(table)")
            let rows: [NameRow] = try await client
                .from(table)
                .select("id, name, profile_image_url")
                .in("id", values: counterpartIDs)
                .execute()
                .value
            
            print("[ChatRepository] Fetched \(rows.count) rows from \(table). Sought \(counterpartIDs.count) IDs.")

            let nameMap = Dictionary(rows.map { ($0.id, ($0.name ?? "—", $0.profile_image_url)) }, uniquingKeysWith: { first, _ in first })

            for i in result.indices {
                let key = userRole == .parent ? result[i].sitterID : result[i].parentID
                if let key, let (name, imgURL) = nameMap[key] {
                    if userRole == .parent {
                        result[i].sitterName = name
                        result[i].sitterImageURL = imgURL.flatMap { URL(string: $0) }
                    } else {
                        result[i].parentName = name
                        result[i].parentImageURL = imgURL.flatMap { URL(string: $0) }
                    }
                }
            }
        } catch {
            print("[ChatRepository] Failed to enrich chats: \(error)")
        }

        return result
    }

    private func enrichSingleChat(_ chat: Chat) async -> Chat {
        var result = chat

        struct NameRow: Decodable {
            let id: String
            let name: String?
            let profile_image_url: String?
        }

        // Fetch parent name
        if let parentID = chat.parentID {
            if let row: NameRow = try? await client.from("parents")
                .select("id, name, profile_image_url")
                .eq("id", value: parentID).single().execute().value {
                result.parentName = row.name ?? "—"
                result.parentImageURL = row.profile_image_url.flatMap { URL(string: $0) }
            }
        }
        // Fetch sitter name
        if let sitterID = chat.sitterID {
            if let row: NameRow = try? await client.from("sitters")
                .select("id, name, profile_image_url")
                .eq("id", value: sitterID).single().execute().value {
                result.sitterName = row.name ?? "—"
                result.sitterImageURL = row.profile_image_url.flatMap { URL(string: $0) }
            }
        }

        return result
    }

    private func enrichMessages(_ messages: [Message]) async -> [Message] {
        var result = messages

        // Collect sender IDs by type
        var parentIDs = Set<String>()
        var sitterIDs = Set<String>()

        for msg in messages {
            if msg.senderType == "parent" {
                parentIDs.insert(msg.senderID)
            } else {
                sitterIDs.insert(msg.senderID)
            }
        }

        struct NameRow: Decodable {
            let id: String
            let name: String?
            let profile_image_url: String?
        }

        var nameMap: [String: (String, URL?)] = [:]

        // Fetch parent names
        if !parentIDs.isEmpty {
            if let rows: [NameRow] = try? await client
                .from("parents")
                .select("id, name, profile_image_url")
                .in("id", values: Array(parentIDs))
                .execute()
                .value {
                for r in rows {
                    nameMap[r.id] = (r.name ?? "—", r.profile_image_url.flatMap { URL(string: $0) })
                }
            }
        }

        // Fetch sitter names
        if !sitterIDs.isEmpty {
            if let rows: [NameRow] = try? await client
                .from("sitters")
                .select("id, name, profile_image_url")
                .in("id", values: Array(sitterIDs))
                .execute()
                .value {
                for r in rows {
                    nameMap[r.id] = (r.name ?? "—", r.profile_image_url.flatMap { URL(string: $0) })
                }
            }
        }

        // Map names to messages
        for i in result.indices {
            if let (name, imgURL) = nameMap[result[i].senderID] {
                result[i].senderName = name
                result[i].senderImageURL = imgURL
            }
        }

        return result
    }
}

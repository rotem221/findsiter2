// ConversationViewModel.swift
// Findsiter
//
// Drives the ChatConversationView — loads messages, sends new ones,
// handles read receipts and pagination.

import Foundation
import Observation
import Supabase
import UIKit

@Observable
@MainActor
final class ConversationViewModel {

    // MARK: - State

    private(set) var messages: [Message] = []
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var hasMore = true
    var errorMessage: String?
    var successMessage: String?
    var messageText = ""

    private(set) var isSending = false
    private(set) var isUploading = false

    // Voice recording
    var audioRecorder = AudioRecorderManager()

    // Image attachments
    var selectedImages: [UIImage] = []
    var showImagePicker = false
    var showCamera = false

    /// How many images the user has already sent (across all chats).
    /// Loaded once when messages load; incremented after each successful send.
    private(set) var userImageCount: Int = 0

    /// Remaining image slots for this user (global 50-image cap).
    var remainingImageQuota: Int {
        max(0, ChatMediaUploader.maxImagesPerUser - userImageCount)
    }

    // Scroll position preservation
    var anchorMessageID: String?

    // Blocking state
    private(set) var isBlocked: Bool
    private(set) var blockedBy: String?

    // MARK: - Dependencies

    private let repository: ChatRepositoryProtocol
    private let reportRepository: ReportRepositoryProtocol
    private let chat: Chat
    private let userID: String
    private let authUserID: String?
    private let userRole: UserRole

    private var currentOffset = 0
    private let pageSize = 50
    private var realtimeChannel: RealtimeChannelV2?
    private var chatMetadataChannel: RealtimeChannelV2?

    init(
        chat: Chat,
        userID: String,
        authUserID: String? = nil,
        userRole: UserRole,
        repository: ChatRepositoryProtocol = ChatRepository(),
        reportRepository: ReportRepositoryProtocol = ReportRepository()
    ) {
        self.chat = chat
        self.userID = userID
        self.authUserID = authUserID
        self.userRole = userRole
        self.repository = repository
        self.reportRepository = reportRepository
        
        // Initial blocking state
        self.isBlocked = chat.isBlocked
        self.blockedBy = chat.blockedBy
    }

    deinit {
        // Cleanup is done in disappear()
    }

    // MARK: - Loading

    func loadMessages() async {
        isLoading = true
        errorMessage = nil
        currentOffset = 0

        do {
            messages = try await repository.fetchMessages(chatID: chat.id, limit: pageSize, offset: 0)
            currentOffset = messages.count
            hasMore = messages.count >= pageSize

            // Mark as read
            try? await repository.markMessagesAsRead(chatID: chat.id, senderID: userID)
            try? await repository.markChatAsRead(chatID: chat.id, userRole: userRole)

            // Load user's global image quota
            userImageCount = (try? await ChatMediaUploader.countUserImages(senderID: userID)) ?? 0
        } catch {
            errorMessage = "טעינת ההודעות נכשלה."
            print("[ConversationVM] Error: \(error)")
        }

        isLoading = false
    }

    func loadMoreMessages() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true

        // Remember the topmost message for scroll position preservation
        anchorMessageID = messages.first?.id

        do {
            let older = try await repository.fetchMessages(
                chatID: chat.id,
                limit: pageSize,
                offset: currentOffset
            )

            // Prepend, avoiding duplicates
            let existingIDs = Set(messages.map(\.id))
            let newMessages = older.filter { !existingIDs.contains($0.id) }
            messages = newMessages + messages
            messages.sort { ($0.parsedDate ?? .distantPast) < ($1.parsedDate ?? .distantPast) }
            currentOffset += older.count
            hasMore = older.count >= pageSize
        } catch {
            print("[ConversationVM] Error loading more: \(error)")
        }

        isLoadingMore = false
    }

    // MARK: - Sending

    /// Send text or text+images message.
    func sendMessage() async {
        // If images are selected, delegate to image flow (it has its own guard)
        if !selectedImages.isEmpty {
            await sendImageMessage()
            return
        }

        let text = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }

        messageText = ""

        let insert = MessageInsert(
            chatID: chat.id,
            senderID: userID,
            senderType: userRole.rawValue,
            text: text
        )

        do {
            var newMessage = try await repository.sendMessage(insert)
            newMessage.senderName = "אני"
            messages.append(newMessage)
        } catch {
            errorMessage = "שליחת ההודעה נכשלה."
            messageText = text
            print("[ConversationVM] Send error: \(error)")
        }
    }

    /// Send a voice recording message. Pass URL and duration from the caller (e.g. at tap time) so async work doesn't rely on recorder state.
    func sendVoiceMessage(fileURL: URL, duration: TimeInterval) async {
        guard !isSending else { return }
        isSending = true
        isUploading = true
        defer { isSending = false; isUploading = false }

        if audioRecorder.isPlayingPreview {
            audioRecorder.pausePreview()
        }

        do {
            // Read the audio data from the captured URL (file may be removed by cleanup after send)
            let audioData = try Data(contentsOf: fileURL)

            let publicURL = try await ChatMediaUploader.uploadVoiceData(
                audioData,
                chatID: chat.id,
                senderID: userID
            )

            // Include text for chat list preview and to match Roshaket (last_message_text)
            let insert = MessageInsert(
                chatID: chat.id,
                senderID: userID,
                senderType: userRole.rawValue,
                text: "🎤 הודעה קולית",
                audioURI: publicURL,
                audioDuration: duration
            )

            var newMessage = try await repository.sendMessage(insert)
            newMessage.senderName = "אני"
            messages.append(newMessage)

            audioRecorder.cleanup()
            HapticManager.shared.notification(.success)
        } catch {
            errorMessage = "שליחת ההודעה הקולית נכשלה."
            print("[ConversationVM] Voice send error: \(error)")
            #if DEBUG
            if let urlError = error as? URLError {
                print("[ConversationVM] URLError: \(urlError.code.rawValue) \(urlError.localizedDescription)")
            }
            #endif
        }
    }

    /// Send images — one message per image (matches web app structure).
    /// Each message stores a plain URL in `file_uri` with `file_type = "image"`.
    /// Enforces: max 20 MB per image, max 50 images total per user.
    func sendImageMessage() async {
        guard !isSending else { return }
        guard !selectedImages.isEmpty else { return }

        // Check global quota
        if remainingImageQuota < selectedImages.count {
            if remainingImageQuota == 0 {
                errorMessage = ChatMediaError.imageQuotaExceeded.localizedDescription
            } else {
                errorMessage = "ניתן לשלוח עוד \(remainingImageQuota) תמונות בלבד (מתוך 50)."
            }
            return
        }

        isSending = true
        isUploading = true
        defer { isSending = false; isUploading = false }

        let images = selectedImages
        let text = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
        selectedImages = []
        messageText = ""

        var sentCount = 0
        do {
            for (index, image) in images.enumerated() {
                // Upload single image → returns plain URL string
                let publicURL = try await ChatMediaUploader.uploadImage(
                    image,
                    chatID: chat.id,
                    senderID: userID
                )

                // Attach text only to the first image message
                let messageText: String? = (index == 0 && !text.isEmpty) ? text : nil

                let insert = MessageInsert(
                    chatID: chat.id,
                    senderID: userID,
                    senderType: userRole.rawValue,
                    text: messageText,
                    fileURI: publicURL,
                    fileType: "image"
                )

                var newMessage = try await repository.sendMessage(insert)
                newMessage.senderName = "אני"
                messages.append(newMessage)
                sentCount += 1
            }

            userImageCount += sentCount
            HapticManager.shared.notification(.success)
        } catch {
            userImageCount += sentCount
            if let mediaError = error as? ChatMediaError {
                errorMessage = mediaError.localizedDescription
            } else {
                errorMessage = "העלאת התמונות נכשלה."
            }
            // Restore unsent images
            let unsent = Array(images.dropFirst(sentCount))
            if !unsent.isEmpty {
                selectedImages = unsent
            }
            messageText = text
            print("[ConversationVM] Image send error: \(error)")
        }
    }

    // MARK: - Image Helpers

    func addSelectedImages(_ images: [UIImage]) {
        // Per-batch limit (5 per send) and global quota (50 total)
        let batchRemaining = maxImagesPerBatch - selectedImages.count
        let quotaRemaining = remainingImageQuota - selectedImages.count
        let allowed = min(batchRemaining, quotaRemaining)
        guard allowed > 0 else {
            if quotaRemaining <= 0 {
                errorMessage = ChatMediaError.imageQuotaExceeded.localizedDescription
            }
            return
        }
        let toAdd = Array(images.prefix(allowed))
        selectedImages.append(contentsOf: toAdd)
    }

    /// Maximum images per single send batch.
    private let maxImagesPerBatch = 5

    func removeSelectedImage(at index: Int) {
        guard selectedImages.indices.contains(index) else { return }
        selectedImages.remove(at: index)
    }

    /// Whether we can send (text, images, or voice)
    var canSend: Bool {
        let hasText = !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasText || !selectedImages.isEmpty
    }

    // MARK: - Real-time

    func subscribeToMessages() async {
        // Unsubscribe from any previous channel before re-subscribing
        if let existing = realtimeChannel {
            await existing.unsubscribe()
            realtimeChannel = nil
        }

        let client = SupabaseClientFactory.shared
        let channel = client.realtimeV2.channel("messages_\(chat.id)")

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "messages",
            filter: "chat_id=eq.\(chat.id)"
        )

        await channel.subscribe()
        self.realtimeChannel = channel

        for await change in changes {
            switch change {
            case .insert(let action):
                if let newMsg = try? action.decodeRecord(as: Message.self, decoder: JSONDecoder()) {
                    // Only add if not from us (we already added it optimistically)
                    if newMsg.senderID != userID && !messages.contains(where: { $0.id == newMsg.id }) {
                        messages.append(newMsg)
                        // Mark as read since we're in the conversation
                        try? await repository.markMessagesAsRead(chatID: chat.id, senderID: userID)
                        try? await repository.markChatAsRead(chatID: chat.id, userRole: userRole)
                    }
                }
            case .update(let action):
                if let updated = try? action.decodeRecord(as: Message.self, decoder: JSONDecoder()) {
                    if let idx = messages.firstIndex(where: { $0.id == updated.id }) {
                        messages[idx] = updated
                    }
                }
            case .delete(let action):
                if let oldRecord = try? action.decodeOldRecord(as: Message.self, decoder: JSONDecoder()) {
                    messages.removeAll { $0.id == oldRecord.id }
                }
            }
        }
    }

    func unsubscribe() async {
        if let channel = realtimeChannel {
            await channel.unsubscribe()
            realtimeChannel = nil
        }
        if let channel = chatMetadataChannel {
            await channel.unsubscribe()
            chatMetadataChannel = nil
        }
    }

    /// Listens for changes to the chat row itself (block/unblock by other user).
    func subscribeToChatMetadata() async {
        if let existing = chatMetadataChannel {
            await existing.unsubscribe()
            chatMetadataChannel = nil
        }

        let client = SupabaseClientFactory.shared
        let channel = client.realtimeV2.channel("chat_meta_\(chat.id)")

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "chats",
            filter: "id=eq.\(chat.id)"
        )

        await channel.subscribe()
        self.chatMetadataChannel = channel

        for await change in changes {
            if case .update = change {
                // Re-fetch the chat to get updated is_blocked / blocked_by
                if let updated = try? await repository.fetchChat(byID: chat.id) {
                    let wasBlocked = self.isBlocked && self.blockedBy != nil && self.blockedBy != userID
                    let isNowBlocked = updated.isBlocked && updated.blockedBy != nil && updated.blockedBy != userID

                    self.isBlocked = updated.isBlocked
                    self.blockedBy = updated.blockedBy

                    // If we just got blocked by the other user, show a message
                    if !wasBlocked && isNowBlocked {
                        self.errorMessage = "המשתמש חסם אותך. לא ניתן לשלוח הודעות."
                    }
                }
            }
        }
    }

    // MARK: - Message Actions

    func deleteMessage(_ message: Message) async {
        do {
            try await repository.deleteMessage(id: message.id)
            messages.removeAll { $0.id == message.id }
        } catch {
            errorMessage = "מחיקת ההודעה נכשלה."
        }
    }

    func reportUser(reason: ReportReason) async {
        isLoading = true
        errorMessage = nil
        successMessage = nil

        // Use auth UUID (not table row ID) — matches Roshaket's reporter_id = supabase.auth.getUser().id
        let reporterAuthID = authUserID ?? userID
        let reporterName = userRole == .parent ? chat.parentName : chat.sitterName
        let reportedUserName = userRole == .parent ? chat.sitterName : chat.parentName
        let reportedUserID = (userRole == .parent ? chat.sitterID : chat.parentID) ?? ""
        let reportedUserType = userRole == .parent ? "sitter" : "parent"

        let insert = ReportInsert(
            title: "דיווח על \(reportedUserType == "sitter" ? "בייביסיטר" : "הורה"): \(reason.label)",
            description: nil,
            reporter_id: reporterAuthID,
            reporter_type: userRole.rawValue,
            reporter_name: reporterName,
            reporter_email: nil,
            reported_user_id: reportedUserID,
            reported_user_type: reportedUserType,
            reported_user_name: reportedUserName,
            reported_user_email: nil,
            status: "pending",
            priority: reason.priority,
            category: reason.rawValue
        )

        do {
            try await reportRepository.submitReport(insert)
            successMessage = "הדיווח התקבל וייבדק על ידי הצוות שלנו."
        } catch {
            errorMessage = "שליחת הדיווח נכשלה. אנא נסה שוב."
            print("[ConversationVM] Report error: \(error)")
        }

        isLoading = false
    }

    func blockUser() async -> Bool {
        isLoading = true
        errorMessage = nil

        do {
            try await repository.blockChat(chatID: chat.id, blockedBy: userID)
            self.isBlocked = true
            self.blockedBy = userID

            isLoading = false
            return true
        } catch {
            errorMessage = "חסימת המשתמש נכשלה."
            print("[ConversationVM] Block error: \(error)")
            isLoading = false
            return false
        }
    }

    func unblockUser() async -> Bool {
        isLoading = true
        errorMessage = nil

        do {
            try await repository.unblockChat(chatID: chat.id)
            self.isBlocked = false
            self.blockedBy = nil

            isLoading = false
            return true
        } catch {
            errorMessage = "ביטול החסימה נכשל."
            print("[ConversationVM] Unblock error: \(error)")
            isLoading = false
            return false
        }
    }

    // MARK: - Helpers

    /// Group messages by date for section headers
    var groupedMessages: [(String, [Message])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: messages) { msg -> String in
            guard let date = msg.parsedDate else { return "" }
            if cal.isDateInToday(date) { return "היום" }
            if cal.isDateInYesterday(date) { return "אתמול" }
            let f = DateFormatter()
            f.locale = Locale(identifier: "he_IL")
            f.dateFormat = "EEEE, d בMMMM"
            return f.string(from: date)
        }
        return grouped.sorted { a, b in
            let dateA = a.value.first?.parsedDate ?? .distantPast
            let dateB = b.value.first?.parsedDate ?? .distantPast
            return dateA < dateB
        }
    }
}

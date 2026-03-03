// ChatConversationView.swift
// Findsiter
//
// Full chat conversation screen with message bubbles,
// date headers, input bar, and real-time updates.

import SwiftUI

struct ChatConversationView: View {

    let chat: Chat
    let userID: String
    let authUserID: String?
    let userRole: UserRole

    @State private var viewModel: ConversationViewModel
    @FocusState private var isInputFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(BadgeManager.self) private var badgeManager

    // Alerts
    @State private var showBlockConfirmation = false
    @State private var showReportReasonSelection = false
    @State private var showAlert = false
    @State private var alertMessage = ""

    // Full-screen image viewer
    @State private var fullScreenImageURLs: [URL] = []
    @State private var fullScreenImageIndex: Int = 0
    @State private var showFullScreenImage = false

    init(chat: Chat, userID: String, authUserID: String? = nil, userRole: UserRole) {
        self.chat = chat
        self.userID = userID
        self.authUserID = authUserID
        self.userRole = userRole
        _viewModel = State(initialValue: ConversationViewModel(
            chat: chat, userID: userID, authUserID: authUserID, userRole: userRole
        ))
    }

    var body: some View {
        VStack(spacing: 0) {
            // Messages
            messagesArea

            // Input bar or Blocked message
            if viewModel.isBlocked {
                blockedUI
            } else {
                inputBar
            }
        }
        .background(Color.fsBackground)
        .navigationTitle(chat.counterpartName(for: userRole))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .principal) {
                chatHeader
            }
            ToolbarItem(placement: .topBarTrailing) {
                optionsMenu
            }
        }
        .alert("הודעה", isPresented: $showAlert) {
            Button("אישור", role: .cancel) {
                viewModel.errorMessage = nil
            }
        } message: {
            Text(alertMessage)
        }
        .onChange(of: viewModel.errorMessage) { _, newValue in
            if let msg = newValue, !msg.isEmpty {
                alertMessage = msg
                showAlert = true
            }
        }
        .confirmationDialog("חסימת משתמש", isPresented: $showBlockConfirmation, titleVisibility: .visible) {
            Button("חסום", role: .destructive) {
                Task {
                    if await viewModel.blockUser() {
                        dismiss()
                    }
                }
            }
            Button("ביטול", role: .cancel) { }
        } message: {
            Text("האם אתה בטוח שברצונך לחסום משתמש זה? לא תוכלו לשלוח הודעות זה לזה יותר.")
        }
        .confirmationDialog("דיווח על משתמש", isPresented: $showReportReasonSelection, titleVisibility: .visible) {
            ForEach(ReportReason.allCases, id: \.self) { reason in
                Button(reason.label) {
                    Task {
                        await viewModel.reportUser(reason: reason)
                        if let msg = viewModel.successMessage {
                            alertMessage = msg
                            showAlert = true
                        }
                    }
                }
            }
            Button("ביטול", role: .cancel) { }
        } message: {
            Text("אנא בחר את הסיבה לדיווח:")
        }
        .task(id: chat.id) {
            await viewModel.loadMessages()
        }
        .task(id: chat.id) {
            await viewModel.subscribeToMessages()
        }
        .task(id: chat.id) {
            await viewModel.subscribeToChatMetadata()
        }
        .onAppear {
            // Tell BadgeManager + PushNotificationManager we're viewing this chat
            // — suppresses in-app toasts and foreground push notifications for it
            badgeManager.activeChatID = chat.id
            PushNotificationManager.shared.activeChatID = chat.id
            // Always reload fresh messages when the view appears
            // (handles the case where @State preserves a stale ViewModel)
            Task { await viewModel.loadMessages() }
        }
        .onDisappear {
            // Clear active chat so toasts and push notifications resume for this chat
            badgeManager.activeChatID = nil
            PushNotificationManager.shared.activeChatID = nil
            Task { await viewModel.unsubscribe() }
            viewModel.audioRecorder.cleanup()
        }
        .sheet(isPresented: $viewModel.showImagePicker) {
            PhotoPickerView(
                selectedImages: $viewModel.selectedImages,
                selectionLimit: min(
                    5 - viewModel.selectedImages.count,
                    viewModel.remainingImageQuota - viewModel.selectedImages.count
                )
            )
        }
        .sheet(isPresented: $viewModel.showCamera) {
            CameraPickerView(selectedImages: $viewModel.selectedImages)
        }
        .fullScreenCover(isPresented: $showFullScreenImage) {
            FullScreenImageViewer(
                imageURLs: fullScreenImageURLs,
                selectedIndex: $fullScreenImageIndex
            )
        }
    }

    // MARK: - Header

    private var chatHeader: some View {
        HStack(spacing: FSSpacing.xs) {
            // Small avatar
            ZStack {
                Circle()
                    .fill(Color.fsTertiaryFill)
                    .frame(width: 32, height: 32)

                if let url = chat.counterpartImageURL(for: userRole) {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        AvatarPlaceholder(size: 28)
                    }
                    .frame(width: 28, height: 28)
                    .clipShape(Circle())
                } else {
                    AvatarPlaceholder(size: 28)
                }
            }

            Text(chat.counterpartName(for: userRole))
                .font(.fsHeadline)
                .foregroundStyle(Color.fsLabel)
                .lineLimit(1)
        }
    }

    private var optionsMenu: some View {
        Menu {
            Button {
                showReportReasonSelection = true
            } label: {
                Label("דיווח על משתמש", systemImage: "exclamationmark.bubble")
            }

            Button(role: .destructive) {
                showBlockConfirmation = true
            } label: {
                Label("חסימת משתמש", systemImage: "hand.raised.fill")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .foregroundStyle(Color.fsTint)
        }
        .disabled(viewModel.isBlocked)
    }

    // MARK: - Blocked UI

    private var blockedUI: some View {
        VStack(spacing: FSSpacing.sm) {
            Divider()
            
            if viewModel.blockedBy == userID {
                VStack(spacing: FSSpacing.xs) {
                    Text("חסמת משתמש זה")
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsLabel)
                    
                    Text("לא תוכלו לשלוח הודעות זה לזה עד שתבטל את החסימה.")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .multilineTextAlignment(.center)
                    
                    Button {
                        Task { await viewModel.unblockUser() }
                    } label: {
                        Text("ביטול חסימה")
                            .font(.fsHeadline)
                            .foregroundStyle(.white)
                            .padding(.horizontal, FSSpacing.xl)
                            .padding(.vertical, FSSpacing.actionButtonVPadding)
                            .background(Color.fsTint, in: Capsule())
                    }
                    .padding(.top, FSSpacing.xs)
                }
                .padding(.vertical, FSSpacing.md)
            } else {
                HStack(spacing: FSSpacing.sm) {
                    Image(systemName: "hand.raised.fill")
                        .foregroundStyle(Color.fsSecondaryLabel)
                    Text("משתמש זה חסם אותך. לא ניתן לשלוח הודעות.")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }
                .padding(.vertical, FSSpacing.lg)
            }
        }
        .padding(.horizontal, FSSpacing.md)
        .background(Color.fsBackground)
    }

    // MARK: - Messages Area

    private var messagesArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: FSSpacing.xs) {
                    // Load more button
                    if viewModel.hasMore {
                        Button {
                            Task { await viewModel.loadMoreMessages() }
                        } label: {
                            if viewModel.isLoadingMore {
                                ProgressView()
                            } else {
                                Text("טען הודעות ישנות")
                                    .font(.fsCaption)
                                    .foregroundStyle(Color.fsTint)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.actionButtonVPadding)
                    }

                    // Grouped by date
                    ForEach(viewModel.groupedMessages, id: \.0) { dateLabel, msgs in
                        // Date header
                        Text(dateLabel)
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsSecondaryLabel)
                            .padding(.horizontal, FSSpacing.sm)
                            .padding(.vertical, FSSpacing.xxs)
                            .background(Color.fsTertiaryFill, in: Capsule())
                            .frame(maxWidth: .infinity)
                            .padding(.top, FSSpacing.sm)

                        // Messages
                        ForEach(msgs) { message in
                            MessageBubble(
                                message: message,
                                isMine: message.isMine(userID: userID),
                                onImageTap: { urls, index in
                                    fullScreenImageURLs = urls
                                    fullScreenImageIndex = index
                                    showFullScreenImage = true
                                }
                            )
                            .id(message.id)
                            .contextMenu {
                                if message.isMine(userID: userID) {
                                    Button(role: .destructive) {
                                        Task { await viewModel.deleteMessage(message) }
                                    } label: {
                                        Label("מחק", systemImage: "trash")
                                    }
                                }

                                if let text = message.text, !text.isEmpty {
                                    Button {
                                        UIPasteboard.general.string = text
                                    } label: {
                                        Label("העתק", systemImage: "doc.on.doc")
                                    }
                                }
                            }
                        }
                    }

                    // Anchor for auto-scroll
                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                }
                .padding(.horizontal, FSSpacing.md)
                .padding(.bottom, FSSpacing.xs)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) {
                // Only auto-scroll to bottom if we're NOT loading older messages
                if viewModel.anchorMessageID == nil {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
            }
            .onChange(of: viewModel.isLoadingMore) { wasLoading, isLoading in
                // After loading older messages, scroll back to the anchor message
                if wasLoading && !isLoading, let anchor = viewModel.anchorMessageID {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        proxy.scrollTo(anchor, anchor: .top)
                        viewModel.anchorMessageID = nil
                    }
                }
            }
            .onChange(of: isInputFocused) {
                // When keyboard appears, scroll to bottom so the latest messages are visible
                if isInputFocused {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Input Bar

    @ViewBuilder
    private var inputBar: some View {
        if viewModel.audioRecorder.isRecording || viewModel.audioRecorder.hasRecordedAudio {
            // Voice recording mode
            VoiceRecordingBar(
                recorder: viewModel.audioRecorder,
                isSending: viewModel.isSending,
                onSend: { url, duration in
                    Task { @MainActor in
                        await viewModel.sendVoiceMessage(fileURL: url, duration: duration)
                    }
                },
                onCancel: {
                    // Already handled by VoiceRecordingBar
                }
            )
        } else {
            // Normal input mode
            VStack(spacing: 0) {
                // Image preview strip (if images selected)
                if !viewModel.selectedImages.isEmpty {
                    ImagePreviewStrip(
                        images: $viewModel.selectedImages,
                        remainingQuota: viewModel.remainingImageQuota
                    )
                }

                // Upload progress indicator
                if viewModel.isUploading {
                    HStack(spacing: FSSpacing.xs) {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text("מעלה...")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, FSSpacing.xxs)
                }

                HStack(spacing: FSSpacing.xs) {
                    // Attachment menu — tap opens gallery/camera choice
                    Menu {
                        Button {
                            viewModel.showImagePicker = true
                        } label: {
                            Label("גלריה", systemImage: "photo.on.rectangle.angled")
                        }
                        Button {
                            viewModel.showCamera = true
                        } label: {
                            Label("מצלמה", systemImage: "camera.fill")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(
                                viewModel.selectedImages.count >= 5 || viewModel.remainingImageQuota <= 0
                                    ? Color.fsTertiaryLabel
                                    : Color.fsTint
                            )
                    }
                    .disabled(viewModel.selectedImages.count >= 5 || viewModel.remainingImageQuota <= 0)

                    // Mic button
                    Button {
                        viewModel.audioRecorder.startRecording()
                    } label: {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(Color.fsTint)
                            .frame(width: 28, height: 28)
                    }

                    // Text field
                    TextField("הקלד הודעה...", text: $viewModel.messageText, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(1...5)
                        .padding(.horizontal, FSSpacing.sm)
                        .padding(.vertical, FSSpacing.xs)
                        .background(
                            RoundedRectangle(cornerRadius: FSRadius.lg)
                                .fill(Color(.systemGray6))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: FSRadius.lg)
                                .stroke(Color(.systemGray4), lineWidth: 0.5)
                        )
                        .focused($isInputFocused)

                    // Send button
                    Button {
                        Task { await viewModel.sendMessage() }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(
                                viewModel.canSend
                                    ? Color.fsTint
                                    : Color.fsTertiaryLabel
                            )
                    }
                    .disabled(!viewModel.canSend || viewModel.isSending)
                }
                .padding(.horizontal, FSSpacing.sm)
                .padding(.vertical, FSSpacing.xs)
            }
            .background(Color.fsBackground)
        }
    }
}

// MARK: - Message Bubble

struct MessageBubble: View {
    let message: Message
    let isMine: Bool
    var onImageTap: (([URL], Int) -> Void)?

    /// Apple iMessage-style light gray for received bubbles — adapts to dark mode.
    private var theirsBubbleColor: Color {
        Color(.systemGray5)
    }

    var body: some View {
        HStack {
            if !isMine { Spacer(minLength: 60) }

            VStack(alignment: isMine ? .leading : .trailing, spacing: FSSpacing.xxxs) {
                // Message content
                if message.isDeleted {
                    deletedContent
                } else if message.isVoiceMessage {
                    VoiceMessageBubble(message: message, isMine: isMine)
                } else if message.isImageMessage {
                    ImageMessageBubble(
                        message: message,
                        isMine: isMine,
                        onImageTap: { urls, index in
                            onImageTap?(urls, index)
                        }
                    )
                } else if let text = message.text, !text.isEmpty {
                    textContent(text)
                }

                // Time + read status
                HStack(spacing: FSSpacing.xxxs) {
                    Text(message.formattedTime)
                        .font(.system(size: 11))

                    if isMine {
                        Image(systemName: message.isRead ? "checkmark.circle.fill" : "checkmark.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(message.isRead ? Color.fsTint : Color.fsTertiaryLabel)
                    }
                }
                .foregroundStyle(Color.fsTertiaryLabel)
            }

            if isMine { Spacer(minLength: 60) }
        }
    }

    private var deletedContent: some View {
        HStack(spacing: FSSpacing.xxs) {
            Image(systemName: "trash")
                .font(.caption2)
            Text("הודעה נמחקה")
                .font(.fsCaption)
        }
        .foregroundStyle(Color.fsTertiaryLabel)
        .italic()
        .padding(.horizontal, FSSpacing.sm)
        .padding(.vertical, FSSpacing.xs)
        .background(
            Color.fsTertiaryFill,
            in: BubbleShape(isMine: isMine)
        )
    }

    private func textContent(_ text: String) -> some View {
        Text(text)
            .font(.fsBody)
            .foregroundStyle(isMine ? .white : Color.fsLabel)
            .padding(.horizontal, FSSpacing.sm)
            .padding(.vertical, FSSpacing.actionButtonVPadding)
            .background(
                isMine ? Color.fsTint : theirsBubbleColor,
                in: BubbleShape(isMine: isMine)
            )
    }
}

// MARK: - Bubble Shape

struct BubbleShape: Shape {
    let isMine: Bool

    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = 16
        // In RTL, "mine" messages appear on the left
        let corners: UIRectCorner = isMine
            ? [.topLeft, .topRight, .bottomLeft]      // mine: sharp bottom-right
            : [.topLeft, .topRight, .bottomRight]     // theirs: sharp bottom-left
        let path = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(path.cgPath)
    }
}

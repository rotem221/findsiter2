// SupportChatView.swift
// Findsiter
//
// Live chat conversation with a support agent.
// Displays messages in a chat-style UI, supports real-time
// updates via Supabase Realtime, and includes a typing indicator.

import SwiftUI

struct SupportChatView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(ToastManager.self) private var toastManager
    @State private var viewModel: SupportChatViewModel
    @FocusState private var isInputFocused: Bool

    init(ticket: SupportTicket) {
        _viewModel = State(initialValue: SupportChatViewModel(ticket: ticket))
    }

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }

    /// support_tickets.user_id references auth.users(id).
    private var authUserID: String? {
        currentUser?.authUserID
    }

    var body: some View {
        VStack(spacing: 0) {
            // Status bar
            ticketStatusBar

            // Messages
            messagesScrollView

            // Typing indicator
            if viewModel.isAgentTyping {
                typingIndicator
            }

            // Input bar (only when ticket allows replies)
            if viewModel.ticket.ticketStatus.canReply {
                inputBar
            } else {
                closedBanner
            }
        }
        .background(Color.fsGroupedBackground)
        .navigationTitle(viewModel.ticket.subject)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if viewModel.ticket.ticketStatus.canReply {
                        Button {
                            Task { await closeTicket() }
                        } label: {
                            Label("סגור פנייה", systemImage: "xmark.circle")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(Color.fsTint)
                }
            }
        }
        .task {
            guard let user = currentUser else { return }
            let uid = authUserID ?? user.id
            viewModel.toastManager = toastManager
            viewModel.isViewActive = true
            await viewModel.loadMessages(userID: uid)
            await viewModel.startListening(userID: uid)
        }
        .onDisappear {
            viewModel.isViewActive = false
            Task { await viewModel.stopListening() }
        }
        .alert("שגיאה", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("אישור", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            if let msg = viewModel.errorMessage { Text(msg) }
        }
    }

    // MARK: - Status Bar

    private var ticketStatusBar: some View {
        HStack(spacing: FSSpacing.xs) {
            Image(systemName: viewModel.ticket.ticketStatus.icon)
                .font(.system(size: 12))
            Text(viewModel.ticket.ticketStatus.label)
                .font(.system(size: 12, weight: .medium))

            if let cat = viewModel.ticket.ticketCategory {
                Text("·")
                    .font(.system(size: 12))
                Image(systemName: cat.icon)
                    .font(.system(size: 11))
                Text(cat.label)
                    .font(.system(size: 12))
            }
        }
        .foregroundStyle(viewModel.ticket.ticketStatus.color)
        .padding(.vertical, FSSpacing.xs)
        .frame(maxWidth: .infinity)
        .background(viewModel.ticket.ticketStatus.color.opacity(0.08))
    }

    // MARK: - Messages

    private var messagesScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: FSSpacing.xs) {
                    ForEach(viewModel.messages) { message in
                        SupportMessageBubble(message: message)
                            .id(message.id)
                    }
                }
                .padding(.horizontal, FSSpacing.md)
                .padding(.vertical, FSSpacing.sm)
            }
            .onChange(of: viewModel.messages.count) {
                if let lastID = viewModel.messages.last?.id {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
            .onAppear {
                if let lastID = viewModel.messages.last?.id {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
    }

    // MARK: - Typing Indicator

    private var typingIndicator: some View {
        HStack(spacing: FSSpacing.xs) {
            Image(systemName: "person.fill")
                .font(.system(size: 10))
                .foregroundStyle(Color.fsTint)

            Text("נציג תמיכה מקליד...")
                .font(.fsCaption)
                .foregroundStyle(Color.fsSecondaryLabel)

            TypingDotsView()
        }
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Input Bar

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: FSSpacing.sm) {
            // Text field
            TextField("כתוב הודעה...", text: $viewModel.messageText, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.fsBody)
                .lineLimit(1...5)
                .padding(.horizontal, FSSpacing.sm)
                .padding(.vertical, FSSpacing.xs)
                .background(Color.fsBackground)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .focused($isInputFocused)
                .onChange(of: viewModel.messageText) { _, newValue in
                    if let uid = authUserID {
                        viewModel.updateTyping(userID: uid, isTyping: !newValue.isEmpty)
                    }
                }

            // Send button
            Button {
                guard let user = currentUser, let uid = authUserID else { return }
                Task {
                    await viewModel.sendMessage(
                        userID: uid,
                        userName: user.name,
                        userAvatar: user.profileImageURL?.absoluteString
                    )
                }
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(
                        canSend ? Color.fsTint : Color.fsTertiaryLabel
                    )
                    .rotationEffect(.degrees(180)) // RTL: flip send arrow
            }
            .disabled(!canSend)
        }
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.xs)
        .background(Color.fsGroupedBackground)
    }

    private var canSend: Bool {
        !viewModel.messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && !viewModel.isSending
    }

    // MARK: - Closed Banner

    private var closedBanner: some View {
        HStack(spacing: FSSpacing.xs) {
            Image(systemName: "lock.fill")
                .font(.system(size: 12))
            Text("הפנייה נסגרה. ניתן לפתוח פנייה חדשה.")
                .font(.fsCaption)
        }
        .foregroundStyle(Color.fsSecondaryLabel)
        .padding(.vertical, FSSpacing.sm)
        .frame(maxWidth: .infinity)
        .background(Color.fsTertiaryBackground)
    }

    // MARK: - Actions

    private func closeTicket() async {
        do {
            let repo = SupportRepository()
            try await repo.updateTicketStatus(ticketID: viewModel.ticket.id, status: TicketStatus.closed.rawValue)
            viewModel.ticket = try await repo.fetchTicket(id: viewModel.ticket.id)
        } catch {
            viewModel.errorMessage = "סגירת הפנייה נכשלה."
        }
    }
}

// MARK: - Message Bubble

struct SupportMessageBubble: View {
    let message: SupportMessage

    var body: some View {
        if message.isSystem {
            systemBubble
        } else if message.isFromUser {
            userBubble
        } else {
            agentBubble
        }
    }

    // MARK: System Message

    private var systemBubble: some View {
        HStack {
            Spacer()
            Text(message.message)
                .font(.fsCaption)
                .foregroundStyle(Color.fsSecondaryLabel)
                .multilineTextAlignment(.center)
                .padding(.horizontal, FSSpacing.md)
                .padding(.vertical, FSSpacing.xs)
                .background(Color.fsTertiaryFill)
                .clipShape(RoundedRectangle(cornerRadius: FSRadius.sm))
            Spacer()
        }
        .padding(.vertical, FSSpacing.xxs)
    }

    // MARK: User Message (right side in RTL)

    private var userBubble: some View {
        HStack(alignment: .bottom, spacing: FSSpacing.xs) {
            Spacer(minLength: 60)

            VStack(alignment: .trailing, spacing: FSSpacing.xxxs) {
                Text(message.message)
                    .font(.fsBody)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)

                Text(message.formattedTime)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(.horizontal, FSSpacing.sm)
            .padding(.vertical, FSSpacing.xs)
            .background(Color.fsTint)
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
    }

    // MARK: Agent Message (left side in RTL)

    private var agentBubble: some View {
        HStack(alignment: .bottom, spacing: FSSpacing.xs) {
            // Agent avatar
            if let url = message.senderAvatarURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    agentAvatarPlaceholder
                }
                .frame(width: 28, height: 28)
                .clipShape(Circle())
            } else {
                agentAvatarPlaceholder
            }

            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                if let name = message.senderName {
                    Text(name)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.fsTint)
                }

                Text(message.message)
                    .font(.fsBody)
                    .foregroundStyle(Color.fsLabel)
                    .multilineTextAlignment(.leading)

                Text(message.formattedTime)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.fsTertiaryLabel)
            }
            .padding(.horizontal, FSSpacing.sm)
            .padding(.vertical, FSSpacing.xs)
            .background(Color.fsSecondaryBackground)
            .clipShape(RoundedRectangle(cornerRadius: 18))

            Spacer(minLength: 60)
        }
    }

    private var agentAvatarPlaceholder: some View {
        Circle()
            .fill(Color.fsTint.opacity(0.1))
            .frame(width: 28, height: 28)
            .overlay(
                Image(systemName: "headphones")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.fsTint)
            )
    }
}

// MARK: - Typing Dots Animation

struct TypingDotsView: View {
    @State private var phase = 0

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(Color.fsTertiaryLabel)
                    .frame(width: 4, height: 4)
                    .offset(y: phase == index ? -2 : 0)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.4).repeatForever(autoreverses: true)) {
                phase = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                withAnimation(.easeInOut(duration: 0.4).repeatForever(autoreverses: true)) {
                    phase = 2
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        SupportChatView(
            ticket: SupportTicket(
                id: "preview",
                subject: "בעיה בתשלום",
                status: "open",
                userId: "user1",
                userType: "parent",
                assignedAdminId: nil,
                category: "billing",
                priority: "medium",
                source: "app",
                createdAt: ISO8601DateFormatter().string(from: Date()),
                updatedAt: nil,
                resolvedAt: nil
            )
        )
        .environment(AuthViewModel())
        .environment(ToastManager())
    }
    .environment(\.layoutDirection, .rightToLeft)
}

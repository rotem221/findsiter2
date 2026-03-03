// ChatsListView.swift
// Findsiter
//
// List of all active chats for the current user.
// Shows counterpart name, last message, time, unread badge.
// Supports search, pull-to-refresh, and swipe-to-archive.

import SwiftUI

struct ChatsListView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(BadgeManager.self) private var badgeManager
    @Binding var resetToActiveTrigger: Bool
    @State private var viewModel = ChatsViewModel()

    init(resetToActiveTrigger: Binding<Bool> = .constant(false)) {
        _resetToActiveTrigger = resetToActiveTrigger
    }

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }

    var body: some View {
        Group {
            if viewModel.isLoading && viewModel.chats.isEmpty {
                ProgressView("טוען שיחות...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.fsGroupedBackground)
            } else if let error = viewModel.errorMessage {
                errorState(message: error) {
                    viewModel.errorMessage = nil
                    if let user = currentUser {
                        Task { await viewModel.loadChats(userID: user.id, role: user.role) }
                    }
                }
            } else if viewModel.filteredChats.isEmpty {
                emptyState
            } else {
                chatsList
            }
        }
        .navigationTitle(viewModel.filteringMode.rawValue)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            if viewModel.filteringMode != .active {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        viewModel.filteringMode = .active
                    } label: {
                        Label("חזרה", systemImage: "chevron.right")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("סינון", selection: $viewModel.filteringMode) {
                        ForEach(ChatsViewModel.ChatsFilter.allCases, id: \.self) { filter in
                            Label(filter.rawValue, systemImage: icon(for: filter))
                                .tag(filter)
                        }
                    }
                } label: {
                    Image(systemName: icon(for: viewModel.filteringMode))
                        .foregroundStyle(Color.fsTint)
                }
            }
        }
        .onChange(of: resetToActiveTrigger) { _, shouldReset in
            if shouldReset {
                viewModel.filteringMode = .active
                resetToActiveTrigger = false
            }
        }
        .onChange(of: viewModel.filteringMode) {
            Task {
                if let user = currentUser {
                    await viewModel.loadChats(userID: user.id, role: user.role)
                }
            }
        }
        .searchable(text: $viewModel.searchText, prompt: "חיפוש שיחות...")
        .navigationDestination(item: $viewModel.selectedChat) { chat in
            if let user = currentUser {
                ChatConversationView(
                    chat: chat,
                    userID: user.id,
                    authUserID: user.authUserID,
                    userRole: user.role
                )
            }
        }
        .task {
            if let user = currentUser {
                await viewModel.loadChats(userID: user.id, role: user.role)
                checkAutoNavigate(authViewModel.activeChatID)
            }
        }
        .refreshable {
            await viewModel.refresh()
        }
        .onChange(of: authViewModel.activeChatID) { _, newValue in
            checkAutoNavigate(newValue)
        }
        .onChange(of: viewModel.chats) {
            checkAutoNavigate(authViewModel.activeChatID)
        }
        .onAppear {
            checkAutoNavigate(authViewModel.activeChatID)
        }
    }

    private func checkAutoNavigate(_ chatID: String?) {
        guard let chatID = chatID else { return }
        
        // If the chat is already in the list, select it
        if let chat = viewModel.chats.first(where: { $0.id == chatID }) {
            viewModel.selectedChat = chat
            authViewModel.activeChatID = nil
        } else {
            // If it's not in the list (e.g. new chat just created), 
            // the loadChats task might still be running or we might need to wait.
            // But usually getOrCreateChat adds it to the list in openChat.
        }
    }

    // MARK: - Chat List

    private var chatsList: some View {
        List {
            ForEach(viewModel.filteredChats) { chat in
                ChatRowView(
                    chat: chat,
                    userRole: currentUser?.role ?? .parent
                )
                .listRowBackground(
                    chat.unreadCount(for: currentUser?.role ?? .parent) > 0
                        ? Color.fsTint.opacity(0.05)
                        : Color.fsSecondaryBackground
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    Task {
                        await viewModel.markAsRead(chat)
                        await badgeManager.refreshBadges()
                    }
                    viewModel.selectedChat = chat
                }
                .swipeActions(edge: .leading) {
                    if viewModel.filteringMode == .archived {
                        Button {
                            HapticManager.shared.impact(.light)
                            Task { await viewModel.unarchiveChat(chat) }
                        } label: {
                            Label("ביטול ארכיון", systemImage: "archivebox.fill")
                        }
                        .tint(Color.fsTint)
                    } else {
                        Button {
                            HapticManager.shared.impact(.light)
                            Task { await viewModel.archiveChat(chat) }
                        } label: {
                            Label("ארכיון", systemImage: "archivebox")
                        }
                        .tint(Color.fsWarning)
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        Task { await viewModel.deleteChat(chat) }
                    } label: {
                        Label("מחק", systemImage: "trash")
                    }
                    .tint(Color.fsDestructive)

                    if viewModel.filteringMode != .blocked {
                        Button {
                            Task { await viewModel.blockChat(chat) }
                        } label: {
                            Label("חסום", systemImage: "nosign")
                        }
                        .tint(.gray)
                    }
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.fsGroupedBackground)
        #else
        .listStyle(.plain)
        #endif
    }

    private func icon(for filter: ChatsViewModel.ChatsFilter) -> String {
        switch filter {
        case .active: return "message"
        case .archived: return "archivebox"
        case .blocked: return "nosign"
        }
    }

    // MARK: - Error State

    private func errorState(message: String, retry: @escaping () -> Void) -> some View {
        ContentUnavailableView {
            Label("שגיאה בטעינת השיחות", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("נסה שוב", action: retry)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        ContentUnavailableView(
            viewModel.filteringMode == .active ? "אין הודעות" : 
            viewModel.filteringMode == .archived ? "אין הודעות בארכיון" : "אין חסומים",
            systemImage: viewModel.filteringMode == .active ? "message.badge" :
                         viewModel.filteringMode == .archived ? "archivebox" : "nosign",
            description: Text(
                viewModel.searchText.isEmpty
                    ? (viewModel.filteringMode == .active ? "התחל שיחה עם בייביסיטר מדף הבית." : "כאן יופיעו הודעות שביצעת להם ארכיב.")
                    : "לא נמצאו שיחות לחיפוש זה."
            )
        )
    }
}

// MARK: - Chat Row

struct ChatRowView: View {
    let chat: Chat
    let userRole: UserRole

    private var unread: Int { chat.unreadCount(for: userRole) }
    private var isUnread: Bool { unread > 0 }

    var body: some View {
        HStack(alignment: .top, spacing: FSSpacing.sm) {
            // Avatar — unread badge replaces the static message icon
            ZStack(alignment: .bottomTrailing) {
                if let url = chat.counterpartImageURL(for: userRole) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            avatarPlaceholder
                        }
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.fsSecondaryLabel.opacity(0.1), lineWidth: 1))
                } else {
                    avatarPlaceholder
                }

                if isUnread {
                    Text(unread > 99 ? "99+" : "\(unread)")
                        .font(.system(size: unread > 9 ? 9 : 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, unread > 9 ? 4 : 0)
                        .frame(minWidth: 20, minHeight: 20)
                        .background(Color.fsBadge, in: Capsule())
                        .overlay(Capsule().stroke(Color.fsSecondaryBackground, lineWidth: 2))
                        .offset(x: 2, y: 2)
                }
            }

            // Content
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    Text(chat.counterpartName(for: userRole))
                        .font(.fsBody.weight(isUnread ? .semibold : .regular))
                        .foregroundStyle(Color.fsLabel)
                        .lineLimit(1)

                    Spacer()

                    if let time = chat.formattedLastMessageTime {
                        Text(time)
                            .font(.fsCaption)
                            .foregroundStyle(
                                isUnread ? Color.fsTint : Color.fsTertiaryLabel
                            )
                    }
                }

                Text(chat.lastMessageText ?? "שיחה חדשה")
                    .font(.fsSubheadline)
                    .foregroundStyle(isUnread ? Color.fsLabel : Color.fsSecondaryLabel)
                    .fontWeight(isUnread ? .medium : .regular)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(.vertical, FSSpacing.xxs)
    }

    private var avatarPlaceholder: some View {
        AvatarPlaceholder(size: 48)
    }
}

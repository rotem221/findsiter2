// BlockedUsersView.swift
// Findsiter
//
// Displays blocked users (from chats where is_blocked = true and blocked_by = me)
// with the ability to unblock them.

import SwiftUI

struct BlockedUsersView: View {
    @Environment(AuthViewModel.self) private var authViewModel
    @State private var blockedChats: [Chat] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var currentUserID: String? {
        authViewModel.currentUser?.id
    }

    private var currentUserRole: UserRole? {
        authViewModel.currentUser?.role
    }

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if blockedChats.isEmpty {
                ContentUnavailableView(
                    "אין משתמשים חסומים",
                    systemImage: "person.slash",
                    description: Text("משתמשים שחסמת יופיעו כאן.")
                )
            } else {
                List {
                    ForEach(blockedChats) { chat in
                        BlockedChatRow(chat: chat, userRole: currentUserRole ?? .parent)
                            .swipeActions(edge: .trailing) {
                                Button("בטל חסימה") {
                                    Task { await unblockChat(chat) }
                                }
                                .tint(Color.fsTint)
                            }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("משתמשים חסומים")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadBlockedChats()
        }
        .alert("שגיאה", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("אישור", role: .cancel) { errorMessage = nil }
        } message: {
            if let msg = errorMessage { Text(msg) }
        }
    }

    // MARK: - Data

    @MainActor
    private func loadBlockedChats() async {
        guard let userID = currentUserID, let role = currentUserRole else {
            isLoading = false
            return
        }
        do {
            let repo = ChatRepository()
            let chats = try await repo.fetchChats(
                userID: userID, userRole: role,
                isArchived: false, isBlocked: true
            )
            // Only show chats that I blocked (not ones where the other side blocked me)
            blockedChats = chats.filter { $0.blockedBy == userID }
        } catch {
            print("[BlockedUsersView] Error: \(error)")
        }
        isLoading = false
    }

    @MainActor
    private func unblockChat(_ chat: Chat) async {
        do {
            let repo = ChatRepository()
            try await repo.unblockChat(chatID: chat.id)

            withAnimation {
                blockedChats.removeAll { $0.id == chat.id }
            }

            HapticManager.shared.notification(.success)
        } catch {
            errorMessage = "ביטול החסימה נכשל. נסה שוב."
        }
    }
}

// MARK: - Row

private struct BlockedChatRow: View {
    let chat: Chat
    let userRole: UserRole

    /// The counterpart's display name.
    private var counterpartName: String {
        userRole == .parent
            ? (chat.sitterName ?? "משתמש")
            : (chat.parentName ?? "משתמש")
    }

    private var counterpartImageURL: URL? {
        userRole == .parent ? chat.sitterImageURL : chat.parentImageURL
    }

    var body: some View {
        HStack(spacing: FSSpacing.md) {
            // Avatar
            if let url = counterpartImageURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    avatarPlaceholder
                }
                .frame(width: 44, height: 44)
                .clipShape(Circle())
            } else {
                avatarPlaceholder
            }

            Text(counterpartName)
                .font(.fsHeadline)
                .foregroundStyle(Color.fsLabel)

            Spacer()

            Image(systemName: "person.slash.fill")
                .font(.system(size: 14))
                .foregroundStyle(Color.fsDestructive.opacity(0.6))
        }
    }

    private var avatarPlaceholder: some View {
        AvatarPlaceholder(size: 44)
    }
}

#Preview {
    NavigationStack {
        BlockedUsersView()
            .environment(AuthViewModel())
    }
}

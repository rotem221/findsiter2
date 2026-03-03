// NotificationsView.swift
// Findsiter
//
// Displays a list of user notifications with swipe actions
// and multi-select mark-as-read mode.

import SwiftUI

struct NotificationsView: View {
    @Environment(AuthViewModel.self) private var authViewModel
    @State private var viewModel = NotificationsViewModel()
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }

    /// Unread notification IDs for quick "select all unread"
    private var unreadIDs: Set<UUID> {
        Set(viewModel.notifications.filter { !$0.isRead }.map(\.id))
    }

    var body: some View {
        Group {
            if viewModel.isLoading {
                ProgressView()
                    .controlSize(.large)
                    .progressViewStyle(CircularProgressViewStyle(tint: Color.fsTint))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.fsGroupedBackground)
            } else if viewModel.notifications.isEmpty {
                ContentUnavailableView(
                    "אין התראות חדשות",
                    systemImage: "bell.slash",
                    description: Text("התראות על תיאומים ועדכונים יופיעו כאן.")
                )
            } else {
                List {
                    Section {
                        ForEach(viewModel.notifications) { notification in
                            HStack(spacing: FSSpacing.sm) {
                                // Selection checkbox (only in selection mode)
                                if isSelecting {
                                    Image(systemName: selectedIDs.contains(notification.id)
                                          ? "checkmark.circle.fill"
                                          : "circle")
                                        .font(.title3)
                                        .foregroundStyle(
                                            selectedIDs.contains(notification.id)
                                            ? Color.fsTint
                                            : Color.fsTertiaryLabel
                                        )
                                        .onTapGesture {
                                            toggleSelection(notification.id)
                                        }
                                }

                                NotificationRow(
                                    notification: notification,
                                    profileImageURL: notification.relatedUserId.flatMap { viewModel.userImages[$0] }
                                )
                            }
                            .listRowInsets(EdgeInsets())
                            .padding(.vertical, FSSpacing.md)
                            .padding(.horizontal, FSSpacing.md)
                            .listRowBackground(
                                isSelecting && selectedIDs.contains(notification.id)
                                ? Color.fsTint.opacity(0.1)
                                : (notification.isRead ? Color.fsSecondaryBackground : Color.fsTint.opacity(0.05))
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if isSelecting {
                                    toggleSelection(notification.id)
                                } else {
                                    handleNotificationTap(notification)
                                }
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if !isSelecting && !notification.isRead {
                                    Button {
                                        Task { await viewModel.markAsRead(notification) }
                                    } label: {
                                        Label("סמן כנקרא", systemImage: "checkmark.circle")
                                    }
                                    .tint(Color.fsTint)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                if !isSelecting {
                                    Button(role: .destructive) {
                                        Task { await viewModel.delete(notification) }
                                    } label: {
                                        Label("מחק", systemImage: "trash")
                                    }
                                    .tint(Color.fsDestructive)
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .contentMargins(.top, 16, for: .scrollContent)
                .scrollContentBackground(.hidden)
                .refreshable {
                    if let user = currentUser {
                        await viewModel.refresh(userID: user.id, role: user.role)
                    }
                }
                .safeAreaInset(edge: .top) {
                    if isSelecting {
                        selectionBar
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            }
        }
        .navigationTitle("התראות")
        .navigationBarTitleDisplayMode(isSelecting ? .inline : .automatic)
        .background(Color.fsGroupedBackground)
        .environment(\.layoutDirection, .rightToLeft)
        .toolbar {
            if !viewModel.notifications.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    if isSelecting {
                        Button("ביטול") {
                            exitSelectionMode()
                        }
                    } else {
                        Button {
                            enterSelectionMode()
                        } label: {
                            Image(systemName: "checkmark.circle")
                        }
                        .accessibilityLabel("בחירת התראות")
                    }
                }
            }
        }
        .task {
            if let user = currentUser {
                await viewModel.loadNotifications(userID: user.id, role: user.role)
            }
        }
    }

    // MARK: - Selection Bar

    private var selectionBar: some View {
        HStack(spacing: FSSpacing.md) {
            // Select all / Deselect all
            Button {
                if selectedIDs == unreadIDs {
                    selectedIDs.removeAll()
                } else {
                    selectedIDs = unreadIDs
                }
            } label: {
                HStack(spacing: FSSpacing.xxs) {
                    Image(systemName: selectedIDs == unreadIDs ? "checkmark.circle.fill" : "circle")
                        .font(.subheadline)
                    Text(selectedIDs == unreadIDs ? "בטל הכל" : "בחר הכל")
                        .font(.fsSubheadline)
                }
                .foregroundStyle(Color.fsTint)
            }

            Spacer()

            // Selection count
            if !selectedIDs.isEmpty {
                Text("\(selectedIDs.count) נבחרו")
                    .font(.fsCaption)
                    .foregroundStyle(Color.fsSecondaryLabel)
            }

            // Mark selected as read
            Button {
                Task {
                    let ids = selectedIDs
                    await viewModel.markSelectedAsRead(ids: ids)
                    exitSelectionMode()
                }
            } label: {
                HStack(spacing: FSSpacing.xxs) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline)
                    Text("סמן כנקרא")
                        .font(.fsSubheadline.weight(.semibold))
                }
                .foregroundStyle(selectedIDs.isEmpty ? Color.fsTertiaryLabel : Color.fsTint)
            }
            .disabled(selectedIDs.isEmpty)
        }
        .padding(.horizontal, FSSpacing.lg)
        .padding(.vertical, FSSpacing.sm)
        .background(Color.fsGroupedBackground)
    }

    // MARK: - Selection Helpers

    private func enterSelectionMode() {
        withAnimation(.easeInOut(duration: 0.2)) {
            isSelecting = true
            selectedIDs.removeAll()
        }
    }

    private func exitSelectionMode() {
        withAnimation(.easeInOut(duration: 0.2)) {
            isSelecting = false
            selectedIDs.removeAll()
        }
    }

    private func toggleSelection(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    /// Mark as read and navigate to the relevant screen (e.g. open booking).
    private func handleNotificationTap(_ notification: AppNotification) {
        Task {
            await viewModel.markAsRead(notification)
        }
        if let bookingId = notification.bookingId {
            authViewModel.activeBookingID = bookingId
            authViewModel.activeTab = 1
        }
    }
}

// MARK: - Notification Row

struct NotificationRow: View {
    let notification: AppNotification
    let profileImageURL: String?

    var timeAgo: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        formatter.locale = Locale(identifier: "he_IL")
        return formatter.localizedString(for: notification.createdAt, relativeTo: Date())
    }

    var statusColor: Color {
        if notification.type == .review { return .yellow }
        switch notification.status {
        case "confirmed", "in_progress": return .fsTint
        case "cancelled": return .fsDestructive
        case "pending": return .fsWarning
        default: return .fsSecondaryLabel
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: FSSpacing.md) {
            // Avatar with Overlay Icon
            ZStack(alignment: .bottomTrailing) {
                // Avatar
                if let profileImageURL, let url = URL(string: profileImageURL) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        case .empty, .failure:
                            AvatarPlaceholder(size: 48)
                        @unknown default:
                            AvatarPlaceholder(size: 48)
                        }
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.fsSecondaryLabel.opacity(0.1), lineWidth: 1))
                } else {
                    // Fallback to mascot if no user image
                    AvatarPlaceholder(size: 48)
                }

                // Floating Status Icon
                Circle()
                    .fill(statusColor)
                    .frame(width: 20, height: 20)
                    .overlay(
                        Image(systemName: notification.iconName)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                    )
                    .overlay(Circle().stroke(Color.fsSecondaryBackground, lineWidth: 2))
                    .offset(x: 2, y: 2)
            }

            // Content
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    Text(notification.title)
                        .font(.fsBody.weight(.semibold))
                        .foregroundStyle(Color.fsLabel)
                        .lineLimit(1)

                    Spacer()

                    Text(timeAgo)
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .lineLimit(1)
                }

                Text(notification.message)
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            // Unread Indicator (Dot)
            if !notification.isRead {
                Circle()
                    .fill(Color.fsTint)
                    .frame(width: 8, height: 8)
                    .padding(.top, 6)
            }
        }
    }
}

#Preview {
    NavigationStack {
        NotificationsView()
            .environment(AuthViewModel())
    }
}

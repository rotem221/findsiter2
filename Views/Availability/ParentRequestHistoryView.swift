// ParentRequestHistoryView.swift
// Findsiter
//
// List of past parent "looking for sitter" requests.
// Each row shows: city, message, date, duration, status (active/expired).
// Supports swipe-to-delete and tap-to-view detail.

import SwiftUI

struct ParentRequestHistoryView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(\.dismiss) private var dismiss
    @State var viewModel: ParentRequestViewModel
    @State private var selectedRequest: ParentRequest?

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isLoadingHistory {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if viewModel.requestHistory.isEmpty {
                    emptyState
                } else {
                    historyList
                }
            }
            .background(Color.fsGroupedBackground)
            .navigationTitle("היסטוריית בקשות")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") { dismiss() }
                }
            }
            .task {
                if let user = currentUser {
                    await viewModel.loadHistory(parentID: user.id)
                }
            }
            .sheet(item: $selectedRequest) { request in
                ParentRequestDetailSheet(request: request)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: FSSpacing.md) {
            Image(systemName: "megaphone")
                .font(.system(size: 48))
                .foregroundStyle(Color.fsTertiaryLabel)

            Text("אין בקשות קודמות")
                .font(.fsTitle)
                .foregroundStyle(Color.fsLabel)

            Text("כשתפרסם בקשה לחיפוש בייביסיטר, היא תופיע כאן")
                .font(.fsSubheadline)
                .foregroundStyle(Color.fsSecondaryLabel)
                .multilineTextAlignment(.center)
                .padding(.horizontal, FSSpacing.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - History List

    private var historyList: some View {
        List {
            ForEach(viewModel.requestHistory) { request in
                requestRow(request)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedRequest = request
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            Task { await viewModel.deleteFromHistory(request) }
                        } label: {
                            Label("מחק", systemImage: "trash")
                        }
                        .tint(Color.fsDestructive)
                    }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        #endif
        .refreshable {
            if let user = currentUser {
                await viewModel.loadHistory(parentID: user.id)
            }
        }
    }

    // MARK: - Row

    private func requestRow(_ request: ParentRequest) -> some View {
        HStack(spacing: FSSpacing.sm) {
            // Status icon
            ZStack {
                Circle()
                    .fill(request.isExpired ? Color.fsTertiaryFill : Color.fsSuccess.opacity(0.15))
                    .frame(width: 40, height: 40)

                Image(systemName: request.isExpired ? "clock.arrow.circlepath" : "megaphone.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(request.isExpired ? Color.fsTertiaryLabel : Color.fsSuccess)
            }

            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                // City + status
                HStack(spacing: FSSpacing.xs) {
                    if let city = request.city, !city.isEmpty {
                        Text(CityGeocoder.hebrewName(for: city))
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsLabel)
                    } else {
                        Text("בקשה")
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsLabel)
                    }

                    Spacer()

                    if request.isExpired {
                        Text("פג תוקף")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsTertiaryLabel)
                    } else if let minutes = request.remainingMinutes {
                        Text("נותרו \(minutes) דק׳")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsSuccess)
                    }
                }

                // Message
                if let message = request.message, !message.isEmpty {
                    Text(message)
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .lineLimit(1)
                }

                // Date
                if let createdAt = request.createdAt {
                    Text(formattedDate(createdAt))
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
            }

            Image(systemName: "chevron.left")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.fsTertiaryLabel)
        }
        .padding(.vertical, FSSpacing.xxs)
    }

    // MARK: - Helpers

    private func formattedDate(_ isoString: String) -> String {
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var date = isoFormatter.date(from: isoString)
        if date == nil {
            isoFormatter.formatOptions = [.withInternetDateTime]
            date = isoFormatter.date(from: isoString)
        }

        guard let date else { return isoString }

        let displayFormatter = DateFormatter()
        displayFormatter.locale = Locale(identifier: "he_IL")
        displayFormatter.dateStyle = .medium
        displayFormatter.timeStyle = .short
        return displayFormatter.string(from: date)
    }
}

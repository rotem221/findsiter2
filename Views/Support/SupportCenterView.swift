// SupportCenterView.swift
// Findsiter
//
// Main support center screen showing all user tickets.
// Supports pull-to-refresh, new ticket creation, and
// navigation to individual ticket conversations.

import SwiftUI

struct SupportCenterView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(ToastManager.self) private var toastManager
    @State private var viewModel = SupportViewModel()

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }

    /// support_tickets.user_id references auth.users(id), so use authUserID.
    private var authUserID: String? {
        currentUser?.authUserID
    }

    var body: some View {
        Group {
            if viewModel.isLoading && viewModel.tickets.isEmpty {
                ProgressView("טוען פניות...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = viewModel.errorMessage, viewModel.tickets.isEmpty {
                errorState(error)
            } else if viewModel.tickets.isEmpty {
                emptyState
            } else {
                ticketsList
            }
        }
        .background(Color.fsGroupedBackground)
        .navigationTitle("מרכז תמיכה")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    viewModel.showNewTicketSheet = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Color.fsTint)
                        .font(.title3)
                }
            }
        }
        .sheet(isPresented: $viewModel.showNewTicketSheet) {
            if let user = currentUser {
                NewTicketSheet(viewModel: viewModel, user: user)
            }
        }
        .navigationDestination(item: $viewModel.selectedTicket) { ticket in
            SupportChatView(ticket: ticket)
        }
        .alert("הפנייה נשלחה בהצלחה", isPresented: $viewModel.showTicketCreatedSuccess) {
            Button("אישור", role: .cancel) { }
        } message: {
            Text("פנייתך התקבלה. נציג תמיכה יחזור אליך בהקדם.")
        }
        .task {
            if let user = currentUser {
                await viewModel.loadTickets(userID: authUserID ?? user.id)
                await viewModel.startListening(userID: authUserID ?? user.id)
            }
        }
        .refreshable {
            if let user = currentUser {
                await viewModel.loadTickets(userID: authUserID ?? user.id)
            }
        }
    }

    // MARK: - Tickets List

    private var ticketsList: some View {
        List {
            ForEach(viewModel.tickets) { ticket in
                TicketRowView(ticket: ticket)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.selectedTicket = ticket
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

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: FSSpacing.lg) {
            Spacer()

            Image(systemName: "headphones.circle")
                .font(.system(size: 64))
                .foregroundStyle(Color.fsTertiaryLabel)

            Text("אין פניות")
                .font(.fsTitle)
                .foregroundStyle(Color.fsLabel)

            Text("צריך עזרה? פתח פנייה חדשה ונציג תמיכה יחזור אליך בהקדם.")
                .font(.fsBody)
                .foregroundStyle(Color.fsSecondaryLabel)
                .multilineTextAlignment(.center)
                .padding(.horizontal, FSSpacing.xl)

            Button {
                viewModel.showNewTicketSheet = true
            } label: {
                Label("פנייה חדשה", systemImage: "plus.circle.fill")
                    .font(.fsHeadline)
                    .padding(.horizontal, FSSpacing.xl)
                    .padding(.vertical, FSSpacing.actionButtonVPadding)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Error State

    private func errorState(_ message: String) -> some View {
        ContentUnavailableView {
            Label("שגיאה בטעינה", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("נסה שוב") {
                viewModel.errorMessage = nil
                if let user = currentUser {
                    Task { await viewModel.loadTickets(userID: authUserID ?? user.id) }
                }
            }
        }
    }
}

// MARK: - Ticket Row

struct TicketRowView: View {
    let ticket: SupportTicket

    var body: some View {
        HStack(spacing: FSSpacing.md) {
            // Status icon
            ZStack {
                Circle()
                    .fill(ticket.ticketStatus.color.opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: ticket.ticketStatus.icon)
                    .font(.system(size: 18))
                    .foregroundStyle(ticket.ticketStatus.color)
            }

            // Content
            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                HStack(alignment: .top) {
                    Text(ticket.subject)
                        .font(.fsBody.weight(.medium))
                        .foregroundStyle(Color.fsLabel)
                        .lineLimit(1)

                    Spacer()

                    Text(ticket.formattedUpdatedDate)
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)
                }

                HStack(spacing: FSSpacing.xs) {
                    // Category tag
                    if !ticket.categoryDisplay.isEmpty {
                        Text(ticket.categoryDisplay)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.fsSecondaryLabel)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.fsTertiaryFill)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }

                    // Status tag
                    Text(ticket.ticketStatus.label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ticket.ticketStatus.color)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(ticket.ticketStatus.color.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
            }

            // Chevron
            Image(systemName: "chevron.left")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.fsTertiaryLabel)
        }
        .padding(.vertical, FSSpacing.xxs)
    }
}

#Preview {
    NavigationStack {
        SupportCenterView()
            .environment(AuthViewModel())
            .environment(ToastManager())
    }
    .environment(\.layoutDirection, .rightToLeft)
}

// ToastManager.swift
// Findsiter
//
// Manages in-app toast notifications shown as Apple-style banners.
// Publishes toasts from realtime events (new messages, bookings, notifications).

import Foundation
import Observation
import SwiftUI

// MARK: - Toast Model

struct InAppToast: Identifiable, Equatable {
    let id = UUID()
    let type: ToastType
    let title: String
    let message: String
    let profileImageURL: URL?
    let timestamp: Date = Date()

    /// Navigation context — used when the user taps the toast.
    var chatID: String?
    var bookingID: String?
    var supportTicketID: String?

    enum ToastType: Equatable {
        case message       // New chat message
        case booking       // Booking status change
        case notification  // General notification
        case support       // Support agent reply

        var iconName: String {
            switch self {
            case .message:      return "message.fill"
            case .booking:      return "calendar.badge.clock"
            case .notification: return "bell.fill"
            case .support:      return "headphones"
            }
        }

        var iconColor: Color {
            switch self {
            case .message:      return .fsTint
            case .booking:      return .fsWarning
            case .notification: return .fsTint
            case .support:      return .fsTint
            }
        }

        /// The tab index this toast type should navigate to.
        var targetTab: Int {
            switch self {
            case .message:      return 2
            case .booking:      return 1
            case .notification: return 3
            case .support:      return 4
            }
        }
    }

    static func == (lhs: InAppToast, rhs: InAppToast) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Toast Manager

@Observable
@MainActor
final class ToastManager {

    private(set) var currentToast: InAppToast?
    private var queue: [InAppToast] = []
    private var dismissTask: Task<Void, Never>?

    /// Callback invoked when the user taps a toast. Set by AppEntry.
    var onTap: ((InAppToast) -> Void)?

    /// Show a toast. If one is already showing, it queues.
    func show(_ toast: InAppToast) {
        if currentToast != nil {
            queue.append(toast)
        } else {
            present(toast)
        }
    }

    /// Dismiss the current toast.
    func dismiss() {
        dismissTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            currentToast = nil
        }
        // Show next in queue after a short delay
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            showNext()
        }
    }

    /// Handle tap: invoke callback, then dismiss.
    func handleTap(_ toast: InAppToast) {
        onTap?(toast)
        dismiss()
    }

    private func present(_ toast: InAppToast) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
            currentToast = toast
        }
        HapticManager.shared.notification(.success)

        // Auto-dismiss after 3.5 seconds
        dismissTask?.cancel()
        dismissTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled {
                dismiss()
            }
        }
    }

    private func showNext() {
        guard !queue.isEmpty, currentToast == nil else { return }
        let next = queue.removeFirst()
        present(next)
    }

    // MARK: - Convenience Factories

    func showNewMessage(from senderName: String, text: String, imageURL: URL?, chatID: String?) {
        var toast = InAppToast(
            type: .message,
            title: senderName,
            message: text,
            profileImageURL: imageURL
        )
        toast.chatID = chatID
        show(toast)
    }

    func showBookingUpdate(title: String, message: String, imageURL: URL?, bookingID: String? = nil) {
        var toast = InAppToast(
            type: .booking,
            title: title,
            message: message,
            profileImageURL: imageURL
        )
        toast.bookingID = bookingID
        show(toast)
    }

    func showNotification(title: String, message: String, imageURL: URL?) {
        let toast = InAppToast(
            type: .notification,
            title: title,
            message: message,
            profileImageURL: imageURL
        )
        show(toast)
    }

    func showSupportReply(agentName: String, message: String, ticketID: String?) {
        var toast = InAppToast(
            type: .support,
            title: agentName,
            message: message,
            profileImageURL: nil
        )
        toast.supportTicketID = ticketID
        show(toast)
    }
}

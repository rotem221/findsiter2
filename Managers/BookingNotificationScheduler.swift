// BookingNotificationScheduler.swift
// Findsiter
//
// Schedules local notifications for upcoming bookings.
// Sends a reminder 15 minutes before each confirmed booking.

import Foundation
import UserNotifications

@MainActor
final class BookingNotificationScheduler {

    static let shared = BookingNotificationScheduler()

    /// Identifier prefix for booking reminder notifications.
    private let identifierPrefix = "booking_reminder_"

    private init() {}

    // MARK: - Public API

    /// Schedule reminders for all confirmed upcoming bookings.
    /// Call this after bookings are loaded or refreshed.
    func scheduleReminders(for bookings: [Booking], userRole: UserRole) {
        // Remove all existing booking reminders first
        removeAllBookingReminders()

        let upcomingConfirmed = bookings.filter { booking in
            (booking.status == .confirmed || booking.status == .inProgress)
            && booking.arrivalTime == nil       // Not yet started
            && booking.finishTime == nil         // Not finished
        }

        for booking in upcomingConfirmed {
            scheduleReminder(for: booking, userRole: userRole)
        }

        print("[BookingNotificationScheduler] Scheduled \(upcomingConfirmed.count) reminders.")
    }

    /// Remove all scheduled booking reminder notifications.
    func removeAllBookingReminders() {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let ids = requests
                .filter { $0.identifier.hasPrefix(self.identifierPrefix) }
                .map(\.identifier)
            if !ids.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: ids)
            }
        }
    }

    // MARK: - Private

    private func scheduleReminder(for booking: Booking, userRole: UserRole) {
        guard let bookingDate = booking.date else { return }

        // Parse start time (HH:mm) and combine with booking date
        let timeParts = booking.startTime.split(separator: ":")
        guard timeParts.count == 2,
              let hour = Int(timeParts[0]),
              let minute = Int(timeParts[1]) else { return }

        var calendar = Calendar.current
        calendar.locale = Locale(identifier: "he_IL")

        var dateComponents = calendar.dateComponents([.year, .month, .day], from: bookingDate)
        dateComponents.hour = hour
        dateComponents.minute = minute

        guard let bookingStartDate = calendar.date(from: dateComponents) else { return }

        // Schedule 15 minutes before
        let reminderDate = bookingStartDate.addingTimeInterval(-15 * 60)

        // Don't schedule if reminder time has already passed
        guard reminderDate > Date() else { return }

        let counterpartName = userRole == .parent
            ? (booking.sitterName ?? "הבייביסיטר")
            : (booking.parentName ?? "ההורה")

        let content = UNMutableNotificationContent()
        content.title = "תזכורת תיאום 🔔"
        content.body = "התיאום עם \(counterpartName) מתחיל בעוד 15 דקות (\(booking.startTime))"
        content.sound = .default
        content.categoryIdentifier = "BOOKING_REMINDER"
        content.userInfo = [
            "bookingId": booking.id,
            "type": "bookingApproaching"
        ]

        let triggerComponents = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: reminderDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComponents, repeats: false)

        let identifier = "\(identifierPrefix)\(booking.id)"
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                print("[BookingNotificationScheduler] Error scheduling: \(error)")
            }
        }
    }
}

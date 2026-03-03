// NotificationPreferencesManager.swift
// Findsiter
//
// Manages per-category notification preferences.
// Persists to UserDefaults so they survive app restarts.
// Used by AppDelegate to decide whether to show a foreground notification,
// and referenced in the Settings → Notifications expandable section.

import Foundation
import Observation

@Observable
@MainActor
final class NotificationPreferencesManager {

    static let shared = NotificationPreferencesManager()

    // MARK: - Storage Keys

    private static let messagesKey        = "notif_pref_messages"
    private static let bookingsKey        = "notif_pref_bookings"
    private static let newSitterKey       = "notif_pref_new_sitter"
    private static let jobListingsKey     = "notif_pref_job_listings"
    private static let instantAvailKey    = "notif_pref_instant_availability"
    private static let parentRequestsKey  = "notif_pref_parent_requests"

    // MARK: - Preferences

    /// Notifications about new chat messages.
    var messagesEnabled: Bool {
        didSet { UserDefaults.standard.set(messagesEnabled, forKey: Self.messagesKey) }
    }

    /// Notifications about bookings (new, confirmed, cancelled, approaching…).
    var bookingsEnabled: Bool {
        didSet { UserDefaults.standard.set(bookingsEnabled, forKey: Self.bookingsKey) }
    }

    /// Notifications when a new babysitter joins the user's area (parents only).
    var newSitterInAreaEnabled: Bool {
        didSet { UserDefaults.standard.set(newSitterInAreaEnabled, forKey: Self.newSitterKey) }
    }

    /// Notifications when a parent posts a job listing nearby (sitters only, premium).
    var jobListingsEnabled: Bool {
        didSet { UserDefaults.standard.set(jobListingsEnabled, forKey: Self.jobListingsKey) }
    }

    /// Notifications when a sitter becomes instantly available nearby (parents only).
    var instantAvailabilityEnabled: Bool {
        didSet { UserDefaults.standard.set(instantAvailabilityEnabled, forKey: Self.instantAvailKey) }
    }

    /// Notifications when a parent publishes a "looking for sitter" request nearby (sitters only).
    var parentRequestsEnabled: Bool {
        didSet { UserDefaults.standard.set(parentRequestsEnabled, forKey: Self.parentRequestsKey) }
    }

    // MARK: - Init

    private init() {
        // Default to true (opt-in) for all categories on first launch.
        let defaults = UserDefaults.standard

        for key in [Self.messagesKey, Self.bookingsKey, Self.newSitterKey,
                    Self.jobListingsKey, Self.instantAvailKey, Self.parentRequestsKey] {
            if defaults.object(forKey: key) == nil {
                defaults.set(true, forKey: key)
            }
        }

        self.messagesEnabled            = defaults.bool(forKey: Self.messagesKey)
        self.bookingsEnabled            = defaults.bool(forKey: Self.bookingsKey)
        self.newSitterInAreaEnabled      = defaults.bool(forKey: Self.newSitterKey)
        self.jobListingsEnabled         = defaults.bool(forKey: Self.jobListingsKey)
        self.instantAvailabilityEnabled = defaults.bool(forKey: Self.instantAvailKey)
        self.parentRequestsEnabled      = defaults.bool(forKey: Self.parentRequestsKey)
    }

    // MARK: - Query

    /// Returns `true` if the given push notification type should be shown.
    /// Unknown types default to allowed.
    func shouldShow(notificationType: String) -> Bool {
        switch notificationType {
        case "message":
            return messagesEnabled

        case "booking", "booking_status", "booking_approaching":
            return bookingsEnabled

        case "new_sitter_nearby":
            return newSitterInAreaEnabled

        case "job_listing":
            return jobListingsEnabled

        case "instant_availability":
            return instantAvailabilityEnabled

        case "parent_request":
            return parentRequestsEnabled

        default:
            // System, review, etc. — always show
            return true
        }
    }
}

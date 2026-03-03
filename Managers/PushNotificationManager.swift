// PushNotificationManager.swift
// Findsiter
//
// Manages push notification registration, FCM token storage in Supabase,
// and notification-tap navigation. Integrates with the existing
// BadgeManager / ToastManager in-app notification system.
//
// Stores the FCM token in the shared `device_tokens` table so the
// Supabase Edge Function can send notifications to this device.

import Foundation
import Observation
import UserNotifications
import FirebaseMessaging
import Supabase

@Observable
@MainActor
final class PushNotificationManager {

    // MARK: - Singleton

    static let shared = PushNotificationManager()

    // MARK: - State

    private(set) var fcmToken: String?
    private(set) var isPermissionGranted = false
    private(set) var isRegistered = false

    /// Mirror of BadgeManager.activeChatID — set by ChatConversationView
    /// to suppress foreground notifications for the active chat.
    var activeChatID: String?

    // MARK: - Dependencies

    private let client: SupabaseClient
    private var authUserID: String?
    private var userRole: UserRole?

    private init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    // MARK: - Permission

    /// Request notification permission from the user.
    func requestPermission() async {
        let center = UNUserNotificationCenter.current()

        do {
            let granted = try await center.requestAuthorization(options: [.alert, .badge, .sound])
            isPermissionGranted = granted

            if granted {
                print("[PushManager] Notification permission granted")
            } else {
                print("[PushManager] Notification permission denied")
            }
        } catch {
            print("[PushManager] Permission request error: \(error)")
        }
    }

    /// Check current permission status without prompting.
    func checkPermissionStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        isPermissionGranted = settings.authorizationStatus == .authorized
    }

    // MARK: - Token Registration

    /// Register the current FCM token in the `device_tokens` table.
    /// Called after sign-in or when the token refreshes.
    func registerToken(authUserID: String, role: UserRole) async {
        self.authUserID = authUserID
        self.userRole = role

        // Request permission if not yet granted
        await checkPermissionStatus()
        if !isPermissionGranted {
            await requestPermission()
        }

        // Get the current FCM token
        guard let token = try? await Messaging.messaging().token() else {
            print("[PushManager] No FCM token available")
            return
        }

        self.fcmToken = token
        await storeToken(token, authUserID: authUserID, role: role)
    }

    /// Handle FCM token refresh (called from AppDelegate.MessagingDelegate).
    func handleTokenRefresh(_ token: String) async {
        self.fcmToken = token

        guard let authUserID, let userRole else {
            print("[PushManager] Token refreshed but no user signed in — will register later")
            return
        }

        await storeToken(token, authUserID: authUserID, role: userRole)
    }

    /// Store the FCM token in Supabase `device_tokens` table.
    private func storeToken(_ token: String, authUserID: String, role: UserRole) async {
        let insert = DeviceTokenInsert(
            user_id: authUserID,
            user_type: role.rawValue,
            token: token,
            platform: "ios",
            token_type: "fcm",
            is_active: true,
            last_used_at: ISO8601DateFormatter().string(from: Date())
        )

        do {
            try await client
                .from("device_tokens")
                .upsert(insert, onConflict: "user_id,platform,token_type")
                .execute()

            isRegistered = true
            print("[PushManager] FCM token stored in device_tokens")
        } catch {
            print("[PushManager] Failed to store token: \(error)")
        }
    }

    // MARK: - Token Deactivation

    /// Deactivate the current device token (called on sign-out).
    func deactivateToken() async {
        guard let authUserID else { return }

        do {
            try await client
                .from("device_tokens")
                .update(TokenDeactivation(is_active: false))
                .eq("user_id", value: authUserID)
                .eq("platform", value: "ios")
                .eq("token_type", value: "fcm")
                .execute()

            print("[PushManager] Token deactivated")
        } catch {
            print("[PushManager] Failed to deactivate token: \(error)")
        }

        self.authUserID = nil
        self.userRole = nil
        self.isRegistered = false
    }

    // MARK: - Notification Tap Handling

    /// Handle notification tap — navigate to the appropriate screen.
    /// Called from AppDelegate when user taps a notification.
    func handleNotificationTap(userInfo: [AnyHashable: Any]) {
        let notificationType = userInfo["type"] as? String
            ?? userInfo["notificationType"] as? String
            ?? userInfo["notification_type"] as? String

        guard let type = notificationType else {
            print("[PushManager] Unknown notification type")
            return
        }

        // Post a notification so AuthViewModel/RootView can handle navigation
        NotificationCenter.default.post(
            name: .pushNotificationTapped,
            object: nil,
            userInfo: [
                "type": type,
                "data": userInfo
            ]
        )
    }
}

// MARK: - Notification Name

extension Notification.Name {
    static let pushNotificationTapped = Notification.Name("pushNotificationTapped")
}

// MARK: - Encodable Models

private struct DeviceTokenInsert: Encodable {
    let user_id: String
    let user_type: String
    let token: String
    let platform: String
    let token_type: String
    let is_active: Bool
    let last_used_at: String
}

private struct TokenDeactivation: Encodable {
    let is_active: Bool
}

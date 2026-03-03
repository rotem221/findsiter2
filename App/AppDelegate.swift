// AppDelegate.swift
// Findsiter
//
// UIApplicationDelegate adaptor for handling remote notifications (APNs),
// Firebase initialization, and UNUserNotificationCenter delegation.
// Required because SwiftUI @main doesn't natively expose these callbacks.

import UIKit
import UserNotifications
import FirebaseCore
import FirebaseMessaging

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {

    // MARK: - App Launch

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Set notification center delegate for foreground handling
        UNUserNotificationCenter.current().delegate = self

        // Always register for remote notifications (APNs)
        application.registerForRemoteNotifications()

        // Configure Firebase only if GoogleService-Info.plist exists
        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            FirebaseApp.configure()

            // Set Firebase Messaging delegate
            Messaging.messaging().delegate = self
        } else {
            print("[AppDelegate] ⚠️ GoogleService-Info.plist not found — Firebase disabled")
        }

        return true
    }

    // MARK: - APNs Token

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        // Forward APNs token to Firebase Messaging
        Messaging.messaging().apnsToken = deviceToken

        let tokenString = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
        print("[AppDelegate] APNs token received: \(tokenString.prefix(20))...")
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        print("[AppDelegate] Failed to register for remote notifications: \(error.localizedDescription)")
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Called when a notification arrives while the app is in the foreground.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let userInfo = notification.request.content.userInfo
        let notificationType = userInfo["type"] as? String
            ?? userInfo["notificationType"] as? String
            ?? userInfo["notification_type"] as? String

        let sendableHandler = UncheckedSendableWrapper(completionHandler)

        Task { @MainActor in
            // 1. Check user's notification preferences
            if let type = notificationType,
               !NotificationPreferencesManager.shared.shouldShow(notificationType: type) {
                // User disabled this notification category — suppress
                sendableHandler.value([])
                return
            }

            // 2. Suppress message and support push notifications while app is in foreground.
            //    The in-app toast system handles display instead.
            if notificationType == "message" || notificationType == "support_reply" {
                sendableHandler.value([])
                return
            }

            // 3. Show notification
            sendableHandler.value([.banner, .badge, .sound])
        }
    }

    /// Called when the user taps on a notification (from background or lock screen).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        print("[AppDelegate] Notification tapped: \(userInfo)")

        let sendableInfo = SendableUserInfo(userInfo)
        Task { @MainActor in
            PushNotificationManager.shared.handleNotificationTap(userInfo: sendableInfo.value)
        }

        completionHandler()
    }

    // MARK: - MessagingDelegate

    /// Called when the FCM registration token is generated or refreshed.
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let token = fcmToken else { return }
        print("[AppDelegate] FCM token received: \(token.prefix(20))...")

        Task { @MainActor in
            await PushNotificationManager.shared.handleTokenRefresh(token)
        }
    }
}

// MARK: - Sendable Wrappers

/// Wraps a non-Sendable value for safe transfer across isolation boundaries.
/// Use only when you can guarantee the value won't be accessed concurrently.
private struct UncheckedSendableWrapper<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

private typealias SendableUserInfo = UncheckedSendableWrapper<[AnyHashable: Any]>

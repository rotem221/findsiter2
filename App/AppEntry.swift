// AppEntry.swift
// Findsiter
//
// The @main entry point. Configures the Supabase client,
// SubscriptionManager, AppearanceManager, and routes between
// Intro / Auth / Main flows.

import ActivityKit
import SwiftUI

@main
struct FindsiterApp: App {

    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    @State private var authViewModel = AuthViewModel()
    @State private var subscriptionManager = SubscriptionManager.shared
    @State private var locationManager = LocationManager()
    @State private var appearanceManager = AppearanceManager.shared
    @State private var shiftManager = ShiftManager.shared
    @State private var badgeManager = BadgeManager()
    @State private var toastManager = ToastManager()
    @State private var pushManager = PushNotificationManager.shared
    @State private var versionManager = AppVersionManager.shared
    @State private var banManager = BanManager.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(authViewModel)
                .environment(subscriptionManager)
                .environment(locationManager)
                .environment(appearanceManager)
                .environment(shiftManager)
                .environment(badgeManager)
                .environment(toastManager)
                .environment(pushManager)
                .environment(versionManager)
                .environment(banManager)
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(appearanceManager.preferredColorScheme)
                // OAuth callback: when user returns from Google sign-in (in-app or cold start), same as Roshaket Linking + getInitialURL.
                .onOpenURL { url in
                    Task {
                        await authViewModel.handleDeepLink(url)
                    }
                }
                .task {
                    // Wire toast manager into badge manager for realtime toasts.
                    badgeManager.toastManager = toastManager
                    // Wire toast tap navigation.
                    toastManager.onTap = { toast in
                        // Navigate to the correct tab
                        authViewModel.activeTab = toast.type.targetTab
                        // If it's a message toast, navigate directly to the chat
                        if let chatID = toast.chatID {
                            authViewModel.activeChatID = chatID
                        }
                        // If it's a support toast, store the ticket ID for navigation
                        if let ticketID = toast.supportTicketID {
                            authViewModel.activeSupportTicketID = ticketID
                        }
                    }
                    // Apply saved appearance on launch.
                    appearanceManager.applyToWindow()
                    // Check IP ban BEFORE session restore (blocks even guests).
                    await banManager.checkIPBanOnly()
                    guard !banManager.banStatus.isBanned else { return }
                    // Restore Keychain-persisted session on launch.
                    await authViewModel.restoreSession()
                    // Load StoreKit 2 products and listen for transactions.
                    // Pass user role so the correct product IDs are loaded.
                    if case .signedIn(let user) = authViewModel.state {
                        await subscriptionManager.configure(role: user.role)
                    } else {
                        await subscriptionManager.configure()
                    }
                    // Check for app updates on every cold start (force bypasses throttle).
                    await versionManager.checkForUpdate(force: true)
                }
        }
    }
}

// MARK: - Root Router

/// Switches between the Intro, Auth, and authenticated Main flows
/// based on `AuthViewModel.state` and `@AppStorage("intro_seen")`.
struct RootView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(ShiftManager.self) private var shiftManager
    @Environment(BadgeManager.self) private var badgeManager
    @Environment(AppVersionManager.self) private var versionManager
    @Environment(BanManager.self) private var banManager
    @AppStorage("intro_seen") private var introSeen = false
    @AppStorage("sitter_availability_prompted") private var hasPromptedAvailability = false
    @State private var showShiftDetail = false
    @State private var showEndRequestConfirm = false
    @State private var showEndShiftConfirm = false
    @State private var showVerificationReminder = false
    @State private var showAvailabilityPrompt = false
    @State private var isFirstAvailabilityPrompt = true
    @State private var showOptionalUpdate = false
    @State private var splashAnimationDone = false
    @State private var showSplash = true

    var body: some View {
        rootZStack
        .sheet(isPresented: $showShiftDetail) {
            shiftDetailSheet
        }
        .sheet(isPresented: $showAvailabilityPrompt) {
            AvailabilitySetupPromptView(
                isFirstTime: isFirstAvailabilityPrompt,
                onSetup: {
                    authViewModel.activeTab = 4 // Profile tab
                    authViewModel.showAvailabilityFromPrompt = true
                },
                onDismiss: {}
            )
        }
        .shiftOverlayAlerts(
            showEndRequestConfirm: $showEndRequestConfirm,
            showEndShiftConfirm: $showEndShiftConfirm,
            shiftManager: shiftManager
        )
        .alert("אימות זהות", isPresented: $showVerificationReminder) {
            Button("אמת עכשיו") {
                authViewModel.activeTab = 4 // Profile tab
                authViewModel.showIDVerificationFromReminder = true
            }
            Button("אחר כך", role: .cancel) {}
        } message: {
            Text("טרם אימתת את זהותך. אימות זהות מגביר את האמון של הורים ומקדם את הפרופיל שלך.")
        }
        // Optional App Update Alert
        .alert("גרסה חדשה זמינה", isPresented: $showOptionalUpdate) {
            Button("עדכן") {
                versionManager.openAppStore()
            }
            Button("אחר כך", role: .cancel) {
                versionManager.skipCurrentVersion()
            }
        } message: {
            if case .optional(_, let version, let notes) = versionManager.updateType {
                Text("גרסה \(version) זמינה להורדה." + (notes.map { "\n\($0)" } ?? ""))
            }
        }
        .onChange(of: versionManager.updateType) { _, newValue in
            if case .optional = newValue {
                showOptionalUpdate = true
            }
        }
        // Version check happens only on cold start (in FindsiterApp .task).
        // Returning from background does NOT re-trigger the update prompt —
        // the user will see it again only on next fresh app launch.
        .task(id: signedInUserID) {
            // Automatically check for an active shift when the user signs in
            if let user = currentUser {
                // Check user ban (uses auth.uid(), not profile row ID)
                if let authUID = user.authUserID {
                    await banManager.checkBans(authUserID: authUID)
                    guard !banManager.banStatus.isBanned else { return }
                }

                await shiftManager.startMonitoring(userID: user.id, userRole: user.role)
                await badgeManager.startListening(userID: user.id, role: user.role, authUserID: user.authUserID)
                await authViewModel.startProfileListener()
                // Sync server-side premium override & reconfigure products for user role
                SubscriptionManager.shared.updateOverrideStatus(from: user)
                await SubscriptionManager.shared.configure(role: user.role)
                // Register push notification token
                if let authUID = user.authUserID {
                    await PushNotificationManager.shared.registerToken(
                        authUserID: authUID,
                        role: user.role
                    )
                }
                // Record device info & IP for security (fire-and-forget)
                if let authUID = user.authUserID {
                    Task {
                        await DeviceInfoService.recordLogin(
                            userID: authUID,
                            userRole: user.role.rawValue
                        )
                    }
                }
                // Show verification reminder for unverified sitters (with a brief delay for UI to settle)
                if user.role == .sitter && user.idVerified != true {
                    try? await Task.sleep(for: .seconds(2))
                    showVerificationReminder = true
                }

                // Prompt sitters to set up availability if not configured
                if user.role == .sitter {
                    let hasAvailability = user.availability?.values.contains(true) == true
                    if !hasAvailability {
                        isFirstAvailabilityPrompt = !hasPromptedAvailability
                        // Wait for verification alert to settle
                        try? await Task.sleep(for: .seconds(4))
                        showAvailabilityPrompt = true
                        hasPromptedAvailability = true
                    }
                }
            }
        }
        .onChange(of: authViewModel.state) { oldValue, newValue in
            // Dismiss splash once auth state is resolved and animation is done
            dismissSplashIfReady()
            // Keep premium override in sync with realtime profile updates
            if case .signedIn(let user) = newValue {
                SubscriptionManager.shared.updateOverrideStatus(from: user)
            }
            // When logging out (signedIn -> guest), clear any active shift state
            if case .signedIn = oldValue, case .guest = newValue {
                print("[RootView] User logged out. Clearing active shift state.")
                shiftManager.endShift()
                SubscriptionManager.shared.updateOverrideStatus(from: nil)
                Task {
                    await shiftManager.stopMonitoring()
                    await banManager.stopListening()
                    await badgeManager.stopListening()
                    await authViewModel.stopProfileListener()
                    await PushNotificationManager.shared.deactivateToken()

                    // End ALL remaining Live Activities (availability broadcast, parent request, etc.)
                    await endAllLiveActivities()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pushNotificationTapped)) { notification in
            guard let userInfo = notification.userInfo,
                  let type = userInfo["type"] as? String,
                  let data = userInfo["data"] as? [AnyHashable: Any] else { return }

            switch type {
            case "message":
                authViewModel.activeTab = 2 // Messages tab
                if let chatID = data["chat_id"] as? String {
                    authViewModel.activeChatID = chatID
                }
            case "booking", "booking_status":
                authViewModel.activeTab = 1 // Bookings tab
            case "new_sitter_nearby", "instant_availability":
                authViewModel.activeTab = 0 // Explorer tab — see available sitter
            case "job_listing", "parent_request":
                authViewModel.activeTab = 1 // Bookings tab (sitter sees parent requests here)
            case "support", "support_reply":
                authViewModel.activeTab = 4 // Profile tab → support
                if let ticketID = data["ticket_id"] as? String {
                    authViewModel.activeSupportTicketID = ticketID
                }
            case "subscription_gift":
                authViewModel.activeTab = 4 // Profile tab — subscription details
            default:
                break
            }
        }
    }

    // MARK: - Splash Dismiss

    private func dismissSplashIfReady() {
        guard splashAnimationDone, authViewModel.state != .unknown else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            showSplash = false
        }
    }

    // MARK: - Root ZStack

    private var rootZStack: some View {
        ZStack {
            mainContent
                .animation(.easeInOut(duration: 0.3), value: authStateKey)

            if AppearanceManager.shared.activeSitterMode.showAppWidget {
                shiftOverlay
            }

            InAppToastOverlay()

            bannedOverlay
            forceUpdateOverlay
            splashOverlay
        }
    }

    @ViewBuilder
    private var bannedOverlay: some View {
        if banManager.banStatus.isBanned {
            BannedUserView(
                banStatus: banManager.banStatus,
                onRefresh: {
                    if let authUID = currentUser?.authUserID {
                        await banManager.refresh(authUserID: authUID)
                    } else {
                        await banManager.checkIPBanOnly()
                    }
                },
                onLogout: {
                    await banManager.stopListening()
                    await authViewModel.signOut()
                }
            )
            .transition(.opacity)
            .zIndex(998)
        }
    }

    @ViewBuilder
    private var forceUpdateOverlay: some View {
        if case .forced(_, let version, let notes) = versionManager.updateType {
            ForceUpdateView(version: version, notes: notes) {
                versionManager.openAppStore()
            }
            .transition(.opacity)
            .zIndex(999)
        }
    }

    @ViewBuilder
    private var splashOverlay: some View {
        if showSplash {
            SplashView {
                splashAnimationDone = true
                dismissSplashIfReady()
            }
            .zIndex(1000)
        }
    }

    @ViewBuilder
    private var shiftDetailSheet: some View {
        if let booking = shiftManager.activeBooking,
           let user = currentUser {
            NavigationStack {
                BookingDetailView(
                    booking: booking,
                    userRole: user.role,
                    onAction: {
                        await shiftManager.checkForActiveShift(
                            userID: user.id,
                            userRole: user.role
                        )
                    }
                )
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Main Content

    @ViewBuilder
    private var mainContent: some View {
        switch authViewModel.state {
        case .unknown:
            LaunchLoadingView()

        case .signedOut:
            IntroView()
                .transition(.opacity)

        case .guest:
            MainTabView()
                .transition(.opacity)

        case .needsOnboarding(let authUserID, let email, let role):
            RoleSelectionView(authUserID: authUserID, authEmail: email, preselectedRole: role)
                .transition(.opacity)

        case .signedIn:
            MainTabView()
                .transition(.opacity)
        }
    }

    // MARK: - Shift Overlay

    private var shiftOverlay: some View {
        ActiveShiftOverlay(
            onTap: { showShiftDetail = true },
            onRequestCancel: { showEndRequestConfirm = true },
            onEndShift: { showEndShiftConfirm = true },
            onHide: { hideAppWidget() }
        )
    }

    private func hideAppWidget() {
        let current = AppearanceManager.shared.activeSitterMode
        // Remove app widget while preserving Dynamic Island if active
        switch current {
        case .both:
            AppearanceManager.shared.activeSitterMode = .dynamicIsland
        case .appWidget:
            AppearanceManager.shared.activeSitterMode = .off
        default:
            break
        }
    }

    // MARK: - Helpers

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }

    private var signedInUserID: String? {
        currentUser?.id
    }

    private var authStateKey: String {
        switch authViewModel.state {
        case .unknown: "unknown"
        case .signedOut: introSeen ? "signedOut" : "intro"
        case .guest: "guest"
        case .needsOnboarding: "needsOnboarding"
        case .signedIn: "signedIn"
        }
    }
}

// MARK: - Launch Loading

/// Shown while the app checks for an existing session.
/// Uses the Sandy Loading Lottie animation.
struct LaunchLoadingView: View {
    var body: some View {
        ZStack {
            Color.fsBackground.ignoresSafeArea()
            LottieAnimationView(name: "SandyLoading")
                .frame(width: 320, height: 320)
        }
    }
}

// MARK: - Shift Overlay Alerts Modifier

/// Extracted to reduce type-checker pressure in the main body.
private struct ShiftOverlayAlertsModifier: ViewModifier {
    @Binding var showEndRequestConfirm: Bool
    @Binding var showEndShiftConfirm: Bool
    let shiftManager: ShiftManager

    func body(content: Content) -> some View {
        content
            .alert("בקשה לסיום מוקדם", isPresented: $showEndRequestConfirm) {
                Button("שלח בקשה", role: .destructive) {
                    guard let booking = shiftManager.activeBooking else { return }
                    Task {
                        do {
                            let repo = BookingRepository()
                            try await repo.requestEnd(id: booking.id)
                        } catch {
                            print("[RootView] End request failed: \(error)")
                        }
                    }
                }
                Button("ביטול", role: .cancel) {}
            } message: {
                Text("הבייביסיטר יקבל התראה ויוכל לאשר או לדחות את הבקשה.")
            }
            .alert("סיום משמרת", isPresented: $showEndShiftConfirm) {
                Button("סיים", role: .destructive) {
                    guard let booking = shiftManager.activeBooking else { return }
                    Task {
                        do {
                            let repo = BookingRepository()
                            try await repo.markFinished(id: booking.id)
                            await MainActor.run { shiftManager.endShift() }
                        } catch {
                            print("[RootView] End shift failed: \(error)")
                        }
                    }
                }
                Button("ביטול", role: .cancel) {}
            } message: {
                Text("האם אתה בטוח שברצונך לסיים את המשמרת?")
            }
    }
}

// MARK: - Live Activity Cleanup

/// End all running Live Activities (availability broadcast, parent request).
/// Called on sign-out so no stale widgets remain.
/// Note: ShiftLiveActivity is already ended by `ShiftManager.endShift()`.
@MainActor
func endAllLiveActivities() async {
    // End availability broadcast Live Activities
    let availActivities = Activity<AvailabilityActivityAttributes>.activities
    if !availActivities.isEmpty {
        let finalState = AvailabilityActivityAttributes.ContentState(status: "הסתיים")
        let content = ActivityContent(state: finalState, staleDate: nil)
        for activity in availActivities {
            await activity.end(content, dismissalPolicy: .immediate)
        }
        print("[AppEntry] Ended \(availActivities.count) availability Live Activit(ies).")
    }

    // End parent request Live Activities
    let parentActivities = Activity<ParentRequestActivityAttributes>.activities
    if !parentActivities.isEmpty {
        let finalState = ParentRequestActivityAttributes.ContentState(status: "הסתיים")
        let content = ActivityContent(state: finalState, staleDate: nil)
        for activity in parentActivities {
            await activity.end(content, dismissalPolicy: .immediate)
        }
        print("[AppEntry] Ended \(parentActivities.count) parent request Live Activit(ies).")
    }
}

extension View {
    func shiftOverlayAlerts(
        showEndRequestConfirm: Binding<Bool>,
        showEndShiftConfirm: Binding<Bool>,
        shiftManager: ShiftManager
    ) -> some View {
        modifier(ShiftOverlayAlertsModifier(
            showEndRequestConfirm: showEndRequestConfirm,
            showEndShiftConfirm: showEndShiftConfirm,
            shiftManager: shiftManager
        ))
    }
}

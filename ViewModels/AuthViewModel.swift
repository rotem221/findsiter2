// AuthViewModel.swift
// Findsiter
//
// Drives the authentication UI: sign-in, sign-up, and session restoration.

import Foundation
import Observation
import AuthenticationServices
import Auth
import Supabase
#if os(iOS)
import UIKit
#endif

@Observable
@MainActor
final class AuthViewModel {

    // MARK: - Published State

    enum AuthState: Sendable, Equatable {
        case unknown      // App just launched; checking for existing session.
        case signedOut
        case guest        // Browsing without authentication (can see map).
        case needsOnboarding(authUserID: String, email: String?, role: UserRole?) // Authenticated but no profile completion yet.
        case signedIn(AppUser)
    }

    /// Whether the user is browsing as a guest (not authenticated).
    var isGuest: Bool {
        if case .guest = state { return true }
        return false
    }

    /// The currently authenticated user, if any.
    var currentUser: AppUser? {
        if case .signedIn(let user) = state { return user }
        return nil
    }
    
    /// Whether the user is fully authenticated.
    var isAuthenticated: Bool {
        if case .signedIn = state { return true }
        return false
    }

    /// Whether the user needs to complete onboarding.
    var needsOnboarding: Bool {
        if case .needsOnboarding = state { return true }
        return false
    }

    private(set) var state: AuthState = .unknown
    private(set) var isLoading = false
    var errorMessage: String?

    /// Used for deep-linking or programmed navigation to a specific chat.
    var activeChatID: String?

    /// Used by toast tap to switch to the correct tab programmatically.
    var activeTab: Int?

    /// Used by notification tap to open a specific booking (switch to Bookings tab and present detail).
    var activeBookingID: UUID?

    /// Used by verification reminder to open ID verification from the profile tab.
    var showIDVerificationFromReminder = false

    /// Used by availability prompt to navigate to the availability editor from the profile tab.
    var showAvailabilityFromPrompt = false

    /// Used by support toast/push to open a specific support ticket.
    var activeSupportTicketID: String?

    // Navigation & Multi-step state
    enum SignupStep { case form, verifyCode }
    enum ResetStep { case idle, email, code, newPassword }
    
    var signupStep: SignupStep = .form
    var resetStep: ResetStep = .idle
    
    // Form fields
    var email = ""
    var password = ""
    var confirmPassword = ""
    var termsAccepted = false
    
    // Recovery fields
    var resetEmail = ""
    var resetCode = ""
    var newPassword = ""
    var confirmNewPassword = ""
    
    // Timers & verification
    var resendTimer = 0
    var canResend = true
    
    // Legacy fields (kept for compatibility or future use in steppers)
    var name = ""
    var phone = ""
    var selectedRole: UserRole = .parent

    // MARK: - Realtime

    private var profileChannel: RealtimeChannelV2?

    // MARK: - Dependencies

    private let repository: AuthRepositoryProtocol

    init(repository: AuthRepositoryProtocol = AuthRepository()) {
        self.repository = repository
    }

    // MARK: - Session Restoration

    /// Called once at app launch to check for a persisted Keychain session.
    func restoreSession() async {
        do {
            let session = try await repository.currentSession()
            do {
                let user = try await repository.fetchUserByAuthID(session.user.id)
                if user.termsAccepted == true {
                    state = .signedIn(user)
                } else {
                    // User exists but hasn't finished onboarding
                    state = .needsOnboarding(
                        authUserID: user.authUserID ?? session.user.id.uuidString,
                        email: user.email ?? session.user.email,
                        role: user.role
                    )
                }
            } catch AuthError.profileNotFound {
                // User authenticated but has no parent/sitter record at all
                state = .needsOnboarding(
                    authUserID: session.user.id.uuidString,
                    email: session.user.email,
                    role: nil
                )
            }
        } catch {
            // If user has already seen intro (not first launch), go straight to guest map
            // and let MainTabView show the login drawer after 5 seconds.
            let introSeen = UserDefaults.standard.bool(forKey: "intro_seen")
            state = introSeen ? .guest : .signedOut
        }
    }

    // MARK: - Guest Mode

    /// Enter guest mode — allows browsing the map without authentication.
    func continueAsGuest() {
        state = .guest
    }

    // MARK: - Sign In

    func signIn() async {
        guard validate(isSignUp: false) else { return }
        isLoading = true
        errorMessage = nil

        do {
            let user = try await repository.signIn(email: email, password: password)
            if user.termsAccepted == true {
                state = .signedIn(user)
            } else {
                state = .needsOnboarding(
                    authUserID: user.authUserID ?? "",
                    email: user.email,
                    role: user.role
                )
            }
            clearForm()
        } catch AuthError.profileNotFound {
            // User exists in auth but not in parents/sitters → onboarding
            do {
                let session = try await repository.currentSession()
                state = .needsOnboarding(
                    authUserID: session.user.id.uuidString,
                    email: session.user.email,
                    role: nil
                )
                clearForm()
            } catch {
                errorMessage = error.localizedDescription
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    // MARK: - Sign Up

    func signUp() async {
        guard validate(isSignUp: true) else { return }
        isLoading = true
        errorMessage = nil

        do {
            // Roshaket Registration Flow:
            // 1. Auth SignUp only (NO profile insert — that happens during onboarding stepper)
            _ = try await repository.signUpAuthOnly(email: email, password: password)

            // 2. Sign Out immediately (Supabase often auto-signs in, but we want verification first)
            try? await repository.signOut()

            // 3. Request our custom email verification (via Resend)
            try await repository.requestEmailVerification(email: email, skipRateLimit: true)

            // 4. Move to verification step
            signupStep = .verifyCode
            startResendTimer()
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    func resendVerification() async {
        guard canResend else { return }
        isLoading = true
        do {
            try await repository.requestEmailVerification(email: email, skipRateLimit: false)
            startResendTimer()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func verifyEmailCode(code: String) async {
        isLoading = true
        errorMessage = nil
        do {
            // 1. Verify code via RPC
            let isValid = try await repository.verifyEmailCode(email: email, code: code)

            if isValid {
                // 2. Confirm verification in DB
                try await repository.confirmEmailVerification(email: email)

                // 3. Sign in — will throw profileNotFound for new users
                do {
                    let user = try await repository.signIn(email: email, password: password)
                    if user.termsAccepted == true {
                        state = .signedIn(user)
                    } else {
                        state = .needsOnboarding(
                            authUserID: user.authUserID ?? "",
                            email: user.email,
                            role: user.role
                        )
                    }
                    clearForm()
                } catch AuthError.profileNotFound {
                    let session = try await repository.currentSession()
                    state = .needsOnboarding(
                        authUserID: session.user.id.uuidString,
                        email: session.user.email,
                        role: nil
                    )
                    clearForm()
                }
            } else {
                errorMessage = "הקוד שגוי או שפג תוקפו."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func deleteAccount() async throws {
        try await repository.deleteAccount()
        await signOut()
    }
    
    // MARK: - Sign Out

    func signOut() async {
        // Deactivate push notification token before signing out
        await PushNotificationManager.shared.deactivateToken()

        do {
            try await repository.signOut()
        } catch {
            // Even if the network call fails, clear local state.
        }
        state = .guest
        clearForm()
    }

    // MARK: - Social Auth

    func signInWithApple(credential: ASAuthorizationAppleIDCredential) async {
        guard let idToken = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else {
            errorMessage = "לא ניתן לאמת את חשבון Apple."
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            let user = try await repository.signInWithIdToken(
                provider: .apple,
                idToken: idToken,
                nonce: nil
            )
            if user.termsAccepted == true {
                state = .signedIn(user)
            } else {
                state = .needsOnboarding(
                    authUserID: user.authUserID ?? "",
                    email: user.email,
                    role: user.role
                )
            }
            clearForm()
        } catch AuthError.profileNotFound {
            do {
                let session = try await repository.currentSession()
                state = .needsOnboarding(
                    authUserID: session.user.id.uuidString,
                    email: session.user.email,
                    role: nil
                )
                clearForm()
            } catch {
                errorMessage = "שגיאה בהתחברות עם Apple: \(error.localizedDescription)"
            }
        } catch {
            errorMessage = "שגיאה בהתחברות עם Apple: \(error.localizedDescription)"
        }

        isLoading = false
    }

    func signInWithGoogle() async {
        isLoading = true
        errorMessage = nil

        do {
            let oauthURL = try await repository.getOAuthSignInURL(provider: .google)

            #if os(iOS)
            // Use ASWebAuthenticationSession for in-app WebView
            let callbackURL = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                Task { @MainActor in
                    let session = ASWebAuthenticationSession(
                        url: oauthURL,
                        callbackURLScheme: "findsiter-app"
                    ) { callbackURL, error in
                        if let error {
                            continuation.resume(throwing: error)
                        } else if let callbackURL {
                            continuation.resume(returning: callbackURL)
                        } else {
                            continuation.resume(throwing: AuthError.signUpFailed)
                        }
                    }
                    session.prefersEphemeralWebBrowserSession = false
                    session.presentationContextProvider = WebAuthContextProvider.shared
                    session.start()
                }
            }

            // Handle the callback URL
            do {
                let user = try await repository.handleDeepLink(callbackURL)
                if user.termsAccepted == true {
                    state = .signedIn(user)
                } else {
                    state = .needsOnboarding(
                        authUserID: user.authUserID ?? "",
                        email: user.email,
                        role: user.role
                    )
                }
                clearForm()
            } catch AuthError.profileNotFound {
                let session = try await repository.currentSession()
                state = .needsOnboarding(
                    authUserID: session.user.id.uuidString,
                    email: session.user.email,
                    role: nil
                )
                clearForm()
            }
            #endif
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // User cancelled — silently ignore
        } catch {
            errorMessage = "שגיאה בהתחברות עם Google: \(error.localizedDescription)"
        }

        isLoading = false
    }

    /// Handles OAuth callback when returning from browser or when app is opened via the link (cold start) — same as Roshaket Linking + getInitialURL.
    func handleDeepLink(_ url: URL) async {
        guard url.scheme == "findsiter-app" else { return }
        // Avoid processing the same auth callback twice (e.g. from ASWebAuthenticationSession and onOpenURL).
        if case .signedIn = state, url.absoluteString.contains("auth/callback") {
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            let user = try await repository.handleDeepLink(url)
            if user.termsAccepted == true {
                state = .signedIn(user)
            } else {
                state = .needsOnboarding(
                    authUserID: user.authUserID ?? "",
                    email: user.email,
                    role: user.role
                )
            }
        } catch AuthError.profileNotFound {
            do {
                let session = try await repository.currentSession()
                state = .needsOnboarding(
                    authUserID: session.user.id.uuidString,
                    email: session.user.email,
                    role: nil
                )
            } catch {
                errorMessage = "שגיאה באימות ההתחברות: \(error.localizedDescription)"
            }
        } catch {
            errorMessage = "שגיאה באימות ההתחברות: \(error.localizedDescription)"
        }

        isLoading = false
    }

    // MARK: - Password Reset Flow

    func requestReset() async {
        guard !email.isEmpty else {
            errorMessage = "אנא הזן את כתובת האימייל שלך."
            return
        }
        
        isLoading = true
        errorMessage = nil
        do {
            try await repository.requestPasswordReset(email: email)
            resetEmail = email
            resetStep = .code
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func verifyResetCode() async {
        guard !resetCode.isEmpty else {
            errorMessage = "אנא הזן את קוד האימות."
            return
        }
        
        isLoading = true
        errorMessage = nil
        do {
            let isValid = try await repository.verifyResetCode(email: resetEmail, code: resetCode)
            if isValid {
                resetStep = .newPassword
            } else {
                errorMessage = "הקוד שגוי או שפג תוקפו."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func performResetPassword() async {
        guard newPassword == confirmNewPassword else {
            errorMessage = "הסיסמאות אינן תואמות."
            return
        }
        guard newPassword.count >= 6 else {
            errorMessage = "הסיסמה חייבת להכיל לפחות 6 תווים."
            return
        }
        
        isLoading = true
        errorMessage = nil
        do {
            try await repository.resetPassword(email: resetEmail, newPassword: newPassword)
            resetStep = .idle
            errorMessage = "הסיסמה שונתה בהצלחה. אנא התחבר עם הסיסמה החדשה."
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Onboarding Completion

    /// Called by onboarding stepper after the user profile is created in the DB.
    func completeOnboarding(user: AppUser) {
        state = .signedIn(user)
    }

    /// Called after editing the user profile to refresh the global auth state.
    func updateUser(_ user: AppUser) {
        state = .signedIn(user)
    }

    // MARK: - Profile Realtime Listener

    /// Subscribe to realtime changes on the current user's profile row.
    /// Updates availability, name, etc. in real-time across all views.
    func startProfileListener() async {
        guard let user = currentUser else { return }

        // Unsubscribe from any existing channel
        await stopProfileListener()

        let client = SupabaseClientFactory.shared
        let table = user.role == .parent ? "parents" : "sitters"
        let channel = client.realtimeV2.channel("profile_\(user.id)")

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: table,
            filter: "id=eq.\(user.id)"
        )

        await channel.subscribe()
        self.profileChannel = channel

        Task {
            for await change in changes {
                switch change {
                case .update(let action):
                    if var updatedUser = try? action.decodeRecord(as: AppUser.self, decoder: JSONDecoder()) {
                        updatedUser.role = user.role
                        self.state = .signedIn(updatedUser)
                    }
                default:
                    break
                }
            }
        }
    }

    /// Unsubscribe from profile realtime channel.
    func stopProfileListener() async {
        if let channel = profileChannel {
            await channel.unsubscribe()
            profileChannel = nil
        }
    }

    /// Resets the onboarding status to 'no role selected' (RoleSelectionView).
    /// Used when a user cancels onboarding on the first step to delete their skeleton profile.
    func resetOnboardingRole() {
        if case .needsOnboarding(let authUserID, let email, _) = state {
            state = .needsOnboarding(authUserID: authUserID, email: email, role: nil)
        }
    }

    // MARK: - Helpers

    private func validate(isSignUp: Bool) -> Bool {
        if email.trimmingCharacters(in: .whitespaces).isEmpty {
            errorMessage = "נא להזין כתובת אימייל."
            return false
        }
        if password.isEmpty {
            errorMessage = "נא להזין סיסמה."
            return false
        }
        
        if isSignUp {
            if password.count < 6 {
                errorMessage = "הסיסמה חייבת להכיל לפחות 6 תווים."
                return false
            }
            if password != confirmPassword {
                errorMessage = "הסיסמאות אינן תואמות."
                return false
            }
            if !termsAccepted {
                errorMessage = "יש לאשר את תנאי השימוש."
                return false
            }
        }
        
        return true
    }

    private func clearForm() {
        email = ""
        password = ""
        confirmPassword = ""
        termsAccepted = false
        resetEmail = ""
        resetCode = ""
        newPassword = ""
        confirmNewPassword = ""
        signupStep = .form
        resetStep = .idle
        name = ""
        phone = ""
        selectedRole = .parent
    }

    // MARK: - Timer Helpers

    private func startResendTimer() {
        canResend = false
        resendTimer = 60
        
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { timer in
            if self.resendTimer > 0 {
                self.resendTimer -= 1
            } else {
                self.canResend = true
                timer.invalidate()
            }
        }
    }

    /// Whether the auth prompt sheet should be shown (for guest actions).
    var showAuthPrompt = false

    #if DEBUG
    func setDebugState(_ newState: AuthState) {
        state = newState
    }
    #endif
}

// MARK: - ASWebAuthenticationSession Presentation Context

#if os(iOS)
/// Provides the presentation anchor for ASWebAuthenticationSession (Google OAuth WebView).
final class WebAuthContextProvider: NSObject, ASWebAuthenticationPresentationContextProviding {

    static let shared = WebAuthContextProvider()

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first,
              let window = windowScene.windows.first(where: \.isKeyWindow)
        else {
            return ASPresentationAnchor()
        }
        return window
    }
}
#endif

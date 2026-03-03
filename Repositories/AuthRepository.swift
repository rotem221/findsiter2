// AuthRepository.swift
// Findsiter
//
// Abstracts all Supabase Auth + profile operations.
// Uses the real `parents` and `sitters` tables from the Roshaket DB.

import Foundation
import Supabase
import Auth

protocol AuthRepositoryProtocol: Sendable {
    func signUp(email: String, password: String, name: String, phone: String, role: UserRole) async throws -> AppUser
    func signUpAuthOnly(email: String, password: String) async throws -> UUID
    func signIn(email: String, password: String) async throws -> AppUser
    func signOut() async throws
    func currentSession() async throws -> Session
    func fetchUserByAuthID(_ authUserID: UUID) async throws -> AppUser
    func deleteAccount() async throws

    // Profile creation (onboarding)
    func ensureSkeletonProfile(authUserID: String, email: String, role: UserRole) async throws
    func deleteSkeletonProfile(authUserID: String, role: UserRole) async throws
    func createParentProfile(authUserID: String, data: ParentOnboardingData) async throws -> AppUser
    func createSitterProfile(authUserID: String, data: SitterOnboardingData) async throws -> AppUser

    // Social Auth
    func signInWithIdToken(provider: OpenIDConnectCredentials.Provider, idToken: String, nonce: String?) async throws -> AppUser
    func getOAuthSignInURL(provider: Provider) async throws -> URL
    func handleDeepLink(_ url: URL) async throws -> AppUser

    // Email Verification & Password Reset
    func requestEmailVerification(email: String, skipRateLimit: Bool) async throws
    func verifyEmailCode(email: String, code: String) async throws -> Bool
    func confirmEmailVerification(email: String) async throws
    func checkEmailVerificationStatus(email: String) async throws -> Bool
    func requestPasswordReset(email: String) async throws
    func verifyResetCode(email: String, code: String) async throws -> Bool
    func resetPassword(email: String, newPassword: String) async throws

    // Profile Update
    func updateProfile(userID: String, role: UserRole, fields: [String: AnyJSON]) async throws -> AppUser

    // Duplicate Check
    func checkPhoneExists(phone: String, excludeAuthUserID: String?) async throws -> Bool
}

// MARK: - Onboarding Data Structures

struct ParentOnboardingData: Sendable {
    let firstName: String
    let lastName: String
    let email: String
    let phone: String
    let gender: String?
    let city: String?
    let address: String?
    let latitude: Double?
    let longitude: Double?
    let profileImageURL: String?
    let kids: [KidData]
}

struct KidData: Sendable {
    let name: String
    let age: String
    let gender: String?
    let allergies: String?
}

struct SitterOnboardingData: Sendable {
    let firstName: String
    let lastName: String
    let email: String
    let phone: String
    let birthdate: String?
    let gender: String?
    let city: String?
    let address: String?
    let latitude: Double?
    let longitude: Double?
    let experience: String?
    let minPrice: Double
    let maxPrice: Double
    let skills: [String]
    let bio: String?
    let profileImageURL: String?
    var idVerified: Bool = false
}

final class AuthRepository: AuthRepositoryProtocol {

    private let client: SupabaseClient
    private let resendApiKey = "re_VCM1pWQP_JKomNVYgwijjSSGqoHs1ayiU"

    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    // MARK: - Auth-Only Sign Up (no profile insert)

    func signUpAuthOnly(email: String, password: String) async throws -> UUID {
        let authResponse = try await client.auth.signUp(
            email: email,
            password: password
        )
        return authResponse.user.id
    }

    // MARK: - Authentication

    func signUp(email: String, password: String, name: String, phone: String, role: UserRole) async throws -> AppUser {
        let authResponse = try await client.auth.signUp(
            email: email,
            password: password
        )

        let authUserID = authResponse.user.id.uuidString

        // Insert into the correct table based on role.
        let insert: [String: String] = [
            "name": name,
            "email": email,
            "phone": phone,
            "auth_user_id": authUserID,
            "terms_accepted": "true"
        ]

        let table = role.tableName

        var user: AppUser = try await client
            .from(table)
            .insert(insert)
            .select()
            .single()
            .execute()
            .value

        user.role = role
        return user
    }

    func signIn(email: String, password: String) async throws -> AppUser {
        let session = try await client.auth.signIn(
            email: email,
            password: password
        )
        return try await fetchUserByAuthID(session.user.id)
    }

    func signOut() async throws {
        try await client.auth.signOut()
    }

    func currentSession() async throws -> Session {
        try await client.auth.session
    }

    // MARK: - Social Auth

    func signInWithIdToken(provider: OpenIDConnectCredentials.Provider, idToken: String, nonce: String?) async throws -> AppUser {
        let authResponse = try await client.auth.signInWithIdToken(
            credentials: .init(
                provider: provider,
                idToken: idToken,
                nonce: nonce
            )
        )
        return try await fetchUserByAuthID(authResponse.user.id)
    }

    func getOAuthSignInURL(provider: Provider) async throws -> URL {
        // Must match the URL scheme in Info.plist and Supabase Dashboard:
        // Auth → URL Configuration → Redirect URLs → add findsiter-app://auth/callback
        return try await client.auth.getOAuthSignInURL(
            provider: provider,
            redirectTo: URL(string: "findsiter-app://auth/callback")!
        )
    }

    /// Handles OAuth callback URL (Google etc.) — same pattern as Roshaket.
    /// Supports: fragment (#access_token=...) and query (?code=... or ?access_token=...).
    /// Called when returning from the browser (ASWebAuthenticationSession) or when app is opened via the link (cold start).
    /// Uses session(from:) so we await the session; handle() runs in background and would cause "Auth session missing".
    func handleDeepLink(_ url: URL) async throws -> AppUser {
        var urlToParse = url
        // Supabase may return tokens in the fragment (implicit) or query (PKCE/code).
        // iOS can strip the fragment when opening the app; convert fragment to query so the SDK can parse.
        if let fragment = url.fragment, fragment.contains("access_token") {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            components?.fragment = nil
            if let base = components?.url?.absoluteString {
                let separator = (base.contains("?") ? "&" : "?")
                urlToParse = URL(string: base + separator + fragment) ?? url
            }
        }
        // If tokens are already in query (?access_token=... or ?code=...), url is used as-is.

        // session(from:) awaits the OAuth callback processing; handle() is fire-and-forget and causes "Auth session missing".
        let session = try await client.auth.session(from: urlToParse)
        return try await fetchUserByAuthID(session.user.id)
    }

    // MARK: - Profile Lookup

    /// Searches both `parents` and `sitters` tables by auth_user_id.
    func fetchUserByAuthID(_ authUserID: UUID) async throws -> AppUser {
        let authID = authUserID.uuidString

        // Try parents first
        let parents: [AppUser] = try await client
            .from("parents")
            .select()
            .eq("auth_user_id", value: authID)
            .execute()
            .value

        if var parent = parents.first {
            parent.role = .parent
            return parent
        }

        // Then try sitters
        let sitters: [AppUser] = try await client
            .from("sitters")
            .select()
            .eq("auth_user_id", value: authID)
            .execute()
            .value

        if var sitter = sitters.first {
            sitter.role = .sitter
            return sitter
        }

        throw AuthError.profileNotFound
    }

    func deleteAccount() async throws {
        let user = try await currentSession().user
        try await client.rpc("delete_user_account", params: ["user_id_to_delete": user.id]).execute()
    }

    // MARK: - Skeleton Profiles

    func ensureSkeletonProfile(authUserID: String, email: String, role: UserRole) async throws {
        let table = role.tableName
        
        // Check if profile already exists
        let profiles: [AppUser] = try await client
            .from(table)
            .select()
            .eq("auth_user_id", value: authUserID)
            .execute()
            .value
        
        if profiles.isEmpty {
            // Create skeleton record
            let insert: [String: AnyJSON] = [
                "auth_user_id": .string(authUserID),
                "email": .string(email.lowercased().trimmingCharacters(in: .whitespaces)),
                "name": .string(""),
                "phone": .string(""),
                "terms_accepted": .bool(false)
            ]
            
            try await client
                .from(table)
                .insert(insert)
                .execute()
        }
    }

    func deleteSkeletonProfile(authUserID: String, role: UserRole) async throws {
        let table = role.tableName
        
        // If it's a parent, we should also delete kids
        if role == .parent {
            let parents: [AppUser] = try await client
                .from("parents")
                .select("id")
                .eq("auth_user_id", value: authUserID)
                .execute()
                .value
            
            if let parent = parents.first {
                try await client
                    .from("kids")
                    .delete()
                    .eq("parent_id", value: parent.id)
                    .execute()
            }
        }
        
        try await client
            .from(table)
            .delete()
            .eq("auth_user_id", value: authUserID)
            .execute()
    }

    // MARK: - Profile Creation (Onboarding)

    func createParentProfile(authUserID: String, data: ParentOnboardingData) async throws -> AppUser {
        let fullName = "\(data.firstName) \(data.lastName)"

        let insert: [String: AnyJSON] = [
            "name": .string(fullName),
            "email": .string(data.email.lowercased().trimmingCharacters(in: .whitespaces)),
            "phone": .string(data.phone.trimmingCharacters(in: .whitespaces)),
            "gender": data.gender.map { .string($0) } ?? .null,
            "city": data.city.map { .string($0) } ?? .null,
            "address": data.address.map { .string($0) } ?? .null,
            "profile_image_url": data.profileImageURL.map { .string($0) } ?? .null,
            "auth_user_id": .string(authUserID),
            "terms_accepted": .bool(true)
        ]

        var user: AppUser = try await client
            .from("parents")
            .upsert(insert, onConflict: "auth_user_id")
            .select()
            .single()
            .execute()
            .value

        user.role = .parent

        // Insert kids
        for kid in data.kids {
            let trimmedAllergies = kid.allergies?.trimmingCharacters(in: .whitespaces) ?? ""
            let kidInsert: [String: AnyJSON] = [
                "parent_id": .string(user.id),
                "name": .string(kid.name.trimmingCharacters(in: .whitespaces)),
                "age": .string(kid.age),
                "gender": kid.gender.map { .string($0) } ?? .null,
                "allergies": trimmedAllergies.isEmpty ? .null : .string(trimmedAllergies)
            ]
            try await client.from("kids").insert(kidInsert).execute()
        }

        return user
    }

    func createSitterProfile(authUserID: String, data: SitterOnboardingData) async throws -> AppUser {
        let fullName = "\(data.firstName) \(data.lastName)"

        let skillsJSON = try JSONEncoder().encode(data.skills)
        let skillsString = String(data: skillsJSON, encoding: .utf8) ?? "[]"

        let insert: [String: AnyJSON] = [
            "name": .string(fullName),
            "email": .string(data.email.lowercased().trimmingCharacters(in: .whitespaces)),
            "phone": .string(data.phone.trimmingCharacters(in: .whitespaces)),
            "birthdate": data.birthdate.map { .string($0) } ?? .null,
            "gender": data.gender.map { .string($0) } ?? .null,
            "city": data.city.map { .string($0) } ?? .null,
            "address": data.address.map { .string($0) } ?? .null,
            "experience": data.experience.map { .string($0) } ?? .null,
            "min_price": .double(data.minPrice),
            "max_price": .double(data.maxPrice),
            "skills": .array(data.skills.map { .string($0) }),
            "bio": data.bio.map { .string($0) } ?? .null,
            "profile_image_url": data.profileImageURL.map { .string($0) } ?? .null,
            "id_verified": .bool(data.idVerified),
            "auth_user_id": .string(authUserID),
            "terms_accepted": .bool(true)
        ]

        var user: AppUser = try await client
            .from("sitters")
            .upsert(insert, onConflict: "auth_user_id")
            .select()
            .single()
            .execute()
            .value

        user.role = .sitter
        return user
    }

    // MARK: - Email Verification & Password Reset Implementation

    func requestEmailVerification(email: String, skipRateLimit: Bool) async throws {
        // In Roshaket, skipRateLimit check happens on client, then we call RPC.
        // If !skipRateLimit, we'd check against a local rate limiter, but for now we'll assume valid.
        
        struct RequestResponse: Decodable {
            let code: String?
        }
        
        let response: RequestResponse = try await client.rpc("request_email_verification", params: ["user_email": email.lowercased().trimmingCharacters(in: .whitespaces)]).execute().value
        
        if let code = response.code {
            try await sendVerificationEmail(email: email, code: code)
        }
    }

    func verifyEmailCode(email: String, code: String) async throws -> Bool {
        struct VerifyResponse: Decodable {
            let valid: Bool
            let email: String?
        }
        
        let response: VerifyResponse = try await client.rpc("verify_email_code", params: [
            "user_email": email.lowercased().trimmingCharacters(in: .whitespaces),
            "user_code": code.trimmingCharacters(in: .whitespaces)
        ]).execute().value
        
        return response.valid
    }

    func confirmEmailVerification(email: String) async throws {
        try await client.rpc("confirm_email_verification", params: ["user_email": email.lowercased().trimmingCharacters(in: .whitespaces)]).execute()
    }

    func checkEmailVerificationStatus(email: String) async throws -> Bool {
        struct StatusResponse: Decodable {
            let verified: Bool
        }
        
        let response: StatusResponse = try await client.rpc("check_email_verified", params: ["user_email": email.lowercased().trimmingCharacters(in: .whitespaces)]).execute().value
        
        return response.verified
    }

    func requestPasswordReset(email: String) async throws {
        struct RequestResponse: Decodable {
            let code: String?
        }
        
        let response: RequestResponse = try await client.rpc("request_password_reset", params: ["user_email": email.lowercased().trimmingCharacters(in: .whitespaces)]).execute().value
        
        if let code = response.code {
            try await sendResetEmail(email: email, code: code)
        }
    }

    func verifyResetCode(email: String, code: String) async throws -> Bool {
        struct VerifyResponse: Decodable {
            let valid: Bool
            let email: String?
        }
        
        let response: VerifyResponse = try await client.rpc("verify_reset_code", params: [
            "user_email": email.lowercased().trimmingCharacters(in: .whitespaces),
            "user_code": code.trimmingCharacters(in: .whitespaces)
        ]).execute().value
        
        return response.valid
    }

    func resetPassword(email: String, newPassword: String) async throws {
        try await client.rpc("reset_user_password", params: [
            "user_email": email.lowercased().trimmingCharacters(in: .whitespaces),
            "new_password": newPassword
        ]).execute()
    }

    // MARK: - Email Sending Helpers (Resend API)

    private func sendVerificationEmail(email: String, code: String) async throws {
        let subject = "אימות כתובת אימייל - FindSiter"
        let html = """
        <!DOCTYPE html>
        <html dir="rtl" lang="he">
        <body style="font-family: sans-serif; background-color: #f5f5f7; padding: 20px;">
            <div style="max-width: 600px; margin: 0 auto; background: #fff; border-radius: 12px; overflow: hidden; box-shadow: 0 4px 12px rgba(0,0,0,0.1);">
                <div style="background: #171d23; padding: 30px; text-align: center;">
                    <img src="https://i.ibb.co/Zzq3kKsg/logolight.png" alt="FindSiter" style="width: 200px;">
                </div>
                <div style="padding: 40px; text-align: center;">
                    <h2 style="color: #171d23;">אימות כתובת אימייל</h2>
                    <p style="color: #6b7280;">הזן את קוד האימות באפליקציה כדי להשלים את ההרשמה.</p>
                    <div style="background: #f3f4f6; border-radius: 12px; padding: 20px; margin: 30px 0; font-size: 32px; font-weight: bold; letter-spacing: 8px; color: #ff0052;">
                        \(code)
                    </div>
                    <p style="color: #9ca3af; font-size: 12px;">הקוד תקף ל-10 דקות בלבד.</p>
                </div>
            </div>
        </body>
        </html>
        """
        try await sendResendEmail(to: email, subject: subject, html: html)
    }

    private func sendResetEmail(email: String, code: String) async throws {
        let subject = "איפוס סיסמה - FindSiter"
        let html = """
        <!DOCTYPE html>
        <html dir="rtl" lang="he">
        <body style="font-family: sans-serif; background-color: #f5f5f7; padding: 20px;">
            <div style="max-width: 600px; margin: 0 auto; background: #fff; border-radius: 12px; overflow: hidden; box-shadow: 0 4px 12px rgba(0,0,0,0.1);">
                <div style="background: #171d23; padding: 30px; text-align: center;">
                    <img src="https://i.ibb.co/Zzq3kKsg/logolight.png" alt="FindSiter" style="width: 200px;">
                </div>
                <div style="padding: 40px; text-align: center;">
                    <h2 style="color: #171d23;">איפוס סיסמה</h2>
                    <p style="color: #6b7280;">הזן את קוד האימות באפליקציה כדי לאפס את סיסמתך.</p>
                    <div style="background: #f3f4f6; border-radius: 12px; padding: 20px; margin: 30px 0; font-size: 32px; font-weight: bold; letter-spacing: 8px; color: #ff0052;">
                        \(code)
                    </div>
                    <p style="color: #9ca3af; font-size: 12px;">הקוד תקף ל-10 דקות בלבד.</p>
                </div>
            </div>
        </body>
        </html>
        """
        try await sendResendEmail(to: email, subject: subject, html: html)
    }

    private func sendResendEmail(to: String, subject: String, html: String) async throws {
        let url = URL(string: "https://api.resend.com/emails")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("Bearer \(resendApiKey)", forHTTPHeaderField: "Authorization")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body: [String: Any] = [
            "from": "FindSiter <noreply@findsiter.com>",
            "to": [to],
            "subject": subject,
            "html": html
        ]
        
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (_, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw AuthError.signUpFailed // Generic error for now
        }
    }

    // MARK: - Profile Update

    func updateProfile(userID: String, role: UserRole, fields: [String: AnyJSON]) async throws -> AppUser {
        var user: AppUser = try await client
            .from(role.tableName)
            .update(fields)
            .eq("id", value: userID)
            .select()
            .single()
            .execute()
            .value
        user.role = role
        return user
    }

    // MARK: - Duplicate Check

    func checkPhoneExists(phone: String, excludeAuthUserID: String?) async throws -> Bool {
        let cleanPhone = phone.trimmingCharacters(in: .whitespaces)
        guard !cleanPhone.isEmpty else { return false }

        // Check parents table
        let parents: [AppUser] = try await client
            .from("parents")
            .select("id, auth_user_id")
            .eq("phone", value: cleanPhone)
            .execute()
            .value

        for parent in parents {
            if let exclude = excludeAuthUserID, parent.authUserID == exclude { continue }
            return true
        }

        // Check sitters table
        let sitters: [AppUser] = try await client
            .from("sitters")
            .select("id, auth_user_id")
            .eq("phone", value: cleanPhone)
            .execute()
            .value

        for sitter in sitters {
            if let exclude = excludeAuthUserID, sitter.authUserID == exclude { continue }
            return true
        }

        return false
    }
}

// MARK: - Auth Errors

enum AuthError: LocalizedError {
    case signUpFailed
    case sessionExpired
    case profileNotFound
    case permissionDenied

    var errorDescription: String? {
        switch self {
        case .signUpFailed:
            "ההרשמה נכשלה. נסה שוב."
        case .sessionExpired:
            "פג תוקף ההתחברות. אנא התחבר מחדש."
        case .profileNotFound:
            "לא ניתן לטעון את הפרופיל."
        case .permissionDenied:
            "אין לך הרשאה לבצע פעולה זו."
        }
    }
}

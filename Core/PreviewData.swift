// PreviewData.swift
// Findsiter

import Foundation
import CoreLocation
import Supabase
import Auth

struct PreviewData {

    static let mockSitter1: AppUser = {
        var user = AppUser(
            id: "mock-sitter-1",
            name: "נועה כהן",
            email: "noa@example.com",
            phone: "050-1234567",
            termsAccepted: true
        )
        user.role = .sitter
        user.city = "תל אביב"
        user.bio = "בייביסיטר מנוסה עם הסמכת עזרה ראשונה. אוהבת ילדים ובעלת 5 שנות ניסיון."
        user.experience = "5+"
        user.minPrice = 50
        user.maxPrice = 80
        user.skills = ["עזרה ראשונה", "בישול", "עזרה בשיעורי בית", "יצירה"]
        user.idVerified = true
        user.subscriptionActive = true
        user.rating = 4.9
        user.reviewCount = 12
        user.availability = [
            "sunday_morning": true, "sunday_afternoon": true, "sunday_evening": false, "sunday_night": false,
            "monday_morning": true, "monday_afternoon": true, "monday_evening": true, "monday_night": false,
            "tuesday_morning": false, "tuesday_afternoon": true, "tuesday_evening": true, "tuesday_night": false,
            "wednesday_morning": true, "wednesday_afternoon": false, "wednesday_evening": true, "wednesday_night": false,
            "thursday_morning": true, "thursday_afternoon": true, "thursday_evening": false, "thursday_night": false,
            "friday_morning": false, "friday_afternoon": false, "friday_evening": true, "friday_night": true,
            "saturday_morning": false, "saturday_afternoon": false, "saturday_evening": true, "saturday_night": true
        ]
        return user
    }()

    static let mockSitter2: AppUser = {
        var user = AppUser(
            id: "mock-sitter-2",
            name: "דנה לוי",
            email: "dana@example.com",
            phone: "052-7654321",
            termsAccepted: true
        )
        user.role = .sitter
        user.city = "הרצליה"
        user.bio = "אמינה ומהנה. זמינה בסופי שבוע."
        user.experience = "1-2"
        user.minPrice = 40
        user.maxPrice = 60
        user.skills = ["משחקים", "שחייה"]
        user.idVerified = false
        user.rating = 4.5
        user.reviewCount = 8
        user.availability = [
            "sunday_morning": false, "sunday_afternoon": false, "sunday_evening": true, "sunday_night": true,
            "monday_morning": false, "monday_afternoon": false, "monday_evening": true, "monday_night": false,
            "tuesday_morning": false, "tuesday_afternoon": false, "tuesday_evening": false, "tuesday_night": false,
            "wednesday_morning": false, "wednesday_afternoon": true, "wednesday_evening": true, "wednesday_night": false,
            "thursday_morning": false, "thursday_afternoon": false, "thursday_evening": true, "thursday_night": true,
            "friday_morning": true, "friday_afternoon": true, "friday_evening": false, "friday_night": false,
            "saturday_morning": true, "saturday_afternoon": true, "saturday_evening": false, "saturday_night": false
        ]
        return user
    }()

    static let mockParent: AppUser = {
        var user = AppUser(
            id: "mock-parent-1",
            name: "יעל שמעוני",
            email: "yael@example.com",
            phone: "054-9876543",
            termsAccepted: true
        )
        user.role = .parent
        user.city = "רמת גן"
        return user
    }()

    static var sitters: [AppUser] {
        [mockSitter1, mockSitter2]
    }
}

final class MockSitterRepository: SitterRepositoryProtocol, @unchecked Sendable {
    func fetchSitters(city: String?) async throws -> [AppUser] {
        // Simulate network delay
        try? await Task.sleep(nanoseconds: 500_000_000)
        if let city, !city.isEmpty {
            return PreviewData.sitters.filter { $0.city == city }
        }
        return PreviewData.sitters
    }

    func fetchAllSitters() async throws -> [AppUser] {
        try await fetchSitters(city: nil)
    }

    func fetchSitter(id: String) async throws -> AppUser {
        if let user = PreviewData.sitters.first(where: { $0.id == id }) {
            return user
        }
        throw NSError(domain: "Mock", code: 404)
    }

    func fetchParent(id: String) async throws -> AppUser {
        return PreviewData.mockParent
    }

    func fetchImmediateAvailability() async throws -> [JobListing] {
        return []
    }
}

final class MockAuthRepository: AuthRepositoryProtocol, @unchecked Sendable {
    func signUp(email: String, password: String, name: String, phone: String, role: UserRole) async throws -> AppUser {
        return PreviewData.mockSitter1
    }

    func signUpAuthOnly(email: String, password: String) async throws -> UUID {
        return UUID()
    }

    func signIn(email: String, password: String) async throws -> AppUser {
        return PreviewData.mockSitter1
    }

    func signOut() async throws {}

    func currentSession() async throws -> Session {
        throw AuthError.sessionExpired
    }

    func fetchUserByAuthID(_ authUserID: UUID) async throws -> AppUser {
        return PreviewData.mockSitter1
    }

    func deleteAccount() async throws {}

    func createParentProfile(authUserID: String, data: ParentOnboardingData) async throws -> AppUser {
        return PreviewData.mockParent
    }

    func createSitterProfile(authUserID: String, data: SitterOnboardingData) async throws -> AppUser {
        return PreviewData.mockSitter1
    }

    func ensureSkeletonProfile(authUserID: String, email: String, role: UserRole) async throws {}
    func deleteSkeletonProfile(authUserID: String, role: UserRole) async throws {}

    func signInWithIdToken(provider: OpenIDConnectCredentials.Provider, idToken: String, nonce: String?) async throws -> AppUser {
        return PreviewData.mockSitter1
    }

    func getOAuthSignInURL(provider: Provider) async throws -> URL {
        return URL(string: "https://example.com")!
    }

    func handleDeepLink(_ url: URL) async throws -> AppUser {
        return PreviewData.mockSitter1
    }

    func requestEmailVerification(email: String, skipRateLimit: Bool) async throws {}
    func verifyEmailCode(email: String, code: String) async throws -> Bool { return true }
    func confirmEmailVerification(email: String) async throws {}
    func checkEmailVerificationStatus(email: String) async throws -> Bool { return true }
    func requestPasswordReset(email: String) async throws {}
    func verifyResetCode(email: String, code: String) async throws -> Bool { return true }
    func resetPassword(email: String, newPassword: String) async throws {}

    func updateProfile(userID: String, role: UserRole, fields: [String: AnyJSON]) async throws -> AppUser {
        return role == .sitter ? PreviewData.mockSitter1 : PreviewData.mockParent
    }

    func checkPhoneExists(phone: String, excludeAuthUserID: String?) async throws -> Bool {
        return false
    }
}

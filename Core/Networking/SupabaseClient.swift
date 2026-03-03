// SupabaseClient.swift
// Findsiter
//
// Singleton Supabase client configured with Keychain-backed
// session storage for secure token persistence.
// Connected to the production Roshaket Supabase project.

import Foundation
import Supabase

/// Central access point for the Supabase backend.
enum SupabaseClientFactory {

    // MARK: - Configuration (Production Roshaket DB)

    private static let projectURL = URL(string: "https://yvrceukiwbbswrqrakek.supabase.co")!
    private static let anonKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Inl2cmNldWtpd2Jic3dycXJha2VrIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjI2MjMzODgsImV4cCI6MjA3ODE5OTM4OH0.td2IX7WT5p9vTQjpDK_x45F-X_ihxLU7sSVcf8RZkvs"

    // MARK: - Shared Client

    /// The single, app-wide `SupabaseClient` instance.
    /// Session tokens are persisted in the Keychain via `KeychainAuthStorage`.
    static let shared: SupabaseClient = {
        SupabaseClient(
            supabaseURL: projectURL,
            supabaseKey: anonKey,
            options: .init(
                auth: .init(
                    storage: KeychainAuthStorage(),
                    emitLocalSessionAsInitialSession: true
                )
            )
        )
    }()
}

// MARK: - Keychain-backed Auth Storage

/// Bridges Supabase's `AuthLocalStorage` protocol to our `KeychainManager`,
/// ensuring refresh tokens never touch UserDefaults.
final class KeychainAuthStorage: AuthLocalStorage, Sendable {

    private let keychain = KeychainManager.shared

    func store(key: String, value: Data) throws {
        try keychain.save(value, for: key)
    }

    func retrieve(key: String) throws -> Data? {
        do {
            return try keychain.load(key: key)
        } catch KeychainError.itemNotFound {
            return nil
        }
    }

    func remove(key: String) throws {
        try keychain.delete(key: key)
    }
}

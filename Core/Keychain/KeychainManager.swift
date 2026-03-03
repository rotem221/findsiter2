// KeychainManager.swift
// Findsiter
//
// Thin wrapper around Security.framework for storing
// Supabase auth sessions in the iOS Keychain.

import Foundation
import Security

enum KeychainError: LocalizedError {
    case encodingFailed
    case decodingFailed
    case unexpectedStatus(OSStatus)
    case itemNotFound

    var errorDescription: String? {
        switch self {
        case .encodingFailed:
            "Failed to encode data for Keychain storage."
        case .decodingFailed:
            "Failed to decode data from Keychain."
        case .unexpectedStatus(let status):
            "Keychain operation failed with status: \(status)."
        case .itemNotFound:
            "Requested item was not found in the Keychain."
        }
    }
}

/// Thread-safe Keychain accessor.
/// All methods are synchronous — call from a background context if needed.
final class KeychainManager: Sendable {

    static let shared = KeychainManager()

    private let service = Bundle.main.bundleIdentifier ?? "com.findsiter.app"

    private init() {}

    // MARK: - Public API

    func save(_ data: Data, for key: String) throws {
        // Delete any existing item first to avoid duplication errors.
        try? delete(key: key)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    func save<T: Encodable>(_ value: T, for key: String) throws {
        let data = try JSONEncoder().encode(value)
        try save(data, for: key)
    }

    func load(key: String) throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess, let data = result as? Data else {
            if status == errSecItemNotFound {
                throw KeychainError.itemNotFound
            }
            throw KeychainError.unexpectedStatus(status)
        }

        return data
    }

    func load<T: Decodable>(key: String, as type: T.Type) throws -> T {
        let data = try load(key: key)
        return try JSONDecoder().decode(type, from: data)
    }

    func delete(key: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}

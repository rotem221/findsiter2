// InstantAvailabilityRepository.swift
// Findsiter
//
// CRUD for the `instant_availability` table.
// Sitters publish broadcasts; parents read active ones.

import Foundation
import Supabase

protocol InstantAvailabilityRepositoryProtocol: Sendable {
    func fetchActive(city: String?) async throws -> [InstantAvailability]
    func fetchBySitter(sitterID: String) async throws -> InstantAvailability?
    func fetchHistory(sitterID: String) async throws -> [InstantAvailability]
    func publish(_ insert: InstantAvailabilityInsert) async throws -> InstantAvailability
    func cancel(id: String) async throws
    func deleteBroadcast(id: String) async throws
}

final class InstantAvailabilityRepository: InstantAvailabilityRepositoryProtocol {

    private let client: SupabaseClient

    private static let joinSelect = "*, sitter:sitters(name, profile_image_url, rating)"

    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    // MARK: - Fetch Active

    func fetchActive(city: String?) async throws -> [InstantAvailability] {
        // RLS policy enforces `expires_at > now()` server-side,
        // so no client-side date filter needed (avoids device-clock issues).
        var query = client
            .from("instant_availability")
            .select(Self.joinSelect)

        if let city, !city.isEmpty {
            query = query.eq("city", value: city)
        }

        return try await query
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    // MARK: - Fetch by Sitter

    func fetchBySitter(sitterID: String) async throws -> InstantAvailability? {
        // RLS policy enforces `expires_at > now()` server-side.
        let results: [InstantAvailability] = try await client
            .from("instant_availability")
            .select("*")
            .eq("sitter_id", value: sitterID)
            .order("created_at", ascending: false)
            .limit(1)
            .execute()
            .value

        return results.first
    }

    // MARK: - Fetch History

    /// Fetch all broadcasts (including expired) for the given sitter.
    func fetchHistory(sitterID: String) async throws -> [InstantAvailability] {
        return try await client
            .from("instant_availability")
            .select("*")
            .eq("sitter_id", value: sitterID)
            .order("created_at", ascending: false)
            .limit(50)
            .execute()
            .value
    }

    // MARK: - Publish

    func publish(_ insert: InstantAvailabilityInsert) async throws -> InstantAvailability {
        return try await client
            .from("instant_availability")
            .insert(insert)
            .select("*")
            .single()
            .execute()
            .value
    }

    // MARK: - Cancel

    func cancel(id: String) async throws {
        try await client
            .from("instant_availability")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    // MARK: - Delete

    func deleteBroadcast(id: String) async throws {
        try await client
            .from("instant_availability")
            .delete()
            .eq("id", value: id)
            .execute()
    }
}

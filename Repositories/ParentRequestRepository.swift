// ParentRequestRepository.swift
// Findsiter
//
// CRUD for the `parent_requests` table.
// Parents publish "looking for sitter" requests; sitters read active ones.
// Mirrors InstantAvailabilityRepository pattern.

import Foundation
import Supabase

protocol ParentRequestRepositoryProtocol: Sendable {
    func fetchActive(city: String?) async throws -> [ParentRequest]
    func fetchByParent(parentID: String) async throws -> ParentRequest?
    func fetchHistory(parentID: String) async throws -> [ParentRequest]
    func publish(_ insert: ParentRequestInsert) async throws -> ParentRequest
    func cancel(id: String) async throws
}

final class ParentRequestRepository: ParentRequestRepositoryProtocol {

    private let client: SupabaseClient

    private static let joinSelect = "*, parent:parents(name, profile_image_url)"

    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    // MARK: - Fetch Active

    /// Fetch all active (non-expired) parent requests, optionally filtered by city.
    /// Joins parent name + image for sitter-side display.
    func fetchActive(city: String?) async throws -> [ParentRequest] {
        let now = ISO8601DateFormatter().string(from: Date())

        var query = client
            .from("parent_requests")
            .select(Self.joinSelect)
            .gt("expires_at", value: now)

        if let city, !city.isEmpty {
            query = query.eq("city", value: city)
        }

        return try await query
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    // MARK: - Fetch by Parent

    /// Fetch the current parent's active (non-expired) request, if any.
    func fetchByParent(parentID: String) async throws -> ParentRequest? {
        let now = ISO8601DateFormatter().string(from: Date())

        let results: [ParentRequest] = try await client
            .from("parent_requests")
            .select("*")
            .eq("parent_id", value: parentID)
            .gt("expires_at", value: now)
            .order("created_at", ascending: false)
            .limit(1)
            .execute()
            .value

        return results.first
    }

    // MARK: - Fetch History

    /// Fetch all requests (including expired) for the given parent.
    func fetchHistory(parentID: String) async throws -> [ParentRequest] {
        return try await client
            .from("parent_requests")
            .select("*")
            .eq("parent_id", value: parentID)
            .order("created_at", ascending: false)
            .limit(50)
            .execute()
            .value
    }

    // MARK: - Publish

    func publish(_ insert: ParentRequestInsert) async throws -> ParentRequest {
        return try await client
            .from("parent_requests")
            .insert(insert)
            .select("*")
            .single()
            .execute()
            .value
    }

    // MARK: - Cancel

    func cancel(id: String) async throws {
        try await client
            .from("parent_requests")
            .delete()
            .eq("id", value: id)
            .execute()
    }
}

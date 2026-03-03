// BlockRepository.swift
// Findsiter
//
// Data access layer for blocked users.
// Queries the `blocked_users` table in Supabase.
// This is an admin-level block table — users are blocked by admins.
// Actual columns: id, user_id, user_type, user_name, user_email,
//   reason, reason_code, blocked_by_admin_id, blocked_by_admin_name,
//   block_end_date, is_permanent, ip_banned, created_at, updated_at

import Foundation
import Supabase

protocol BlockRepositoryProtocol: Sendable {
    /// Fetch IDs of all admin-blocked users (for hiding from the explorer map).
    func fetchBlockedUserIDs() async throws -> [String]
}

final class BlockRepository: BlockRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    // MARK: - Fetch Blocked User IDs

    /// Returns IDs of all users that are currently admin-blocked.
    /// Used by ExplorerViewModel to hide them from the map/list.
    func fetchBlockedUserIDs() async throws -> [String] {
        struct IDRow: Decodable { let user_id: String }
        let rows: [IDRow] = try await client
            .from("blocked_users")
            .select("user_id")
            .execute()
            .value
        return rows.map(\.user_id)
    }
}

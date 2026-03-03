// FavoriteRepository.swift
// Findsiter
//
// Data access layer for favorites CRUD.
// Queries the `favorites` table in the Roshaket Supabase DB.

import Foundation
import Supabase

protocol FavoriteRepositoryProtocol: Sendable {
    /// Fetch all favorites for a parent (with joined sitter data).
    func fetchFavorites(parentID: String) async throws -> [Favorite]

    /// Fetch all parents who favorited a sitter (with joined parent data).
    func fetchFavoritesBySitter(sitterID: String) async throws -> [Favorite]

    /// Check if a specific sitter is favorited by a parent.
    func isFavorited(parentID: String, sitterID: String) async throws -> Bool

    /// Add a sitter to favorites.
    func addFavorite(parentID: String, sitterID: String) async throws -> Favorite

    /// Remove a sitter from favorites.
    func removeFavorite(parentID: String, sitterID: String) async throws
}

final class FavoriteRepository: FavoriteRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    // MARK: - Fetch

    func fetchFavorites(parentID: String) async throws -> [Favorite] {
        let favorites: [Favorite] = try await client
            .from("favorites")
            .select("*, sitter:sitters(name, profile_image_url, city)")
            .eq("parent_id", value: parentID)
            .order("created_at", ascending: false)
            .execute()
            .value

        return favorites
    }

    func fetchFavoritesBySitter(sitterID: String) async throws -> [Favorite] {
        let favorites: [Favorite] = try await client
            .from("favorites")
            .select("*, parent:parents(name, profile_image_url, city)")
            .eq("sitter_id", value: sitterID)
            .order("created_at", ascending: false)
            .execute()
            .value

        return favorites
    }

    // MARK: - Check

    func isFavorited(parentID: String, sitterID: String) async throws -> Bool {
        let count: Int = try await client
            .from("favorites")
            .select("id", head: true, count: .exact)
            .eq("parent_id", value: parentID)
            .eq("sitter_id", value: sitterID)
            .execute()
            .count ?? 0

        return count > 0
    }

    // MARK: - Add

    func addFavorite(parentID: String, sitterID: String) async throws -> Favorite {
        let insert = FavoriteInsert(parentID: parentID, sitterID: sitterID)

        let favorite: Favorite = try await client
            .from("favorites")
            .insert(insert)
            .select("*, sitter:sitters(name, profile_image_url, city)")
            .single()
            .execute()
            .value

        return favorite
    }

    // MARK: - Remove

    func removeFavorite(parentID: String, sitterID: String) async throws {
        try await client
            .from("favorites")
            .delete()
            .eq("parent_id", value: parentID)
            .eq("sitter_id", value: sitterID)
            .execute()
    }
}

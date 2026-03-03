// ReviewRepository.swift
// Findsiter
//
// Data access layer for reviews CRUD.
// Queries the `reviews` table in the Roshaket Supabase DB.

import Foundation
import Supabase

protocol ReviewRepositoryProtocol: Sendable {
    /// Fetch all reviews written by a specific parent (with joined sitter data).
    func fetchReviewsByParent(parentID: String) async throws -> [Review]

    /// Fetch all reviews received by a specific sitter (with joined parent data).
    func fetchReviewsBySitter(sitterID: String) async throws -> [Review]

    /// Create a new review.
    func createReview(_ insert: ReviewInsert) async throws -> Review
}

final class ReviewRepository: ReviewRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    // MARK: - Fetch

    func fetchReviewsByParent(parentID: String) async throws -> [Review] {
        let reviews: [Review] = try await client
            .from("reviews")
            .select("*, sitter:sitters(name, profile_image_url)")
            .eq("parent_id", value: parentID)
            .order("created_at", ascending: false)
            .execute()
            .value

        return reviews
    }

    func fetchReviewsBySitter(sitterID: String) async throws -> [Review] {
        let reviews: [Review] = try await client
            .from("reviews")
            .select("*, parent:parents(name, profile_image_url)")
            .eq("sitter_id", value: sitterID)
            .order("created_at", ascending: false)
            .execute()
            .value

        return reviews
    }

    // MARK: - Create

    func createReview(_ insert: ReviewInsert) async throws -> Review {
        let review: Review = try await client
            .from("reviews")
            .insert(insert)
            .select("*, sitter:sitters(name, profile_image_url)")
            .single()
            .execute()
            .value

        return review
    }
}

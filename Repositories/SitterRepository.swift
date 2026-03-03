// SitterRepository.swift
// Findsiter
//
// Data access layer for browsing and filtering babysitters.
// Queries the `sitters` table from the Roshaket DB.
// Matches the Roshaket query: terms_accepted=true, ordered by created_at desc.
//
// RLS (Supabase): Guest (anon) can SELECT only where terms_accepted = true.
// Authenticated (Parent/Sitter) can SELECT all; we still filter by terms_accepted
// here so the map/list show the same “active” sitters for everyone.

import Foundation
import Supabase
import CoreLocation

protocol SitterRepositoryProtocol: Sendable {
    func fetchSitters(city: String?) async throws -> [AppUser]
    func fetchAllSitters() async throws -> [AppUser]
    func fetchSitter(id: String) async throws -> AppUser
    func fetchParent(id: String) async throws -> AppUser
    func fetchImmediateAvailability() async throws -> [JobListing]
}

final class SitterRepository: SitterRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    /// Fetches sitters with terms_accepted=true, optionally filtered by city.
    /// Matches the Roshaket query exactly.
    func fetchSitters(city: String? = nil) async throws -> [AppUser] {
        print("[SitterRepository] Fetching sitters... City filter: \(city ?? "None")")
        
        var query = client
            .from("sitters")
            .select("*") // Select all columns explicitly
            .eq("terms_accepted", value: true)

        if let city, !city.isEmpty {
            query = query.eq("city", value: city)
        }

        do {
            var sitters: [AppUser] = try await query
                .order("created_at", ascending: false)
                .execute()
                .value

            for i in sitters.indices {
                sitters[i].role = .sitter
            }

            print("[SitterRepository] Success! Loaded \(sitters.count) sitters")
            if sitters.isEmpty {
                print("[SitterRepository] WARNING: Returned 0 sitters. Possible RLS issue, empty DB, or none accepted terms.")
            }
            return sitters
        } catch {
            print("[SitterRepository] CRITICAL ERROR loading sitters: \(error)")
            // Rethrow so caller can show error (e.g. RLS blocking parent); avoids silent empty map
            throw error
        }
    }

    /// Fetches all sitters (no city filter).
    func fetchAllSitters() async throws -> [AppUser] {
        try await fetchSitters(city: nil)
    }

    /// Fetches a single sitter by ID.
    func fetchSitter(id: String) async throws -> AppUser {
        var sitter: AppUser = try await client
            .from("sitters")
            .select()
            .eq("id", value: id)
            .single()
            .execute()
            .value

        sitter.role = .sitter
        return sitter
    }

    /// Fetches a single parent by ID.
    func fetchParent(id: String) async throws -> AppUser {
        var parent: AppUser = try await client
            .from("parents")
            .select()
            .eq("id", value: id)
            .single()
            .execute()
            .value

        parent.role = .parent
        return parent
    }

    /// Fetches active job listings for today to determine immediate availability.
    func fetchImmediateAvailability() async throws -> [JobListing] {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())

        do {
            let listings: [JobListing] = try await client
                .from("job_listings")
                .select()
                .not("sitter_id", operator: .is, value: "null")
                .eq("status", value: "active")
                .eq("is_available", value: true)
                .gte("date", value: today)
                .order("created_at", ascending: false)
                .execute()
                .value

            return listings
        } catch {
            print("[SitterRepository] ERROR loading immediate availability: \(error)")
            return []
        }
    }
}

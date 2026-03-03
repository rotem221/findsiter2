// BookingRepository.swift
// Findsiter
//
// Data access layer for bookings CRUD.
// Queries the `bookings` table in the Roshaket Supabase DB.

import Foundation
import Supabase

protocol BookingRepositoryProtocol: Sendable {
    func fetchBookings(userID: String, userRole: UserRole) async throws -> [Booking]
    func fetchBooking(id: String) async throws -> Booking
    func createBooking(_ insert: BookingInsert) async throws -> Booking
    func updateBookingStatus(id: String, status: BookingStatus) async throws -> Booking
    func cancelBooking(id: String, reason: String?) async throws -> Booking
    func markArrival(id: String) async throws -> Booking
    func markFinished(id: String) async throws -> Booking
    func requestEnd(id: String) async throws -> Booking
    func approveEndRequest(id: String) async throws -> Booking
    func declineEndRequest(id: String) async throws -> Booking
    func countActiveBookingsThisMonth(sitterID: String) async throws -> Int
    func countActiveBookingsThisMonth(parentID: String) async throws -> Int
}

final class BookingRepository: BookingRepositoryProtocol {

    private let client: SupabaseClient

    /// Join select that only requests columns guaranteed to exist on both tables.
    /// rating is fetched separately via enrichment to avoid Postgres column errors.
    private static let joinSelect = "*, parent:parents(name, profile_image_url, city, latitude, longitude), sitter:sitters(name, profile_image_url, city)"

    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    // MARK: - Fetch

    func fetchBookings(userID: String, userRole: UserRole) async throws -> [Booking] {
        let column = userRole == .parent ? "parent_id" : "sitter_id"

        var bookings: [Booking]

        do {
            // Primary: joined query to get parent/sitter names in one request
            bookings = try await client
                .from("bookings")
                .select(Self.joinSelect)
                .eq(column, value: userID)
                .order("booking_date", ascending: false)
                .execute()
                .value

            print("[BookingRepository] Joined query succeeded — \(bookings.count) bookings")
        } catch {
            print("[BookingRepository] Joined query failed: \(error). Trying plain query...")

            // Fallback: plain query without joins
            bookings = try await client
                .from("bookings")
                .select("*")
                .eq(column, value: userID)
                .order("booking_date", ascending: false)
                .execute()
                .value

            print("[BookingRepository] Plain query succeeded — \(bookings.count) bookings")
        }

        // Enrich any bookings missing counterpart data
        let needsEnrichment = bookings.contains {
            (userRole == .parent && $0.sitterName == nil) ||
            (userRole == .sitter && $0.parentName == nil)
        }
        if needsEnrichment {
            print("[BookingRepository] Enrichment needed for \(userRole == .parent ? "sitter" : "parent") data")
            await enrichBookingsWithNames(&bookings, userRole: userRole)
        }

        return bookings
    }

    // MARK: - Enrichment

    /// Fetches counterpart names/images for bookings that don't have joined data.
    private func enrichBookingsWithNames(_ bookings: inout [Booking], userRole: UserRole) async {
        if userRole == .parent {
            await enrichSitterData(&bookings)
        } else {
            await enrichParentData(&bookings)
        }
    }

    /// Enrich sitter data for parent-side bookings.
    private func enrichSitterData(_ bookings: inout [Booking]) async {
        let counterpartIDs = Set(bookings.filter { $0.sitterName == nil }.map(\.sitterID))
        guard !counterpartIDs.isEmpty else { return }

        struct BasicRow: Decodable {
            let id: String
            let name: String?
            let profile_image_url: String?
            let city: String?
        }

        // Try basic columns first (name, profile_image_url, city) — guaranteed to work
        guard let rows: [BasicRow] = try? await client
            .from("sitters")
            .select("id, name, profile_image_url, city")
            .in("id", values: Array(counterpartIDs))
            .execute()
            .value
        else {
            print("[BookingRepository] Failed to enrich sitter names — basic query failed")
            return
        }

        print("[BookingRepository] Enriched \(rows.count) sitter(s)")

        let nameMap = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        for i in bookings.indices {
            guard bookings[i].sitterName == nil,
                  let row = nameMap[bookings[i].sitterID] else { continue }
            bookings[i].sitterName = row.name
            bookings[i].sitterCity = row.city
            if let url = row.profile_image_url {
                bookings[i].sitterImageURL = URL(string: url)
            }
        }

        // Try to fetch ratings separately (may fail if column doesn't exist — that's OK)
        await enrichSitterRatings(&bookings, ids: counterpartIDs)
    }

    /// Enrich parent data for sitter-side bookings.
    private func enrichParentData(_ bookings: inout [Booking]) async {
        let counterpartIDs = Set(bookings.filter { $0.parentName == nil }.map(\.parentID))
        guard !counterpartIDs.isEmpty else { return }

        struct BasicRow: Decodable {
            let id: String
            let name: String?
            let profile_image_url: String?
            let city: String?
        }

        guard let rows: [BasicRow] = try? await client
            .from("parents")
            .select("id, name, profile_image_url, city")
            .in("id", values: Array(counterpartIDs))
            .execute()
            .value
        else {
            print("[BookingRepository] Failed to enrich parent names — basic query failed")
            return
        }

        print("[BookingRepository] Enriched \(rows.count) parent(s)")

        let nameMap = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        for i in bookings.indices {
            guard bookings[i].parentName == nil,
                  let row = nameMap[bookings[i].parentID] else { continue }
            bookings[i].parentName = row.name
            bookings[i].parentCity = row.city
            if let url = row.profile_image_url {
                bookings[i].parentImageURL = URL(string: url)
            }
        }
    }

    /// Tries to fetch sitter ratings from a dedicated `rating` column.
    /// Silently does nothing if the column doesn't exist.
    private func enrichSitterRatings(_ bookings: inout [Booking], ids: Set<String>) async {
        struct RatingRow: Decodable {
            let id: String
            let rating: Double?

            enum CodingKeys: String, CodingKey { case id, rating }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = try c.decode(String.self, forKey: .id)
                if let d = try? c.decodeIfPresent(Double.self, forKey: .rating) {
                    rating = d
                } else if let i = try? c.decodeIfPresent(Int.self, forKey: .rating) {
                    rating = Double(i)
                } else if let s = try? c.decodeIfPresent(String.self, forKey: .rating),
                          let d = Double(s) {
                    rating = d
                } else {
                    rating = nil
                }
            }
        }

        guard let rows: [RatingRow] = try? await client
            .from("sitters")
            .select("id, rating")
            .in("id", values: Array(ids))
            .execute()
            .value
        else {
            // Column might not exist — not critical
            return
        }

        let ratingMap = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.rating) })
        for i in bookings.indices where bookings[i].sitterRating == nil {
            bookings[i].sitterRating = ratingMap[bookings[i].sitterID] ?? nil
        }
    }

    // MARK: - Fetch Single

    func fetchBooking(id: String) async throws -> Booking {
        do {
            return try await client
                .from("bookings")
                .select(Self.joinSelect)
                .eq("id", value: id)
                .single()
                .execute()
                .value
        } catch {
            // Fallback: plain query
            return try await client
                .from("bookings")
                .select("*")
                .eq("id", value: id)
                .single()
                .execute()
                .value
        }
    }

    // MARK: - Create

    func createBooking(_ insert: BookingInsert) async throws -> Booking {
        do {
            return try await client
                .from("bookings")
                .insert(insert)
                .select(Self.joinSelect)
                .single()
                .execute()
                .value
        } catch {
            return try await client
                .from("bookings")
                .insert(insert)
                .select("*")
                .single()
                .execute()
                .value
        }
    }

    // MARK: - Update Status

    func updateBookingStatus(id: String, status: BookingStatus) async throws -> Booking {
        do {
            return try await client
                .from("bookings")
                .update(["status": status.rawValue])
                .eq("id", value: id)
                .select(Self.joinSelect)
                .single()
                .execute()
                .value
        } catch {
            return try await client
                .from("bookings")
                .update(["status": status.rawValue])
                .eq("id", value: id)
                .select("*")
                .single()
                .execute()
                .value
        }
    }

    func cancelBooking(id: String, reason: String?) async throws -> Booking {
        var updates: [String: String] = ["status": BookingStatus.cancelled.rawValue]
        if let reason {
            updates["cancellation_reason"] = reason
        }

        do {
            return try await client
                .from("bookings")
                .update(updates)
                .eq("id", value: id)
                .select(Self.joinSelect)
                .single()
                .execute()
                .value
        } catch {
            return try await client
                .from("bookings")
                .update(updates)
                .eq("id", value: id)
                .select("*")
                .single()
                .execute()
                .value
        }
    }

    // MARK: - Arrival / Finish

    func markArrival(id: String) async throws -> Booking {
        let now = ISO8601DateFormatter().string(from: Date())

        do {
            return try await client
                .from("bookings")
                .update(["arrival_time": now])
                .eq("id", value: id)
                .select(Self.joinSelect)
                .single()
                .execute()
                .value
        } catch {
            return try await client
                .from("bookings")
                .update(["arrival_time": now])
                .eq("id", value: id)
                .select("*")
                .single()
                .execute()
                .value
        }
    }

    func markFinished(id: String) async throws -> Booking {
        let now = ISO8601DateFormatter().string(from: Date())

        do {
            return try await client
                .from("bookings")
                .update(["finish_time": now])
                .eq("id", value: id)
                .select(Self.joinSelect)
                .single()
                .execute()
                .value
        } catch {
            return try await client
                .from("bookings")
                .update(["finish_time": now])
                .eq("id", value: id)
                .select("*")
                .single()
                .execute()
                .value
        }
    }

    // MARK: - End Request

    func requestEnd(id: String) async throws -> Booking {
        let now = ISO8601DateFormatter().string(from: Date())

        do {
            return try await client
                .from("bookings")
                .update(["end_requested_at": now, "end_request_status": "pending"])
                .eq("id", value: id)
                .select(Self.joinSelect)
                .single()
                .execute()
                .value
        } catch {
            return try await client
                .from("bookings")
                .update(["end_requested_at": now, "end_request_status": "pending"])
                .eq("id", value: id)
                .select("*")
                .single()
                .execute()
                .value
        }
    }

    func approveEndRequest(id: String) async throws -> Booking {
        let now = ISO8601DateFormatter().string(from: Date())

        do {
            return try await client
                .from("bookings")
                .update(["end_request_status": "approved", "finish_time": now])
                .eq("id", value: id)
                .select(Self.joinSelect)
                .single()
                .execute()
                .value
        } catch {
            return try await client
                .from("bookings")
                .update(["end_request_status": "approved", "finish_time": now])
                .eq("id", value: id)
                .select("*")
                .single()
                .execute()
                .value
        }
    }

    func declineEndRequest(id: String) async throws -> Booking {
        let updates: [String: AnyJSON] = [
            "end_request_status": "declined",
            "end_requested_at": .null
        ]

        do {
            return try await client
                .from("bookings")
                .update(updates)
                .eq("id", value: id)
                .select(Self.joinSelect)
                .single()
                .execute()
                .value
        } catch {
            return try await client
                .from("bookings")
                .update(updates)
                .eq("id", value: id)
                .select("*")
                .single()
                .execute()
                .value
        }
    }

    // MARK: - Booking Limit

    func countActiveBookingsThisMonth(sitterID: String) async throws -> Int {
        let calendar = Calendar.current
        let now = Date()
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let monthStart = formatter.string(from: startOfMonth)

        // Count only pending/confirmed/in_progress — cancelled/expired don't count
        let count: Int = try await client
            .from("bookings")
            .select("id", head: true, count: .exact)
            .eq("sitter_id", value: sitterID)
            .in("status", values: ["pending", "confirmed", "in_progress"])
            .gte("booking_date", value: monthStart)
            .execute()
            .count ?? 0

        return count
    }

    func countActiveBookingsThisMonth(parentID: String) async throws -> Int {
        let calendar = Calendar.current
        let now = Date()
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let monthStart = formatter.string(from: startOfMonth)

        let count: Int = try await client
            .from("bookings")
            .select("id", head: true, count: .exact)
            .eq("parent_id", value: parentID)
            .in("status", values: ["pending", "confirmed", "in_progress"])
            .gte("booking_date", value: monthStart)
            .execute()
            .count ?? 0

        return count
    }

}

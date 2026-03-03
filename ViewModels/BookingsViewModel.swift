// BookingsViewModel.swift
// Findsiter
//
// Drives the BookingsView — loads bookings, filters by status/date,
// and handles booking actions (confirm, cancel, arrive, finish).

import Foundation
import Observation
import Supabase

@Observable
@MainActor
final class BookingsViewModel {

    // MARK: - Filter

    enum StatusFilter: String, CaseIterable, Sendable {
        case all
        case confirmed
        case pending
        case completed
        case cancelled
        case expired

        var displayName: String {
            switch self {
            case .all:       "הכל"
            case .confirmed: "מאושר"
            case .pending:   "ממתין"
            case .completed: "הושלמו"
            case .cancelled: "בוטל"
            case .expired:   "פג תוקף"
            }
        }
    }

    // MARK: - State

    private(set) var bookings: [Booking] = []
    private(set) var isLoading = false
    var errorMessage: String?

    var statusFilter: StatusFilter = .all
    var selectedDate: Date?
    var searchText: String = ""

    // MARK: - Filter

    var filteredBookings: [Booking] {
        var result = bookings

        // 1. Search filter
        if !searchText.isEmpty {
            result = result.filter { booking in
                let name = (userRole == .parent ? booking.sitterName : booking.parentName) ?? ""
                return name.localizedCaseInsensitiveContains(searchText)
            }
        }

        // 2. Status filter
        switch statusFilter {
        case .all:
            break
        case .confirmed:
            // "Confirmed" tab shows both confirmed and in_progress (active) bookings
            result = result.filter { ($0.status == .confirmed || $0.status == .inProgress) && $0.finishTime == nil }
        case .completed:
            // Completed = confirmed/inProgress with finish time, or expired
            result = result.filter { isBookingCompleted($0) }
        default:
            let status = BookingStatus(rawValue: statusFilter.rawValue)
            result = result.filter { $0.status == status }
        }

        // 3. Date filter
        if let selectedDate {
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd"
            let dateStr = df.string(from: selectedDate)
            result = result.filter { $0.bookingDate == dateStr }
        }

        return result
    }

    /// Counts per status for badges.
    var pendingCount: Int { bookings.filter { $0.status == .pending }.count }
    var confirmedCount: Int { bookings.filter { ($0.status == .confirmed || $0.status == .inProgress) && $0.finishTime == nil }.count }
    var completedCount: Int { bookings.filter { isBookingCompleted($0) }.count }

    /// A booking is considered "completed" if:
    /// - status is confirmed AND finishTime is set (sitter marked as finished), OR
    /// - status is expired (booking date passed and was confirmed).
    private func isBookingCompleted(_ booking: Booking) -> Bool {
        ((booking.status == .confirmed || booking.status == .inProgress) && booking.finishTime != nil) ||
        booking.status == .expired
    }

    /// Completed bookings for the history drawer, sorted by date descending.
    var completedBookings: [Booking] {
        bookings
            .filter { isBookingCompleted($0) }
            .sorted { $0.bookingDate > $1.bookingDate }
    }

    /// Hebrew formatted string for the selected date filter.
    var selectedDateDisplay: String? {
        guard let selectedDate else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateFormat = "EEEE, d בMMMM yyyy"
        return f.string(from: selectedDate)
    }

    // MARK: - Dependencies

    private let repository: BookingRepositoryProtocol
    private var userID: String?
    private var userRole: UserRole = .parent

    /// Called whenever a booking is updated via Realtime so the view layer
    /// can react (e.g. sync ShiftManager).
    var onRealtimeBookingUpdate: ((Booking) -> Void)?

    init(repository: BookingRepositoryProtocol = BookingRepository()) {
        self.repository = repository
    }

    // MARK: - Loading

    func loadBookings(userID: String, role: UserRole) async {
        self.userID = userID
        self.userRole = role
        isLoading = true
        errorMessage = nil

        do {
            bookings = try await repository.fetchBookings(userID: userID, userRole: role)

            // Start listening if not already
            if realtimeChannel == nil {
                await subscribeToRealtime()
            }
        } catch {
            print("[BookingsVM] Failed to load bookings: \(error)")
            if let decodingError = error as? DecodingError {
                print("[BookingsVM] Decoding error details: \(decodingError)")
            }
            errorMessage = "טעינת התיאומים נכשלה: \(error.localizedDescription)"
        }

        isLoading = false
    }

    func refresh() async {
        guard let userID else { return }
        await loadBookings(userID: userID, role: userRole)
    }

    // MARK: - Actions

    func confirmBooking(_ booking: Booking) async {
        do {
            let updated = try await repository.updateBookingStatus(id: booking.id, status: .confirmed)
            replaceBooking(updated)
        } catch {
            errorMessage = "אישור התיאום נכשל."
        }
    }

    func cancelBooking(_ booking: Booking, reason: String? = nil) async {
        do {
            let updated = try await repository.cancelBooking(id: booking.id, reason: reason)
            replaceBooking(updated)
        } catch {
            errorMessage = "ביטול התיאום נכשל."
        }
    }

    func markArrival(_ booking: Booking) async {
        do {
            let updated = try await repository.markArrival(id: booking.id)
            replaceBooking(updated)
        } catch {
            errorMessage = "סימון ההגעה נכשל."
        }
    }

    func markFinished(_ booking: Booking) async {
        do {
            let updated = try await repository.markFinished(id: booking.id)
            replaceBooking(updated)
        } catch {
            errorMessage = "סימון הסיום נכשל."
        }
    }

    // MARK: - Helpers

    private func replaceBooking(_ updated: Booking) {
        if let idx = bookings.firstIndex(where: { $0.id == updated.id }) {
            var b = updated
            // Preserve all joined profile data from the original enriched booking
            let old = bookings[idx]
            if b.parentName == nil { b.parentName = old.parentName }
            if b.sitterName == nil { b.sitterName = old.sitterName }
            if b.parentImageURL == nil { b.parentImageURL = old.parentImageURL }
            if b.sitterImageURL == nil { b.sitterImageURL = old.sitterImageURL }
            if b.parentCity == nil { b.parentCity = old.parentCity }
            if b.sitterCity == nil { b.sitterCity = old.sitterCity }
            if b.sitterRating == nil { b.sitterRating = old.sitterRating }
            if b.parentRating == nil { b.parentRating = old.parentRating }
            bookings[idx] = b
        }
    }
    
    // MARK: - Realtime

    private var realtimeChannel: RealtimeChannelV2?

    func subscribeToRealtime() async {
        guard let userID else { return }
        guard realtimeChannel == nil else { return }

        let client = SupabaseClientFactory.shared
        let channel = client.realtimeV2.channel("bookings_list_\(userID)")

        let column = userRole == .parent ? "parent_id" : "sitter_id"

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "bookings",
            filter: "\(column)=eq.\(userID)"
        )

        await channel.subscribe()
        self.realtimeChannel = channel

        Task { [weak self] in
            for await change in changes {
                guard let self else { return }
                await self.handleRealtimeChange(change)
            }
        }
    }

    private func handleRealtimeChange(_ change: AnyAction) async {
        let decoder = JSONDecoder()

        switch change {
        case .insert(let action):
            if var newBooking = try? action.decodeRecord(as: Booking.self, decoder: decoder) {
                if !bookings.contains(where: { $0.id == newBooking.id }) {
                    // Enrich with names by fetching fresh data for this booking
                    if let userID {
                        if let enriched = try? await repository.fetchBookings(
                            userID: userID, userRole: userRole
                        ).first(where: { $0.id == newBooking.id }) {
                            newBooking = enriched
                        }
                    }
                    bookings.insert(newBooking, at: 0)
                }
            }

        case .update(let action):
            if let updated = try? action.decodeRecord(as: Booking.self, decoder: decoder) {
                if let idx = bookings.firstIndex(where: { $0.id == updated.id }) {
                    // Preserve all enriched joined data
                    var merged = updated
                    let old = bookings[idx]
                    if merged.parentName == nil { merged.parentName = old.parentName }
                    if merged.sitterName == nil { merged.sitterName = old.sitterName }
                    if merged.parentImageURL == nil { merged.parentImageURL = old.parentImageURL }
                    if merged.sitterImageURL == nil { merged.sitterImageURL = old.sitterImageURL }
                    if merged.parentCity == nil { merged.parentCity = old.parentCity }
                    if merged.sitterCity == nil { merged.sitterCity = old.sitterCity }
                    if merged.sitterRating == nil { merged.sitterRating = old.sitterRating }
                    if merged.parentRating == nil { merged.parentRating = old.parentRating }
                    bookings[idx] = merged

                    // Notify observers (e.g. ShiftManager sync)
                    onRealtimeBookingUpdate?(merged)
                }
            }

        case .delete(let action):
            if let deleted = try? action.decodeOldRecord(as: Booking.self, decoder: decoder) {
                bookings.removeAll { $0.id == deleted.id }
            }
        }
    }

    func unsubscribe() async {
        if let channel = realtimeChannel {
            await channel.unsubscribe()
            realtimeChannel = nil
        }
    }
}

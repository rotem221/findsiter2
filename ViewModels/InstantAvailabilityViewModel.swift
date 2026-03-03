// InstantAvailabilityViewModel.swift
// Findsiter
//
// Manages the sitter's instant availability broadcast —
// publishing, cancelling, and tracking current state.
// Also drives the Live Activity (Dynamic Island + Lock Screen)
// when broadcasting is active.

import ActivityKit
import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
final class InstantAvailabilityViewModel {

    // MARK: - State

    private(set) var currentBroadcast: InstantAvailability?
    private(set) var broadcastHistory: [InstantAvailability] = []
    private(set) var isPublishing = false
    private(set) var isLoadingHistory = false
    var errorMessage: String?

    /// Whether the sitter currently has an active, non-expired broadcast.
    var isBroadcasting: Bool {
        guard let broadcast = currentBroadcast else { return false }
        return !broadcast.isExpired
    }

    // MARK: - Dependencies

    private let repository: InstantAvailabilityRepositoryProtocol

    /// Current Live Activity instance (if running).
    nonisolated(unsafe) private var currentActivity: Activity<AvailabilityActivityAttributes>?

    init(repository: InstantAvailabilityRepositoryProtocol = InstantAvailabilityRepository()) {
        self.repository = repository
    }

    // MARK: - Load

    func loadCurrentBroadcast(sitterID: String) async {
        do {
            currentBroadcast = try await repository.fetchBySitter(sitterID: sitterID)

            // If there's an active broadcast, ensure the Live Activity is running
            if isBroadcasting {
                let hasRunningActivity = !Activity<AvailabilityActivityAttributes>.activities.isEmpty
                if !hasRunningActivity {
                    await startLiveActivity()
                }
            }
        } catch {
            print("[InstantAvailVM] Load failed: \(error)")
        }
    }

    // MARK: - Publish

    func publish(
        sitterID: String,
        latitude: Double,
        longitude: Double,
        radiusKm: Double = 5.0,
        city: String?,
        message: String?,
        durationMinutes: Int = 120
    ) async {
        isPublishing = true
        errorMessage = nil

        let expiresAt = ISO8601DateFormatter().string(
            from: Date().addingTimeInterval(TimeInterval(durationMinutes * 60))
        )

        let insert = InstantAvailabilityInsert(
            sitterID: sitterID,
            latitude: latitude,
            longitude: longitude,
            radiusKm: radiusKm,
            city: city,
            message: message?.isEmpty == true ? nil : message,
            expiresAt: expiresAt
        )

        do {
            currentBroadcast = try await repository.publish(insert)
            await startLiveActivity()
        } catch {
            errorMessage = "פרסום הזמינות נכשל. נסה שוב."
            print("[InstantAvailVM] Publish failed: \(error)")
        }

        isPublishing = false
    }

    // MARK: - Cancel

    func cancel() async {
        guard let broadcast = currentBroadcast else { return }
        do {
            try await repository.cancel(id: broadcast.id)
            currentBroadcast = nil
            await endLiveActivity()
        } catch {
            errorMessage = "ביטול הפרסום נכשל."
            print("[InstantAvailVM] Cancel failed: \(error)")
        }
    }

    // MARK: - Load History

    func loadHistory(sitterID: String) async {
        isLoadingHistory = true
        do {
            broadcastHistory = try await repository.fetchHistory(sitterID: sitterID)
        } catch {
            print("[InstantAvailVM] History load failed: \(error)")
        }
        isLoadingHistory = false
    }

    // MARK: - Delete from History

    func deleteFromHistory(_ broadcast: InstantAvailability) async {
        // If deleting the currently active broadcast, end Live Activity too
        if currentBroadcast?.id == broadcast.id {
            currentBroadcast = nil
            await endLiveActivity()
        }

        // Optimistic update
        withAnimation {
            broadcastHistory.removeAll { $0.id == broadcast.id }
        }

        do {
            try await repository.deleteBroadcast(id: broadcast.id)
        } catch {
            print("[InstantAvailVM] Delete from history failed: \(error)")
        }
    }

    // MARK: - Live Activity

    /// Start a Live Activity for the current broadcast.
    private func startLiveActivity() async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            print("[InstantAvailVM] Live Activities are not enabled on this device.")
            return
        }

        guard let broadcast = currentBroadcast, !broadcast.isExpired else {
            print("[InstantAvailVM] No active broadcast to start Live Activity for.")
            return
        }

        // End any existing availability Live Activities first — AWAIT to avoid race condition
        await endLiveActivity()

        // Parse expiry date
        guard let expiresDate = parseDateISO8601(broadcast.expiresAt) else {
            print("[InstantAvailVM] Could not parse expiresAt: \(broadcast.expiresAt)")
            return
        }

        // Parse start date (createdAt or now)
        let startDate: Date
        if let createdAt = broadcast.createdAt, let parsed = parseDateISO8601(createdAt) {
            startDate = parsed
        } else {
            startDate = Date()
        }

        // Sanity check: expiresAt must be in the future
        guard expiresDate > Date() else {
            print("[InstantAvailVM] expiresAt is in the past, not starting Live Activity.")
            return
        }

        // Sanity check: startDate must be before expiresDate
        guard startDate < expiresDate else {
            print("[InstantAvailVM] startDate >= expiresDate, not starting Live Activity.")
            return
        }

        let attributes = AvailabilityActivityAttributes(
            cityName: broadcast.city,
            message: broadcast.message,
            broadcastStartTime: startDate,
            expiresAt: expiresDate,
            radiusKm: broadcast.radiusKm
        )

        let initialState = AvailabilityActivityAttributes.ContentState(
            status: "משודר"
        )

        let content = ActivityContent(
            state: initialState,
            staleDate: nil
        )

        do {
            currentActivity = try Activity.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
            print("[InstantAvailVM] ✅ Live Activity started: \(currentActivity?.id ?? "?"), expires: \(expiresDate)")
        } catch {
            print("[InstantAvailVM] ❌ Failed to start Live Activity: \(error)")
        }
    }

    /// End all availability Live Activities.
    private func endLiveActivity() async {
        let activities = Activity<AvailabilityActivityAttributes>.activities
        guard !activities.isEmpty else {
            currentActivity = nil
            return
        }

        let finalState = AvailabilityActivityAttributes.ContentState(
            status: "הסתיים"
        )
        let content = ActivityContent(state: finalState, staleDate: nil)

        for activity in activities {
            await activity.end(content, dismissalPolicy: .immediate)
        }
        currentActivity = nil
        print("[InstantAvailVM] Live Activity ended. (ended \(activities.count) activities)")
    }

    /// End Live Activities when broadcast expires (called from app lifecycle).
    func endLiveActivityIfNeeded() async {
        if !isBroadcasting {
            await endLiveActivity()
        }
    }

    // MARK: - Helpers

    private func parseDateISO8601(_ raw: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }
}

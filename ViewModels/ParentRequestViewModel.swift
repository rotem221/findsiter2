// ParentRequestViewModel.swift
// Findsiter
//
// Manages the parent's "looking for a babysitter" request broadcast —
// publishing, cancelling, viewing history, and tracking current state.
// Also drives the Live Activity (Dynamic Island + Lock Screen)
// when a request is active.

import ActivityKit
import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
final class ParentRequestViewModel {

    // MARK: - State

    private(set) var currentRequest: ParentRequest?
    private(set) var requestHistory: [ParentRequest] = []
    private(set) var isPublishing = false
    private(set) var isLoadingHistory = false
    var errorMessage: String?

    /// Whether the parent currently has an active, non-expired request.
    var isRequesting: Bool {
        guard let request = currentRequest else { return false }
        return !request.isExpired
    }

    // MARK: - Dependencies

    private let repository: ParentRequestRepositoryProtocol

    /// Current Live Activity instance (if running).
    nonisolated(unsafe) private var currentActivity: Activity<ParentRequestActivityAttributes>?

    init(repository: ParentRequestRepositoryProtocol = ParentRequestRepository()) {
        self.repository = repository
    }

    // MARK: - Load Current

    func loadCurrentRequest(parentID: String) async {
        do {
            currentRequest = try await repository.fetchByParent(parentID: parentID)

            // If there's an active request, ensure the Live Activity is running
            if isRequesting {
                let hasRunningActivity = !Activity<ParentRequestActivityAttributes>.activities.isEmpty
                if !hasRunningActivity {
                    await startLiveActivity()
                }
            }
        } catch {
            print("[ParentRequestVM] Load failed: \(error)")
        }
    }

    // MARK: - Load History

    func loadHistory(parentID: String) async {
        isLoadingHistory = true
        do {
            requestHistory = try await repository.fetchHistory(parentID: parentID)
        } catch {
            print("[ParentRequestVM] History load failed: \(error)")
        }
        isLoadingHistory = false
    }

    // MARK: - Publish

    func publish(
        parentID: String,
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

        let insert = ParentRequestInsert(
            parentID: parentID,
            latitude: latitude,
            longitude: longitude,
            radiusKm: radiusKm,
            city: city,
            message: message?.isEmpty == true ? nil : message,
            expiresAt: expiresAt
        )

        do {
            currentRequest = try await repository.publish(insert)
            await startLiveActivity()
        } catch {
            errorMessage = "פרסום הבקשה נכשל. נסה שוב."
            print("[ParentRequestVM] Publish failed: \(error)")
        }

        isPublishing = false
    }

    // MARK: - Cancel

    func cancel() async {
        guard let request = currentRequest else { return }
        do {
            try await repository.cancel(id: request.id)
            currentRequest = nil
            await endLiveActivity()
        } catch {
            errorMessage = "ביטול הבקשה נכשל."
            print("[ParentRequestVM] Cancel failed: \(error)")
        }
    }

    // MARK: - Delete from History

    func deleteFromHistory(_ request: ParentRequest) async {
        // If deleting the currently active request, end Live Activity too
        if currentRequest?.id == request.id {
            currentRequest = nil
            await endLiveActivity()
        }

        // Optimistic update
        withAnimation {
            requestHistory.removeAll { $0.id == request.id }
        }

        do {
            try await repository.cancel(id: request.id)
        } catch {
            print("[ParentRequestVM] Delete from history failed: \(error)")
        }
    }

    // MARK: - Live Activity

    /// Start a Live Activity for the current request.
    private func startLiveActivity() async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            print("[ParentRequestVM] Live Activities are not enabled on this device.")
            return
        }

        guard let request = currentRequest, !request.isExpired else {
            print("[ParentRequestVM] No active request to start Live Activity for.")
            return
        }

        // End any existing parent request Live Activities first
        await endLiveActivity()

        // Parse expiry date
        guard let expiresDate = parseDateISO8601(request.expiresAt) else {
            print("[ParentRequestVM] Could not parse expiresAt: \(request.expiresAt)")
            return
        }

        // Parse start date (createdAt or now)
        let startDate: Date
        if let createdAt = request.createdAt, let parsed = parseDateISO8601(createdAt) {
            startDate = parsed
        } else {
            startDate = Date()
        }

        // Sanity check: expiresAt must be in the future
        guard expiresDate > Date() else {
            print("[ParentRequestVM] expiresAt is in the past, not starting Live Activity.")
            return
        }

        // Sanity check: startDate must be before expiresDate
        guard startDate < expiresDate else {
            print("[ParentRequestVM] startDate >= expiresDate, not starting Live Activity.")
            return
        }

        let attributes = ParentRequestActivityAttributes(
            cityName: request.city,
            message: request.message,
            requestStartTime: startDate,
            expiresAt: expiresDate,
            radiusKm: request.radiusKm
        )

        let initialState = ParentRequestActivityAttributes.ContentState(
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
            print("[ParentRequestVM] ✅ Live Activity started: \(currentActivity?.id ?? "?"), expires: \(expiresDate)")
        } catch {
            print("[ParentRequestVM] ❌ Failed to start Live Activity: \(error)")
        }
    }

    /// End all parent request Live Activities.
    private func endLiveActivity() async {
        let activities = Activity<ParentRequestActivityAttributes>.activities
        guard !activities.isEmpty else {
            currentActivity = nil
            return
        }

        let finalState = ParentRequestActivityAttributes.ContentState(
            status: "הסתיים"
        )
        let content = ActivityContent(state: finalState, staleDate: nil)

        for activity in activities {
            await activity.end(content, dismissalPolicy: .immediate)
        }
        currentActivity = nil
        print("[ParentRequestVM] Live Activity ended. (ended \(activities.count) activities)")
    }

    /// End Live Activities when request expires (called from app lifecycle).
    func endLiveActivityIfNeeded() async {
        if !isRequesting {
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

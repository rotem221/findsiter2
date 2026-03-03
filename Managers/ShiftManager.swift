// ShiftManager.swift
// Findsiter
//
// Tracks the currently active babysitting shift and drives
// the floating overlay's timer ring via a 1-second publisher.
// Also manages the Live Activity for Dynamic Island + Lock Screen.

import ActivityKit
import Combine
import Foundation
import Observation
import Supabase
import UIKit

@Observable
@MainActor
final class ShiftManager {

    static let shared = ShiftManager()

    // MARK: - Published State

    /// The booking that is currently "in progress" (has arrivalTime, no finishTime).
    private(set) var activeBooking: Booking?

    /// Profile image URL of the counterpart (parent for sitter, sitter for parent).
    private(set) var counterpartImageURL: URL?

    /// Display name of the counterpart.
    private(set) var counterpartName: String?

    /// Seconds elapsed since the shift started (arrival_time).
    private(set) var elapsedSeconds: TimeInterval = 0

    // MARK: - Computed

    /// Whether a shift is currently active.
    var isActive: Bool { activeBooking != nil }

    /// Total scheduled duration in seconds (ScheduledEndTime − shiftStartDate).
    var totalDuration: TimeInterval {
        guard let scheduledEndTime = scheduledEndTime,
              let start = shiftStartDate else { return 1 }
        let diff = scheduledEndTime.timeIntervalSince(start)
        return diff > 0 ? diff : 1
    }

    /// Progress of the shift (0.0 → 1.0 as time passes).
    /// Clamped to 1.0; overtime state is handled separately.
    var progress: Double {
        guard totalDuration > 0 else { return 0 }
        let current = elapsedSeconds / totalDuration
        return min(1.0, max(0, current))
    }

    /// Whether the sitter has gone past the scheduled end time.
    var isOvertime: Bool {
        guard let end = scheduledEndTime else { return false }
        return Date() > end
    }

    /// Formatted elapsed time string (HH:mm:ss or MM:ss).
    var elapsedFormatted: String {
        formatDuration(Int(elapsedSeconds))
    }

    /// Formatted overtime duration (time past scheduled end). Returns "+MM:ss" or "+H:mm:ss".
    var overtimeFormatted: String {
        guard let end = scheduledEndTime else { return "+00:00" }
        let overtimeSeconds = max(0, Int(Date().timeIntervalSince(end)))
        return "+" + formatDuration(overtimeSeconds)
    }

    /// Seconds of overtime past scheduled end (0 if not overtime).
    var overtimeSeconds: TimeInterval {
        guard let end = scheduledEndTime else { return 0 }
        return max(0, Date().timeIntervalSince(end))
    }

    private func formatDuration(_ totalSeconds: Int) -> String {
        let h = totalSeconds / 3600
        let m = (totalSeconds % 3600) / 60
        let s = totalSeconds % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        } else {
            return String(format: "%02d:%02d", m, s)
        }
    }

    // MARK: - Private

    private var timerCancellable: AnyCancellable?
    private var shiftStartDate: Date?
    private(set) var scheduledEndTime: Date?
    nonisolated(unsafe) private var currentActivity: Activity<ShiftActivityAttributes>?
    private var wasOvertime = false
    private var liveActivityUpdateCounter = 0
    private(set) var currentUserRole: UserRole = .parent

    /// Set when Live Activity was dismissed (user turned off Dynamic Island). Used to prompt restart when they turn it back on.
    private(set) var didDismissLiveActivityThisSession = false

    /// Realtime subscription for app-level shift monitoring (independent of BookingsView).
    private var realtimeChannel: RealtimeChannelV2?
    private var monitoredUserID: String?
    private var monitoredUserRole: UserRole?

    func clearDidDismissLiveActivityThisSession() {
        didDismissLiveActivityThisSession = false
    }

    private init() {}

    // MARK: - Actions

    /// Begin tracking a shift.
    func startShift(booking: Booking, userRole: UserRole) {
        activeBooking = booking
        currentUserRole = userRole

        // Determine counterpart info based on role
        if userRole == .parent {
            counterpartName = booking.sitterName ?? "בייביסיטר"
            counterpartImageURL = resolveAbsoluteURL(booking.sitterImageURL)
        } else {
            counterpartName = booking.parentName ?? "הורה"
            counterpartImageURL = resolveAbsoluteURL(booking.parentImageURL)
        }

        // Parse arrival time as the shift start
        if let arrivalISO = booking.arrivalTime {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            shiftStartDate = formatter.date(from: arrivalISO)
                ?? ISO8601DateFormatter().date(from: arrivalISO)
                ?? Date()
        } else {
            shiftStartDate = Date()
        }

        // Calculate scheduled end time from booking date + endTime
        scheduledEndTime = computeScheduledEndDate(booking: booking)

        // Calculate initial elapsed
        elapsedSeconds = Date().timeIntervalSince(shiftStartDate ?? Date())

        // Start tick timer
        wasOvertime = false
        liveActivityUpdateCounter = 0
        timerCancellable = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self, let start = self.shiftStartDate else { return }
                self.elapsedSeconds = Date().timeIntervalSince(start)

                // Update Live Activity when overtime state changes
                let overtimeNow = self.isOvertime
                let needsOvertimeUpdate = overtimeNow != self.wasOvertime

                // Also refresh Live Activity every 60s so the progress bar stays current
                self.liveActivityUpdateCounter += 1
                let needsPeriodicUpdate = self.liveActivityUpdateCounter >= 60

                if needsOvertimeUpdate || needsPeriodicUpdate {
                    self.wasOvertime = overtimeNow
                    self.liveActivityUpdateCounter = 0
                    Task { @MainActor in
                        await self.updateLiveActivity()
                    }
                }
            }

        // Start Live Activity
        Task {
            await startLiveActivity(booking: booking, userRole: userRole)
        }
    }

    /// Stop tracking the current shift.
    func endShift() {
        timerCancellable?.cancel()
        timerCancellable = nil
        activeBooking = nil
        counterpartImageURL = nil
        counterpartName = nil
        elapsedSeconds = 0
        shiftStartDate = nil
        scheduledEndTime = nil

        // End Live Activity
        Task {
            await endLiveActivity()
        }
    }

    /// Dismiss Live Activity (Dynamic Island + Lock Screen) when user turns it off in settings.
    /// The shift continues; only the Live Activity display is removed.
    func dismissLiveActivity() {
        Task { @MainActor in
            await endLiveActivity()
            didDismissLiveActivityThisSession = true
        }
    }

    /// Query the database for an active shift at app launch.
    func checkForActiveShift(userID: String, userRole: UserRole) async {
        if !AppearanceManager.shared.activeSitterMode.showLiveActivity {
            await endLiveActivity()
            didDismissLiveActivityThisSession = true
        }
        do {
            let repo = BookingRepository()
            let bookings = try await repo.fetchBookings(userID: userID, userRole: userRole)
            print("[ShiftManager] checkForActiveShift: fetched \(bookings.count) bookings for \(userRole.rawValue) \(userID)")

            // Find an active booking: in_progress status OR confirmed + arrival + no finish
            if let active = bookings.first(where: { booking in
                booking.finishTime == nil && (
                    booking.status == .inProgress
                    || (booking.status == .confirmed && booking.arrivalTime != nil)
                )
            }) {
                print("[ShiftManager] Found active shift: booking \(active.id), status=\(active.status.rawValue), sitter=\(active.sitterName ?? "?"), arrival=\(active.arrivalTime ?? "nil")")
                startShift(booking: active, userRole: userRole)
            } else {
                // Log why no active booking was found
                let active = bookings.filter { $0.status == .inProgress }
                let confirmed = bookings.filter { $0.status == .confirmed }
                let withArrival = confirmed.filter { $0.arrivalTime != nil }
                let withoutFinish = withArrival.filter { $0.finishTime == nil }
                print("[ShiftManager] No active shift found. inProgress=\(active.count), confirmed=\(confirmed.count), withArrival=\(withArrival.count), withoutFinish=\(withoutFinish.count)")
                if isActive {
                    endShift()
                }
            }
        } catch {
            print("[ShiftManager] Error checking for active shift: \(error)")
        }
    }

    // MARK: - Realtime Monitoring

    /// Start monitoring bookings via Realtime for active shifts.
    /// Call once from AppEntry after sign-in. Replaces the one-shot `checkForActiveShift`.
    func startMonitoring(userID: String, userRole: UserRole) async {
        monitoredUserID = userID
        monitoredUserRole = userRole

        // Initial check
        await checkForActiveShift(userID: userID, userRole: userRole)

        // Set up Realtime subscription (if not already)
        guard realtimeChannel == nil else { return }

        let client = SupabaseClientFactory.shared
        let channel = client.realtimeV2.channel("shift_monitor_\(userID)")

        let column = userRole == .parent ? "parent_id" : "sitter_id"

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "bookings",
            filter: "\(column)=eq.\(userID)"
        )

        await channel.subscribe()
        realtimeChannel = channel
        print("[ShiftManager] Realtime monitoring started for \(userRole.rawValue) \(userID)")

        Task { [weak self] in
            for await _ in changes {
                guard let self,
                      let uid = self.monitoredUserID,
                      let role = self.monitoredUserRole else { return }
                print("[ShiftManager] Realtime change detected — re-checking for active shift")
                await self.checkForActiveShift(userID: uid, userRole: role)
            }
        }
    }

    /// Stop Realtime monitoring (e.g. on logout).
    func stopMonitoring() async {
        if let channel = realtimeChannel {
            await channel.unsubscribe()
            realtimeChannel = nil
        }
        monitoredUserID = nil
        monitoredUserRole = nil
        print("[ShiftManager] Realtime monitoring stopped")
    }

    // MARK: - Live Activity

    private func startLiveActivity(booking: Booking, userRole: UserRole) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            print("[ShiftManager] Live Activities are not enabled.")
            return
        }

        guard AppearanceManager.shared.activeSitterMode.showLiveActivity else {
            print("[ShiftManager] Live Activities are disabled in settings.")
            return
        }

        // Download and resize profile image for the widget payload (4KB limit)
        var imageData: Data?
        if let url = counterpartImageURL {
            if let downloadedData = try? await URLSession.shared.data(from: url).0,
               let image = UIImage(data: downloadedData) {
                // Resize to a small thumbnail (e.g., 100x100) and compress heavily
                imageData = image.preparingThumbnail(of: CGSize(width: 80, height: 80))?
                    .jpegData(compressionQuality: 0.5)
            }
        }

        let endTime = scheduledEndTime ?? Date().addingTimeInterval(3600)

        let attributes = ShiftActivityAttributes(
            counterpartName: counterpartName ?? "—",
            counterpartImageData: imageData,
            shiftStartTime: shiftStartDate ?? Date(),
            scheduledEndTime: endTime,
            userRole: userRole.rawValue
        )

        let initialState = ShiftActivityAttributes.ContentState(
            isOvertime: false,
            status: "פעיל",
            overtimeStartDate: nil
        )

        let content = ActivityContent(state: initialState, staleDate: nil)

        do {
            currentActivity = try Activity.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
            print("[ShiftManager] Live Activity started: \(currentActivity?.id ?? "?")")
        } catch {
            print("[ShiftManager] Failed to start Live Activity: \(error)")
        }
    }

    private func updateLiveActivity() async {
        let state = ShiftActivityAttributes.ContentState(
            isOvertime: isOvertime,
            status: isOvertime ? "שעות נוספות" : "פעיל",
            overtimeStartDate: isOvertime ? scheduledEndTime : nil
        )
        let content = ActivityContent(state: state, staleDate: nil)

        for activity in Activity<ShiftActivityAttributes>.activities {
            await activity.update(content)
        }
        print("[ShiftManager] Live Activity updated — overtime: \(isOvertime)")
    }

    private func endLiveActivity() async {
        let finalState = ShiftActivityAttributes.ContentState(
            isOvertime: false,
            status: "הסתיים",
            overtimeStartDate: nil
        )
        let content = ActivityContent(state: finalState, staleDate: nil)

        for activity in Activity<ShiftActivityAttributes>.activities {
            await activity.end(content, dismissalPolicy: .default)
        }
        currentActivity = nil
        print("[ShiftManager] Live Activity ended.")
    }

    // MARK: - Helpers

    private func parseTime(_ time: String) -> Date? {
        let trimmed = String(time.prefix(5)) // "HH:mm:ss" → "HH:mm"
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.date(from: trimmed)
    }

    /// Compute the absolute scheduled end date from the booking's date + endTime.
    private func computeScheduledEndDate(booking: Booking) -> Date {
        let cal = Calendar.current

        // Try to combine booking date + end time
        if let bookingDate = booking.date,
           let endParsed = parseTime(booking.endTime) {
            let endComponents = cal.dateComponents([.hour, .minute], from: endParsed)
            var dateComponents = cal.dateComponents([.year, .month, .day], from: bookingDate)
            dateComponents.hour = endComponents.hour
            dateComponents.minute = endComponents.minute
            if let result = cal.date(from: dateComponents) {
                return result
            }
        }

        // Fallback: compute duration from startTime/endTime strings
        if let startParsed = parseTime(booking.startTime),
           let endParsed = parseTime(booking.endTime) {
            let duration = endParsed.timeIntervalSince(startParsed)
            if duration > 0 {
                return (shiftStartDate ?? Date()).addingTimeInterval(duration)
            }
        }

        // Last resort: assume 1 hour shift
        return (shiftStartDate ?? Date()).addingTimeInterval(3600)
    }

    /// Ensures the URL is absolute, prepending Supabase storage base if needed.
    private func resolveAbsoluteURL(_ url: URL?) -> URL? {
        guard let url else { return nil }
        if url.scheme != nil { return url }

        // If it's a relative path, assume it's a Supabase storage path
        let base = "https://yvrceukiwbbswrqrakek.supabase.co/storage/v1/object/public/profiles/"
        return URL(string: base)?.appendingPathComponent(url.path)
    }
}

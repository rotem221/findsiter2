// CalendarManager.swift
// Findsiter
//
// Manages interactions with the device calendar using EventKit.

import Foundation
import EventKit
import Observation

@Observable
@MainActor
final class CalendarManager {
    static let shared = CalendarManager()
    
    private let eventStore = EKEventStore()
    
    var authorizationStatus: EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }
    
    var isAuthorized: Bool {
        if #available(iOS 17.0, *) {
            return authorizationStatus == .fullAccess || authorizationStatus == .writeOnly
        } else {
            return authorizationStatus == .authorized
        }
    }
    
    var calendars: [EKCalendar] = []
    
    init() {
        // Initial fetch if already authorized
        if isAuthorized {
            Task { self.fetchCalendars() }
        }
    }
    
    // MARK: - Permissions
    
    func requestAccess() async -> Bool {
        do {
            let granted: Bool
            if #available(iOS 17.0, *) {
                granted = try await eventStore.requestFullAccessToEvents()
            } else {
                granted = try await eventStore.requestAccess(to: .event)
            }
            
            if granted {
                await fetchCalendars()
            }
            return granted
        } catch {
            print("Error requesting calendar access: \(error)")
            return false
        }
    }
    
    // MARK: - Calendars
    
    func fetchCalendars() {
        calendars = eventStore.calendars(for: .event)
            .filter { $0.allowsContentModifications }
            .sorted { $0.title < $1.title }
    }
    
    func getCalendar(byIdentifier identifier: String) -> EKCalendar? {
        return eventStore.calendar(withIdentifier: identifier)
    }
    
    // MARK: - Events
    
    func addBookingEvent(booking: Booking, to calendar: EKCalendar) async throws -> String {
        guard isAuthorized else { throw CalendarError.notAuthorized }
        
        let event = EKEvent(eventStore: eventStore)
        event.calendar = calendar
        
        // Title
        let name = booking.sitterName ?? booking.parentName ?? "משתמש"
        event.title = "תיאום עם \(name)"
        
        // Dates
        // Assuming booking.date is valid, start/end times are HH:mm strings
        guard let date = booking.date,
              let start = combine(date: date, time: booking.startTime),
              let end = combine(date: date, time: booking.endTime) else {
            throw CalendarError.invalidDate
        }
        
        event.startDate = start
        event.endDate = end
        
        // Location & Notes
        event.location = booking.parentCity ?? booking.sitterCity
        
        var notes = "תיאום בייביסיטר דרך FindSiter"
        if let bookingNotes = booking.notes, !bookingNotes.isEmpty {
            notes += "\n\nהערות: \(bookingNotes)"
        }
        event.notes = notes
        
        // Alarms
        event.addAlarm(EKAlarm(relativeOffset: -3600)) // 1 hour before
        event.addAlarm(EKAlarm(relativeOffset: -900))  // 15 minutes before
        
        try eventStore.save(event, span: .thisEvent)
        return event.eventIdentifier
    }
    
    // MARK: - Helpers
    
    private func combine(date: Date, time: String) -> Date? {
        let calendar = Calendar.current
        let components = time.split(separator: ":").compactMap { Int($0) }
        guard components.count == 2 else { return nil }
        
        return calendar.date(bySettingHour: components[0], minute: components[1], second: 0, of: date)
    }
}

enum CalendarError: Error {
    case notAuthorized
    case invalidDate
    case saveFailed
}

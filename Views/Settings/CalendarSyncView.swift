// CalendarSyncView.swift
// Findsiter
//
// Allows the user to sync bookings with their device calendar.

import SwiftUI
import EventKit

struct CalendarSyncView: View {
    @Environment(AuthViewModel.self) private var authViewModel
    @State private var calendarManager = CalendarManager()
    @State private var bookings: [Booking] = []
    
    @AppStorage("calendar_auto_sync_enabled") private var autoSyncEnabled = false
    @AppStorage("preferred_calendar_id") private var preferredCalendarID: String = ""
    
    @State private var showingCalendarPicker = false
    @State private var isSyncing = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    
    var body: some View {
        List {
            // Connection Status
            Section {
                HStack(spacing: FSSpacing.md) {
                    Circle()
                        .fill(isCalendarConnected ? Color.fsSuccess : Color.fsDestructive)
                        .frame(width: 48, height: 48)
                        .overlay {
                            Image(systemName: isCalendarConnected ? "checkmark" : "exclamationmark")
                                .foregroundStyle(.white)
                                .font(.title3.bold())
                        }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text(isCalendarConnected ? "יומן מחובר" : "יומן לא מחובר")
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsLabel)
                        
                        if let cal = selectedCalendar {
                            Text(cal.title)
                                .font(.fsSubheadline)
                                .foregroundStyle(Color.fsSecondaryLabel)
                        } else {
                            Text("לא נבחר יומן")
                                .font(.fsCaption)
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                    }
                    
                    Spacer()
                }
                .padding(.vertical, 8)
                
                if !isCalendarConnected {
                    Button {
                        handleConnect()
                    } label: {
                        Text("חבר יומן")
                            .font(.fsBody.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color.fsTint)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                } else {
                     Button(role: .destructive) {
                        disconnectCalendar()
                    } label: {
                        Label("נתק יומן", systemImage: "trash")
                    }
                }
            } header: {
                Text("סטטוס חיבור")
            }
            
            // Sync Settings
            if isCalendarConnected {
                Section(header: Text("הגדרות סנכרון")) {
                    Toggle("סנכרון אוטומטי", isOn: $autoSyncEnabled)
                        .tint(Color.fsTint)
                    
                    Text("הוסף תיאומים ליומן אוטומטית לאחר אישור.")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }
                
                // Manual Sync
                Section(header: Text("סנכרון ידני")) {
                    Button {
                        Task { await syncAllBookings() }
                    } label: {
                        HStack {
                            if isSyncing {
                                ProgressView()
                                    .padding(.trailing, 8)
                            }
                            Text("סנכרן את כל התיאומים העתידיים")
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .foregroundStyle(Color.fsTint)
                    }
                    .disabled(isSyncing)
                }
            }
            
            // Info
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Label("טיפ", systemImage: "lightbulb.fill")
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsTint)
                    
                    Text("כשתפעיל סנכרון אוטומטי, כל תיאום שיאושר יתווסף ישירות ליומן שלך עם תזכורות (שעה לפני ו-15 דקות לפני).")
                        .font(.fsBody)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }
                .padding(.vertical, 8)
            }
        }
        .navigationTitle("ניהול יומן")
        .confirmationDialog("בחר יומן", isPresented: $showingCalendarPicker, titleVisibility: .visible) {
            ForEach(calendarManager.calendars, id: \.calendarIdentifier) { calendar in
                Button(calendar.title) {
                    selectCalendar(calendar)
                }
            }
            Button("ביטול", role: .cancel) { }
        } message: {
            Text("בחר את היומן אליו תרצה לסנכרן את התיאומים")
        }
        .alert(isPresented: .constant(errorMessage != nil || successMessage != nil)) {
            if let error = errorMessage {
                return Alert(title: Text("שגיאה"), message: Text(error), dismissButton: .default(Text("אישור")) {
                    errorMessage = nil
                })
            } else {
                 return Alert(title: Text("הצלחה"), message: Text(successMessage ?? ""), dismissButton: .default(Text("מעולה")) {
                    successMessage = nil
                })
            }
        }
        .task {
            // Load bookings if needed (for count or sync)
            if let user = authViewModel.currentUser {
                do {
                    let repo = BookingRepository()
                    bookings = try await repo.fetchBookings(userID: user.id, userRole: user.role)
                } catch {
                    print("Error loading bookings for sync: \(error)")
                }
            }
        }
    }
    
    // MARK: - Logic
    
    private var isCalendarConnected: Bool {
        !preferredCalendarID.isEmpty
    }
    
    private var selectedCalendar: EKCalendar? {
        guard !preferredCalendarID.isEmpty else { return nil }
        return calendarManager.getCalendar(byIdentifier: preferredCalendarID)
    }
    
    private func handleConnect() {
        Task {
            if await calendarManager.requestAccess() {
                // If only 1 calendar, pick it automatically
                if calendarManager.calendars.count == 1 {
                    selectCalendar(calendarManager.calendars.first!)
                } else {
                    showingCalendarPicker = true
                }
            } else {
                errorMessage = "נדרשת הרשאה לגישה ליומן. אנא אפשר גישה בהגדרות המכשיר."
            }
        }
    }
    
    private func selectCalendar(_ calendar: EKCalendar) {
        preferredCalendarID = calendar.calendarIdentifier
        successMessage = "היומן חובר בהצלחה!"
    }
    
    private func disconnectCalendar() {
        preferredCalendarID = ""
        autoSyncEnabled = false
    }
    
    private func syncAllBookings() async {
        guard let calendar = selectedCalendar else { return }
        isSyncing = true
        
        var addedCount = 0
        
        for booking in bookings {
            // Filter only future bookings
            if let date = booking.date, date >= Date() { // Simple check, ideally check time too
               do {
                   _ = try await calendarManager.addBookingEvent(booking: booking, to: calendar)
                   addedCount += 1
               } catch {
                   print("Failed to sync booking \(booking.id): \(error)")
               }
            }
        }
        
        isSyncing = false
        successMessage = "סונכרנו \(addedCount) תיאומים ליומן."
    }
}

#Preview {
    NavigationView {
        CalendarSyncView()
           .environment(AuthViewModel(repository: MockAuthRepository()))
    }
}

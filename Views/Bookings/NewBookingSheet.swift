// NewBookingSheet.swift
// Findsiter
//
// Full booking request flow. The parent selects a date,
// start/end times, kids, and optional notes, then sends a
// booking request to the sitter. Native iOS design.

import SwiftUI
import Supabase

struct NewBookingSheet: View {

    let sitter: AppUser

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var primaryAccent: Color {
        colorScheme == .light ? Color(red: 49/255, green: 47/255, blue: 55/255) : Color.fsTint
    }
    private var calendarTint: Color {
        colorScheme == .light ? Color(red: 180/255, green: 130/255, blue: 20/255) : Color.fsTint
    }

    // MARK: - Form State

    @State private var selectedDates: Set<DateComponents> = []
    @State private var startTime = Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var endTime = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var notes = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var showSuccess = false
    @State private var createdBookingsCount = 0

    // Kids selection
    @State private var kids: [Kid] = []
    @State private var selectedKidIDs: Set<String> = []
    @State private var isLoadingKids = false

    // AI notes
    @State private var isGeneratingNotes = false
    @State private var aiNotesCount = 0

    private let repository = BookingRepository()

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }

    private var canGenerateNotes: Bool { aiNotesCount < 3 }

    /// All selected dates sorted chronologically.
    private var sortedSelectedDates: [Date] {
        let cal = Calendar.current
        return selectedDates.compactMap { cal.date(from: $0) }.sorted()
    }

    /// The first selected date (used as reference for time pickers and availability).
    private var primaryDate: Date {
        sortedSelectedDates.first ?? Date()
    }

    /// Whether this is an overnight booking (end time ≤ start time, e.g. 22:00→01:00).
    private var isOvernightBooking: Bool {
        endTime.timeIntervalSince(startTime) <= 0
    }

    /// Computed duration in hours.
    /// Handles overnight bookings: if end <= start (e.g. 23:00 → 01:00), adds 24 hours.
    private var durationHours: Double {
        var diff = endTime.timeIntervalSince(startTime)
        if diff <= 0 { diff += 24 * 3600 } // overnight
        return max(diff / 3600, 0)
    }

    /// Whether any of the selected dates is a weekend (Israeli: Friday/Saturday).
    private var hasAnyWeekendDate: Bool {
        guard sitter.weekendPremiumEnabled == true else { return false }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return sortedSelectedDates.contains { sitter.isIsraeliWeekendDate(df.string(from: $0)) }
    }

    /// Whether the selected date is a weekend (Israeli: Friday/Saturday).
    private var isWeekendDate: Bool {
        sitter.isIsraeliWeekendDate(selectedDateString)
    }

    /// Whether the sitter charges a weekend premium and selected date is weekend.
    private var hasWeekendPremium: Bool {
        sitter.weekendPremiumEnabled == true && hasAnyWeekendDate
    }

    private var selectedDateString: String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: primaryDate)
    }

    /// Total estimated price across all selected dates, with per-day weekend multiplier.
    private var estimatedPrice: Double {
        let rate = sitter.minPrice ?? 50
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let dates = sortedSelectedDates
        guard !dates.isEmpty else { return rate * durationHours }
        return dates.reduce(0.0) { total, date in
            let dateStr = df.string(from: date)
            let multiplier = sitter.weekendMultiplier(for: dateStr)
            return total + rate * durationHours * multiplier
        }
    }

    /// Price for a single day (using primary date).
    private var singleDayPrice: Double {
        let rate = sitter.minPrice ?? 50
        let multiplier = sitter.weekendMultiplier(for: selectedDateString)
        return rate * durationHours * multiplier
    }

    /// Hebrew weekday for the primary selected date.
    private var selectedDayName: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateFormat = "EEEE"
        return f.string(from: primaryDate)
    }

    private var isDateAvailable: Bool {
        // All selected dates must be available
        sortedSelectedDates.allSatisfy { sitter.isAvailable(on: $0) }
    }

    /// Are there any dates where the sitter is unavailable?
    private var unavailableDates: [Date] {
        sortedSelectedDates.filter { !sitter.isAvailable(on: $0) }
    }

    /// Display names for unavailable dates.
    private var unavailableDateNames: String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "he_IL")
        df.dateFormat = "EEEE d/M"
        return unavailableDates.map { df.string(from: $0) }.joined(separator: ", ")
    }

    private var availableHours: [String] {
        let all = sitter.availableHours(on: primaryDate)

        // If the primary date is today, filter out hours that have already passed
        if Calendar.current.isDateInToday(primaryDate) {
            let currentHour = Calendar.current.component(.hour, from: Date())
            let currentMinute = Calendar.current.component(.minute, from: Date())

            return all.filter { hourStr in
                guard let h = hourInt(hourStr) else { return false }
                let m = minuteInt(hourStr)

                // Small hours (00:00-05:00) are "tonight after midnight" —
                // they're always in the future if we're currently in daytime/evening
                if h < 6 && currentHour >= 6 {
                    return true
                }

                if h > currentHour { return true }
                if h == currentHour && m >= currentMinute { return true }
                return false
            }
        }

        return all
    }

    /// End time options: hours after the selected start time.
    /// Supports overnight bookings and night-only availability.
    /// Uses a "night-aware" comparison where hours wrap around midnight:
    /// 22 → 23 → 00 → 01 → ... → 05 (all considered sequential).
    private var endTimeOptions: [String] {
        let startStr = timeToHourString(startTime)
        guard let startH = hourInt(startStr) else { return [] }

        let all = sitter.availableHours(on: primaryDate)

        // If the primary date is today, also filter end times by current time
        let pool: [String]
        if Calendar.current.isDateInToday(primaryDate) {
            let currentHour = Calendar.current.component(.hour, from: Date())
            let currentMinute = Calendar.current.component(.minute, from: Date())

            pool = all.filter { hourStr in
                guard let h = hourInt(hourStr) else { return false }
                let m = minuteInt(hourStr)

                // Small hours (00:00-05:00) are "tonight after midnight" — always future during daytime
                if h < 6 && currentHour >= 6 {
                    return true
                }

                if h > currentHour { return true }
                if h == currentHour && m >= currentMinute { return true }
                return false
            }
        } else {
            pool = all
        }

        /// Convert hour to a "night-linear" value so that
        /// 22→22, 23→23, 0→24, 1→25, 2→26, 3→27, 4→28, 5→29
        /// This allows simple > comparison for overnight sequences.
        func nightLinear(_ h: Int) -> Int {
            if h < 6 { return h + 24 }
            return h
        }

        let startLinear = nightLinear(startH)

        return pool.filter { hourStr in
            guard let h = hourInt(hourStr) else { return false }
            let endLinear = nightLinear(h)

            // End must be strictly after start in night-linear space
            return endLinear > startLinear
        }
    }

    private func hourInt(_ timeStr: String) -> Int? {
        let parts = timeStr.split(separator: ":")
        guard parts.count == 2 else { return nil }
        return Int(parts[0])
    }

    private func minuteInt(_ timeStr: String) -> Int {
        let parts = timeStr.split(separator: ":")
        guard parts.count == 2, let m = Int(parts[1]) else { return 0 }
        return m
    }

    var body: some View {
        NavigationStack {
            if showSuccess {
                successView
            } else {
                formContent
            }
        }
    }

    // MARK: - Form Content

    private var formContent: some View {
        ScrollView {
            VStack(spacing: FSSpacing.lg) {
                // Sitter header
                sitterHeader

                // Date picker section
                dateSection

                // Time picker section
                timeSection

                // Summary
                summarySection

                // Kids selection
                kidsSection

                // Notes with AI assist
                notesSection

                // Error
                if let error = errorMessage {
                    Text(error)
                        .font(.fsFootnote)
                        .foregroundStyle(Color.fsDestructive)
                        .multilineTextAlignment(.center)
                }

                // Submit
                submitButton
            }
            .padding(FSSpacing.lg)
        }
        .background(Color.fsGroupedBackground)
        .navigationTitle("הזמנת בייביסיטר")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("ביטול") { dismiss() }
            }
        }
        .task {
            await loadKids()
        }
        .onChange(of: startTime) { _, newStart in
            autoSetEndTime(from: newStart)
        }
        .onChange(of: selectedDates) { _, _ in
            autoSelectFirstAvailableTime()
        }
    }

    // MARK: - Sitter Header

    private var sitterHeader: some View {
        HStack(spacing: FSSpacing.md) {
            // Avatar
            ZStack {
                Circle()
                    .fill(Color.fsTertiaryFill)
                    .frame(width: 56, height: 56)

                if let url = sitter.profileImageURL {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        AvatarPlaceholder(size: 52)
                    }
                    .frame(width: 52, height: 52)
                    .clipShape(Circle())
                } else {
                    AvatarPlaceholder(size: 52)
                }
            }

            VStack(alignment: .leading, spacing: FSSpacing.xxs) {
                Text(sitter.name)
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)

                if let city = sitter.cityDisplayName {
                    Label(city, systemImage: "mappin")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }

                if let rating = sitter.rating {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                        Text(String(format: "%.1f", rating))
                            .font(.fsCaption)
                            .fontWeight(.semibold)
                        if let count = sitter.reviewCount {
                            Text("(\(count))")
                                .font(.fsCaption)
                                .foregroundStyle(Color.fsTertiaryLabel)
                        }
                    }
                }
            }

            Spacer()

            // Price badge
            if let price = sitter.priceRangeDisplay {
                VStack(spacing: 2) {
                    Text(price)
                        .font(.fsHeadline)
                        .foregroundStyle(primaryAccent)
                    Text("לשעה")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
            }
        }
        .padding(FSSpacing.md)
        .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))
    }

    // MARK: - Date Section

    private var dateSection: some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            HStack {
                Label("בחירת תאריכים", systemImage: "calendar")
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)

                Spacer()

                if selectedDates.count > 1 {
                    Text("\(selectedDates.count) תאריכים")
                        .font(.fsCaption)
                        .fontWeight(.semibold)
                        .foregroundStyle(primaryAccent)
                        .padding(.horizontal, FSSpacing.sm)
                        .padding(.vertical, FSSpacing.xxxs)
                        .background(primaryAccent.opacity(0.12), in: Capsule())
                }
            }

            MultiDatePicker(
                "תאריכים",
                selection: $selectedDates,
                in: Date()...
            )
            .environment(\.locale, Locale(identifier: "he_IL"))
            .tint(calendarTint)
            .padding(FSSpacing.sm)
            .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))

            // Selected dates summary
            if selectedDates.count > 1 {
                selectedDatesSummary
            }

            // Unavailability warnings
            if !unavailableDates.isEmpty {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                    Text("הבייביסיטר אינה זמינה ב: \(unavailableDateNames)")
                        .font(.fsCaption)
                }
                .foregroundStyle(Color.fsWarning)
                .padding(.horizontal, FSSpacing.xs)
            } else if selectedDates.isEmpty {
                HStack {
                    Image(systemName: "info.circle")
                        .font(.system(size: 12))
                    Text("בחר לפחות תאריך אחד")
                        .font(.fsCaption)
                }
                .foregroundStyle(Color.fsTertiaryLabel)
                .padding(.horizontal, FSSpacing.xs)
            }
        }
    }

    /// Compact summary of selected dates (shown when >1 date selected).
    private var selectedDatesSummary: some View {
        let df = hebrewShortDateFormatter

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: FSSpacing.xs) {
                ForEach(sortedSelectedDates, id: \.timeIntervalSinceReferenceDate) { date in
                    let dateStr = df.string(from: date)
                    let isAvail = sitter.isAvailable(on: date)
                    HStack(spacing: 4) {
                        if !isAvail {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(Color.fsWarning)
                        }
                        Text(dateStr)
                            .font(.system(size: 12, weight: .medium))
                        Button {
                            removeDate(date)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                        }
                    }
                    .foregroundStyle(
                        colorScheme == .light
                            ? Color.white
                            : (isAvail ? Color.fsLabel : Color.fsWarning)
                    )
                    .padding(.horizontal, FSSpacing.sm)
                    .padding(.vertical, FSSpacing.xxs)
                    .background(
                        colorScheme == .light
                            ? (isAvail
                                ? Color(red: 49/255, green: 47/255, blue: 55/255)
                                : Color.fsWarning)
                            : (isAvail ? primaryAccent.opacity(0.1) : Color.fsWarning.opacity(0.1)),
                        in: Capsule()
                    )
                }
            }
        }
    }

    private func removeDate(_ date: Date) {
        let cal = Calendar.current
        selectedDates = selectedDates.filter { comps in
            guard let compDate = cal.date(from: comps) else { return true }
            return !cal.isDate(compDate, inSameDayAs: date)
        }
    }

    // MARK: - Time Section

    private var timeSection: some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            Label("בחירת שעות", systemImage: "clock")
                .font(.fsHeadline)
                .foregroundStyle(Color.fsLabel)

            HStack(spacing: FSSpacing.md) {
                // Start time
                VStack(spacing: FSSpacing.xxs) {
                    Text("התחלה")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsSecondaryLabel)

                    if availableHours.isEmpty {
                        Text("--:--")
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsTertiaryLabel)
                    } else {
                        Picker("שעת התחלה", selection: $startTime) {
                            ForEach(availableHours, id: \.self) { hourStr in
                                if let date = parseTimeString(hourStr) {
                                    Text(hourStr).tag(date)
                                }
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(primaryAccent)
                    }
                }
                .frame(maxWidth: .infinity)

                // Arrow
                Image(systemName: "arrow.left")
                    .font(.title3)
                    .foregroundStyle(Color.fsTertiaryLabel)

                // End time
                VStack(spacing: FSSpacing.xxs) {
                    Text("סיום")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsSecondaryLabel)

                    if availableHours.isEmpty {
                        Text("--:--")
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsTertiaryLabel)
                    } else {
                        Picker("שעת סיום", selection: $endTime) {
                            ForEach(endTimeOptions, id: \.self) { hourStr in
                                if let date = parseTimeString(hourStr) {
                                    Text(hourStr).tag(date)
                                }
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(primaryAccent)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(FSSpacing.md)
            .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))

            // Overnight indicator
            if isOvernightBooking {
                HStack(spacing: FSSpacing.xs) {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 13))
                    Text("לילה — מסתיים ביום שלמחרת")
                        .font(.fsCaption)
                        .fontWeight(.medium)
                }
                .foregroundStyle(primaryAccent)
                .padding(.horizontal, FSSpacing.xs)
            }
        }
    }

    /// When date changes, pick the first available start hour and auto-set end.
    private func autoSelectFirstAvailableTime() {
        let hours = availableHours
        guard let firstHour = hours.first,
              let date = parseTimeString(firstHour) else { return }

        // Only update if the current selection is no longer valid
        let currentStr = timeToHourString(startTime)
        if !hours.contains(currentStr) {
            startTime = date
        }
        autoSetEndTime(from: startTime)
    }

    /// When start time changes, auto-set end time to +1 hour (if available).
    private func autoSetEndTime(from newStart: Date) {
        guard let oneHourLater = Calendar.current.date(byAdding: .hour, value: 1, to: newStart) else { return }
        let targetStr = timeToHourString(oneHourLater)

        // Try to find exact +1 hour in available options
        if let match = endTimeOptions.first(where: { $0 == targetStr }),
           let date = parseTimeString(match) {
            endTime = date
            return
        }

        // Otherwise pick the first available end time after start
        if let firstAfter = endTimeOptions.first,
           let date = parseTimeString(firstAfter) {
            endTime = date
        }
    }

    private func parseTimeString(_ time: String) -> Date? {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.date(from: time)
    }

    private func timeToHourString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    // MARK: - Summary Section

    private var summarySection: some View {
        VStack(spacing: FSSpacing.sm) {
            // Weekend premium banner
            if hasWeekendPremium {
                HStack(spacing: FSSpacing.xs) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 14))
                    Text("הבייביסיטר גובה \(Int(sitter.weekendPremiumPercent ?? 20))% יותר בסוף השבוע")
                        .font(.fsCaption)
                        .fontWeight(.medium)
                }
                .foregroundStyle(Color.fsWarning)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(FSSpacing.sm)
                .background(Color.fsWarning.opacity(0.1), in: RoundedRectangle(cornerRadius: FSRadius.sm))
            }

            // Dates info
            if sortedSelectedDates.count <= 1 {
                HStack {
                    Label("יום", systemImage: "calendar.day.timeline.leading")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                    Spacer()
                    Text(selectedDayName)
                        .font(.fsBody)
                        .foregroundStyle(Color.fsLabel)
                }
            } else {
                HStack {
                    Label("תאריכים", systemImage: "calendar.day.timeline.leading")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                    Spacer()
                    Text("\(sortedSelectedDates.count) ימים")
                        .font(.fsBody)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.fsLabel)
                }
            }

            Divider()

            HStack {
                Label("משך ליום", systemImage: "hourglass")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                Spacer()
                Text(String(format: "%.1f שעות", durationHours))
                    .font(.fsBody)
                    .foregroundStyle(Color.fsLabel)
            }

            // Per-day breakdown for multi-day bookings
            if sortedSelectedDates.count > 1 {
                Divider()
                multiDayPriceBreakdown
            }

            Divider()

            HStack {
                Label(sortedSelectedDates.count > 1 ? "סה״כ מחיר משוער" : "מחיר משוער", systemImage: "sheqelsign.circle")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("₪\(Int(estimatedPrice))")
                        .font(.fsHeadline)
                        .foregroundStyle(primaryAccent)
                    if hasWeekendPremium && sortedSelectedDates.count <= 1 {
                        let basePrice = (sitter.minPrice ?? 50) * durationHours
                        Text("₪\(Int(basePrice)) + תוספת סופ״ש")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.fsWarning)
                    }
                }
            }
        }
        .padding(FSSpacing.md)
        .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))
    }

    /// Date formatter for per-day display (Hebrew short weekday + date).
    private var hebrewShortDateFormatter: DateFormatter {
        let df = DateFormatter()
        df.locale = Locale(identifier: "he_IL")
        df.dateFormat = "EEE d/M"
        return df
    }

    /// ISO date formatter for price calculations.
    private var isoDateFormatter: DateFormatter {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df
    }

    /// Per-day price breakdown for multi-day bookings.
    private var multiDayPriceBreakdown: some View {
        let df = hebrewShortDateFormatter
        let isoFmt = isoDateFormatter
        let rate = sitter.minPrice ?? 50

        return VStack(spacing: FSSpacing.xxs) {
            ForEach(sortedSelectedDates, id: \.timeIntervalSinceReferenceDate) { date in
                let dateStr = isoFmt.string(from: date)
                let multiplier = sitter.weekendMultiplier(for: dateStr)
                let dayPrice = rate * durationHours * multiplier
                let isWeekend = sitter.weekendPremiumEnabled == true && sitter.isIsraeliWeekendDate(dateStr)

                HStack {
                    HStack(spacing: FSSpacing.xxs) {
                        Text(df.string(from: date))
                            .font(.system(size: 12))
                            .foregroundStyle(Color.fsSecondaryLabel)
                        if isWeekend {
                            Text("סופ״ש")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Color.fsWarning)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.fsWarning.opacity(0.12), in: Capsule())
                        }
                    }
                    Spacer()
                    Text("₪\(Int(dayPrice))")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.fsLabel)
                }
            }
        }
    }

    // MARK: - Kids Selection Section

    private var kidsSection: some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            HStack {
                Label("על מי שומרים?", systemImage: "figure.2.and.child.holdinghands")
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)

                Spacer()

                if !selectedKidIDs.isEmpty {
                    Text("\(selectedKidIDs.count) נבחרו")
                        .font(.fsCaption)
                        .foregroundStyle(primaryAccent)
                }
            }

            if isLoadingKids {
                HStack {
                    Spacer()
                    ProgressView()
                        .controlSize(.small)
                    Spacer()
                }
                .padding(FSSpacing.md)
                .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))
            } else if kids.isEmpty {
                HStack(spacing: FSSpacing.xs) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 13))
                    Text("לא נמצאו ילדים בפרופיל שלך")
                        .font(.fsCaption)
                }
                .foregroundStyle(Color.fsTertiaryLabel)
                .padding(FSSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))
            } else {
                VStack(spacing: 0) {
                    ForEach(kids) { kid in
                        let isSelected = selectedKidIDs.contains(kid.id)

                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                                if isSelected {
                                    selectedKidIDs.remove(kid.id)
                                } else {
                                    selectedKidIDs.insert(kid.id)
                                }
                            }
                        } label: {
                            HStack(spacing: FSSpacing.md) {
                                // Gender avatar circle (iOS style)
                                ZStack {
                                    Circle()
                                        .fill(
                                            isSelected
                                            ? (kid.gender == "female" ? Color.pink.opacity(0.15) : Color.blue.opacity(0.15))
                                            : Color.fsTertiaryFill
                                        )
                                        .frame(width: 40, height: 40)

                                    Image(systemName: kid.gender == "female" ? "figure.dress.line.vertical.figure" : "figure.stand")
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundStyle(
                                            isSelected
                                            ? (kid.gender == "female" ? .pink : .blue)
                                            : Color.fsSecondaryLabel
                                        )
                                }

                                // Name + details
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(kid.name)
                                        .font(.fsBody)
                                        .fontWeight(.medium)
                                        .foregroundStyle(Color.fsLabel)

                                    HStack(spacing: FSSpacing.xs) {
                                        if let genderDisplay = kid.genderDisplay {
                                            Text(genderDisplay)
                                                .font(.fsCaption)
                                                .foregroundStyle(Color.fsSecondaryLabel)
                                        }
                                        if let age = kid.age, !age.isEmpty {
                                            Text("גיל \(age)")
                                                .font(.fsCaption)
                                                .foregroundStyle(Color.fsSecondaryLabel)
                                        }
                                    }
                                }

                                Spacer()

                                if let allergies = kid.allergies, !allergies.isEmpty {
                                    HStack(spacing: 3) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.system(size: 10))
                                        Text("אלרגיה")
                                            .font(.system(size: 11, weight: .medium))
                                    }
                                    .foregroundStyle(Color.fsWarning)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.fsWarning.opacity(0.12), in: Capsule())
                                }

                                // Checkmark (iOS style)
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22))
                                    .foregroundStyle(isSelected ? primaryAccent : Color.fsTertiaryLabel)
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .padding(.horizontal, FSSpacing.md)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)

                        if kid.id != kids.last?.id {
                            Divider()
                                .padding(.leading, FSSpacing.md + 40 + FSSpacing.md)
                        }
                    }
                }
                .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))

                if selectedKidIDs.isEmpty {
                    HStack(spacing: FSSpacing.xxs) {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: 12))
                        Text("יש לבחור לפחות ילד אחד")
                            .font(.fsCaption)
                    }
                    .foregroundStyle(Color.fsWarning)
                }
            }
        }
    }

    // MARK: - Notes with AI Assist

    private let maxNotesLength = 400

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: FSSpacing.xs) {
            HStack {
                Label("הערות (אופציונלי)", systemImage: "note.text")
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)

                Spacer()

                // AI Assist button with remaining uses
                Button {
                    Task { await generateAINotes() }
                } label: {
                    HStack(spacing: 4) {
                        if isGeneratingNotes {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 13, weight: .medium))
                        }
                        Text("סיוע AI")
                            .font(.system(size: 13, weight: .medium))
                        if canGenerateNotes {
                            Text("(\(3 - aiNotesCount))")
                                .font(.system(size: 11, weight: .medium))
                        }
                    }
                    .padding(.horizontal, FSSpacing.sm)
                    .padding(.vertical, 4)
                    .background(canGenerateNotes ? primaryAccent.opacity(0.12) : Color.fsTertiaryFill)
                    .foregroundStyle(canGenerateNotes ? primaryAccent : Color.fsTertiaryLabel)
                    .clipShape(Capsule())
                }
                .disabled(!canGenerateNotes || isGeneratingNotes)
            }

            VStack(alignment: .trailing, spacing: FSSpacing.xxs) {
                TextField("הוסיפו פרטים חשובים לבייביסיטר...", text: $notes, axis: .vertical)
                    .lineLimit(6...10)
                    .disabled(isGeneratingNotes)
                    .onChange(of: notes) { _, newValue in
                        if newValue.count > maxNotesLength && !isGeneratingNotes {
                            notes = String(newValue.prefix(maxNotesLength))
                        }
                    }

                // Character counter
                Text("\(notes.count)/\(maxNotesLength)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(notes.count > maxNotesLength - 30 ? Color.fsWarning : Color.fsTertiaryLabel)
                    .monospacedDigit()
            }
            .padding(FSSpacing.sm)
            .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))
        }
    }

    // MARK: - Submit Button

    private var submitButtonLabel: String {
        let count = sortedSelectedDates.count
        return count > 1 ? "שליחת \(count) בקשות תיאום" : "שליחת בקשת תיאום"
    }

    private var submitButton: some View {
        Button {
            Task { await submitBooking() }
        } label: {
            if isSubmitting {
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, FSSpacing.actionButtonVPadding)
            } else {
                Label(submitButtonLabel, systemImage: "paperplane.fill")
                    .font(.fsHeadline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, FSSpacing.actionButtonVPadding)
            }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(isSubmitting || durationHours <= 0 || selectedDates.isEmpty || !unavailableDates.isEmpty || (selectedKidIDs.isEmpty && !kids.isEmpty))
    }

    // MARK: - Success View

    private var successView: some View {
        VStack(spacing: FSSpacing.xl) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(Color.fsSuccess)

            Text(createdBookingsCount > 1 ? "הבקשות נשלחו!" : "הבקשה נשלחה!")
                .font(.fsLargeTitle)
                .foregroundStyle(Color.fsLabel)

            VStack(spacing: FSSpacing.xs) {
                Text(createdBookingsCount > 1
                     ? "\(createdBookingsCount) בקשות תיאום נשלחו ל\(sitter.name)"
                     : "בקשת התיאום נשלחה ל\(sitter.name)")
                    .font(.fsBody)
                    .foregroundStyle(Color.fsSecondaryLabel)

                Text("תקבל/י התראה כשהבייביסיטר תאשר.")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsTertiaryLabel)
            }
            .multilineTextAlignment(.center)

            Spacer()

            Button {
                dismiss()
            } label: {
                Text("סגור")
                    .font(.fsHeadline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, FSSpacing.actionButtonVPadding)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(FSSpacing.lg)
        .background(Color.fsBackground)
        .navigationTitle("אישור")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: - Load Kids

    private func loadKids() async {
        guard let parentID = currentUser?.id else { return }
        isLoadingKids = true
        do {
            let result: [Kid] = try await SupabaseClientFactory.shared
                .from("kids")
                .select()
                .eq("parent_id", value: parentID)
                .order("created_at", ascending: true)
                .execute()
                .value
            kids = result
            // Auto-select all kids by default
            selectedKidIDs = Set(result.map(\.id))
        } catch {
            print("[NewBookingSheet] Failed to load kids: \(error)")
        }
        isLoadingKids = false
    }

    // MARK: - AI Notes Generation

    private func generateAINotes() async {
        guard canGenerateNotes else { return }
        guard let user = currentUser else { return }
        isGeneratingNotes = true

        let selectedKids = kids.filter { selectedKidIDs.contains($0.id) }
        let kidsInfo = selectedKids.map { kid in
            var info = kid.name
            if let gender = kid.genderDisplay { info += " (\(gender))" }
            if let age = kid.age, !age.isEmpty { info += ", גיל \(age)" }
            if let allergies = kid.allergies, !allergies.isEmpty { info += " — אלרגיות: \(allergies)" }
            return info
        }.joined(separator: "\n")

        let parentGender = user.gender == "male" ? "בלשון זכר" : user.gender == "female" ? "בלשון נקבה" : "בצורה ניטרלית"

        let prompt = """
        אתה עוזר להורה לכתוב הערה קצרה עבור בייביסיטר שתגיע לשמור על הילדים.
        ההערה צריכה לכלול מידע שימושי ורלוונטי לבייביסיטר.

        פרטי ההורה:
        שם: \(user.name)
        מין: \(user.gender ?? "לא צוין")

        פרטי הילדים:
        \(kidsInfo.isEmpty ? "לא צוינו ילדים" : kidsInfo)

        הוראות:
        1. כתוב בעברית טבעית, \(parentGender), בגוף ראשון
        2. הזכר את שמות הילדים בצורה טבעית
        3. אם יש אלרגיות — ציין אותן בבירור
        4. הוסף 1-2 פרטים שימושיים (למשל: שעת שינה, מזון מועדף, פעילויות שהילדים אוהבים)
        5. סיים בנימה חמה

        מגבלות חשובות:
        - אורך מקסימלי: 350 תווים בלבד. אל תעבור את המגבלה הזו בשום אופן!
        - אורך מומלץ: בין 100 ל-280 תווים
        - משפט אחד עד שלושה, ללא שורות ריקות
        - בלי אימוג׳ים, סוגריים, כותרות או הערות נוספות
        - החזר אך ורק את הטקסט של ההערה
        """

        do {
            let result = try await callGeminiText(prompt: prompt)
            let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)

            // Typewriter effect — limit AI output to 350 chars
            notes = ""
            aiNotesCount += 1
            let characters = Array(trimmed.prefix(350))
            for (index, char) in characters.enumerated() {
                notes.append(char)
                let baseDelay: UInt64 = char == " " ? 6_000_000 : 12_000_000
                let speedMultiplier: Double = index > characters.count / 2 ? 0.5 : 1.0
                try? await Task.sleep(nanoseconds: UInt64(Double(baseDelay) * speedMultiplier))
            }
        } catch {
            print("[NewBookingSheet] AI notes generation failed: \(error)")
            errorMessage = "יצירת ההערה נכשלה."
        }

        isGeneratingNotes = false
    }

    private func callGeminiText(prompt: String) async throws -> String {
        let apiKeys = geminiAPIKeys
        guard !apiKeys.isEmpty else {
            throw NSError(domain: "NewBookingSheet", code: -1, userInfo: [NSLocalizedDescriptionKey: "Gemini API key not configured."])
        }

        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent"
        let url = URL(string: endpoint)!

        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]],
            "generationConfig": [
                "temperature": 0.85,
                "topP": 0.95,
                "maxOutputTokens": 512
            ]
        ]

        let bodyData = try JSONSerialization.data(withJSONObject: body)
        var lastError: Error = NSError(domain: "NewBookingSheet", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unknown error"])

        for apiKey in apiKeys {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.addValue("application/json", forHTTPHeaderField: "Content-Type")
            request.addValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            request.httpBody = bodyData
            request.timeoutInterval = 30

            let (data, response) = try await URLSession.shared.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

            if (200...299).contains(statusCode) {
                guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let candidates = json["candidates"] as? [[String: Any]],
                      let content = candidates.first?["content"] as? [String: Any],
                      let parts = content["parts"] as? [[String: Any]],
                      let text = parts.first?["text"] as? String else {
                    throw NSError(domain: "NewBookingSheet", code: -1, userInfo: [NSLocalizedDescriptionKey: "שגיאה בעיבוד תגובת השרת."])
                }
                return text
            }

            lastError = NSError(domain: "NewBookingSheet", code: statusCode, userInfo: [NSLocalizedDescriptionKey: "Gemini API status \(statusCode)"])
        }

        throw lastError
    }

    private var geminiAPIKeys: [String] {
        var keys: [String] = []
        if let primary = Bundle.main.infoDictionary?["GEMINI_API_KEY"] as? String,
           !primary.isEmpty, !primary.hasPrefix("$(") {
            keys.append(primary)
        }
        if let backup = Bundle.main.infoDictionary?["GEMINI_BACKUP_API_KEY"] as? String,
           !backup.isEmpty, !backup.hasPrefix("$(") {
            keys.append(backup)
        }
        if keys.isEmpty {
            keys.append("AIzaSyAeaFb-2QYSq1_vpHC4FmGFJfNXiLkQHM8")
            keys.append("AIzaSyA2kiqpAeYtr2b0QXh7mjrM7l2gqld-xBA")
        }
        return keys
    }

    // MARK: - Submit Action

    private func submitBooking() async {
        guard let parentID = currentUser?.id else {
            errorMessage = "יש להתחבר כדי לשלוח בקשת תיאום."
            return
        }

        let dates = sortedSelectedDates
        guard !dates.isEmpty else {
            errorMessage = "יש לבחור לפחות תאריך אחד."
            return
        }

        guard durationHours > 0 else {
            errorMessage = "שעת הסיום חייבת להיות אחרי שעת ההתחלה."
            return
        }

        if !kids.isEmpty && selectedKidIDs.isEmpty {
            errorMessage = "יש לבחור לפחות ילד אחד."
            return
        }

        isSubmitting = true
        errorMessage = nil

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"

        let tf = DateFormatter()
        tf.dateFormat = "HH:mm"
        let startStr = tf.string(from: startTime)
        let endStr = tf.string(from: endTime)

        let rate = sitter.minPrice ?? 50
        var successCount = 0
        var failCount = 0

        for date in dates {
            let dateStr = df.string(from: date)
            let multiplier = sitter.weekendMultiplier(for: dateStr)
            let dayPrice = rate * durationHours * multiplier

            let insert = BookingInsert(
                parentID: parentID,
                sitterID: sitter.id,
                bookingDate: dateStr,
                startTime: startStr,
                endTime: endStr,
                totalPrice: dayPrice,
                kidsIDs: Array(selectedKidIDs),
                notes: notes.isEmpty ? nil : notes
            )

            do {
                _ = try await repository.createBooking(insert)
                successCount += 1
            } catch {
                failCount += 1
                print("[NewBookingSheet] Failed to create booking for \(dateStr): \(error)")
            }
        }

        if successCount > 0 {
            createdBookingsCount = successCount
            if failCount > 0 {
                errorMessage = "נוצרו \(successCount) תיאומים, \(failCount) נכשלו."
            }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                showSuccess = true
            }
        } else {
            errorMessage = "שליחת הבקשות נכשלה. נסה שוב."
        }

        isSubmitting = false
    }
}

#Preview {
    NewBookingSheet(sitter: PreviewData.mockSitter1)
        .environment(AuthViewModel())
}

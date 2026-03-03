// SitterAvailabilityView.swift
// Findsiter
//
// Full-page availability calendar for sitters.
// Displays a graphical Apple-style calendar; tapping a date reveals
// time-slot cards (morning / afternoon / evening / night).
// Each slot can be toggled on/off, and when active, a custom hour-range
// picker lets the sitter narrow the exact available hours within that slot.
// Saves directly to DB on every change — no external "save" button needed.

import SwiftUI
import Supabase

// MARK: - Time Slot

private enum TimeSlot: Int, CaseIterable, Identifiable {
    case morning, afternoon, evening, night

    var id: Int { rawValue }

    var key: String {
        switch self {
        case .morning: return "morning"
        case .afternoon: return "afternoon"
        case .evening: return "evening"
        case .night: return "night"
        }
    }

    var label: String {
        switch self {
        case .morning: return "בוקר"
        case .afternoon: return "צהריים"
        case .evening: return "ערב"
        case .night: return "לילה"
        }
    }

    var icon: String {
        switch self {
        case .morning: return "sunrise.fill"
        case .afternoon: return "sun.max.fill"
        case .evening: return "sunset.fill"
        case .night: return "moon.fill"
        }
    }

    var startHour: Int {
        switch self {
        case .morning: return 6
        case .afternoon: return 12
        case .evening: return 18
        case .night: return 22
        }
    }

    var endHour: Int {
        switch self {
        case .morning: return 12
        case .afternoon: return 18
        case .evening: return 22
        case .night: return 6 // wraps past midnight to 06:00
        }
    }

    /// All full-hour options within this slot (preserves logical order for night).
    var hourOptions: [Int] {
        if self == .night {
            // 22, 23, 0, 1, 2, 3, 4, 5
            return Array(22..<24) + Array(0..<6)
        }
        return Array(startHour..<endHour)
    }

    /// End hour options given a start hour (only hours that come AFTER start in this slot).
    func endHourOptions(after startH: Int) -> [Int] {
        let opts = hourOptions
        guard let startIdx = opts.firstIndex(of: startH) else {
            return Array(opts.dropFirst()) + [endHour]
        }
        var result = Array(opts.suffix(from: opts.index(after: startIdx)))
        if !result.contains(endHour) {
            result.append(endHour)
        }
        return result
    }

    /// Default start/end display.
    var defaultRange: String {
        "\(String(format: "%02d:00", startHour)) – \(String(format: "%02d:00", endHour))"
    }
}

// MARK: - SitterAvailabilityView

struct SitterAvailabilityView: View {

    @Environment(AuthViewModel.self) private var authViewModel

    /// Bookings for overlap / booked-slot detection.
    @State var bookings: [Booking]

    @State private var selectedDate: Date = Date()
    @State private var availability: [String: Bool] = [:]
    @State private var availabilityHours: [String: [String]] = [:]
    @State private var expandedSlot: TimeSlot?
    @State private var expandedBookedSlot: TimeSlot?
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var selectedBooking: Booking?
    @State private var weekendPremiumEnabled = false
    @State private var weekendPremiumPercent: Double = 20

    private static let dayKeys = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    private var calendar: Calendar { Calendar.current }
    private let repository = AuthRepository()

    private var user: AppUser? {
        if case .signedIn(let u) = authViewModel.state { return u }
        return nil
    }

    init(bookings: [Booking] = []) {
        self.bookings = bookings
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(spacing: FSSpacing.lg) {
                weekendPremiumSection
                calendarSection
                timeSlotsSection
                legendSection
            }
            .padding(.horizontal, FSSpacing.md)
            .padding(.vertical, FSSpacing.sm)
        }
        .background(Color.fsGroupedBackground)
        .environment(\.layoutDirection, .rightToLeft)
        .navigationTitle("ניהול זמינות")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            syncFromUser()
        }
        .onChange(of: user?.availability) { _, _ in
            syncFromUser()
        }
        .onChange(of: user?.availabilityHours) { _, _ in
            syncFromUser()
        }
        .sheet(item: $selectedBooking) { booking in
            BookingDetailView(
                booking: booking,
                userRole: .sitter,
                onAction: {
                    // Reload bookings after any action (cancel, etc.)
                    if let user {
                        let repo = BookingRepository()
                        if let updated = try? await repo.fetchBookings(userID: user.id, userRole: .sitter) {
                            self.bookings = updated
                        }
                    }
                }
            )
        }
    }

    // MARK: - Calendar Section

    private var dateRange: ClosedRange<Date> {
        let start = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 35, to: start)!
        return start...end
    }

    private var calendarSection: some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            Label("בחר תאריך", systemImage: "calendar")
                .font(.fsHeadline)
                .foregroundStyle(Color.fsLabel)

            DatePicker(
                "תאריך",
                selection: $selectedDate,
                in: dateRange,
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .environment(\.locale, Locale(identifier: "he_IL"))
            .tint(Color.fsTint)
            .padding(FSSpacing.sm)
            .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))
        }
        .onChange(of: selectedDate) { _, _ in
            expandedSlot = nil
            expandedBookedSlot = nil
        }
    }

    // MARK: - Time Slots Section

    private var formattedSelectedDate: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateFormat = "EEEE, d בMMMM"
        return f.string(from: selectedDate)
    }

    private var selectedDayHasAvailability: Bool {
        TimeSlot.allCases.contains { isSlotActive(on: selectedDate, slot: $0) }
    }

    private var timeSlotsSection: some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            // Date header
            HStack {
                Text(formattedSelectedDate)
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)

                Spacer()

                if selectedDayHasAvailability {
                    Text("זמין/ה")
                        .font(.fsCaption)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.fsSuccess)
                        .padding(.horizontal, FSSpacing.sm)
                        .padding(.vertical, FSSpacing.xxxs)
                        .background(Color.fsSuccess.opacity(0.12), in: Capsule())
                }
            }

            Text("הקש על משבצת כדי להגדיר זמינות")
                .font(.fsCaption)
                .foregroundStyle(Color.fsTertiaryLabel)

            // Slot cards
            ForEach(TimeSlot.allCases) { slot in
                slotCard(for: slot)
            }

            // Save indicator
            if let error = saveError {
                Text(error)
                    .font(.fsCaption)
                    .foregroundStyle(Color.fsDestructive)
            }
        }
    }

    // MARK: - Slot Card

    @ViewBuilder
    private func slotCard(for slot: TimeSlot) -> some View {
        let active = isSlotActive(on: selectedDate, slot: slot)
        let booked = isSlotBooked(on: selectedDate, slot: slot)
        let isExpanded = expandedSlot == slot && active && !booked
        let isBookedExpanded = expandedBookedSlot == slot && booked
        let rangeText = activeHourRangeText(on: selectedDate, slot: slot)

        VStack(spacing: 0) {
            // Main row
            HStack(spacing: FSSpacing.md) {
                // Icon
                ZStack {
                    Circle()
                        .fill(slotColor(active: active, booked: booked).opacity(0.15))
                        .frame(width: 44, height: 44)
                    Image(systemName: slot.icon)
                        .font(.system(size: 20))
                        .foregroundStyle(slotColor(active: active, booked: booked))
                }

                // Label + time range
                VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                    Text(slot.label)
                        .font(.fsBody)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.fsLabel)
                    Text(rangeText ?? slot.defaultRange)
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }

                Spacer()

                // Status
                if booked {
                    HStack(spacing: FSSpacing.xs) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.fsWarning)
                            .rotationEffect(.degrees(isBookedExpanded ? 180 : 0))

                        Label("תפוס", systemImage: "lock.fill")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsWarning)
                    }
                } else if active {
                    HStack(spacing: FSSpacing.xs) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.fsTint)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))

                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(Color.fsTint)
                    }
                } else {
                    Image(systemName: "circle")
                        .font(.system(size: 24))
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
            }
            .padding(FSSpacing.md)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.25)) {
                    if booked {
                        // Toggle booked slot expansion to show booking details
                        if expandedBookedSlot == slot {
                            expandedBookedSlot = nil
                        } else {
                            expandedBookedSlot = slot
                            expandedSlot = nil
                        }
                        return
                    }

                    expandedBookedSlot = nil

                    if active {
                        // If tapping an active slot header — toggle expand for hour picker
                        if expandedSlot == slot {
                            // Second tap on expanded — deactivate the slot
                            toggleSlot(on: selectedDate, slot: slot)
                            expandedSlot = nil
                        } else {
                            expandedSlot = slot
                        }
                    } else {
                        // Activate the slot
                        toggleSlot(on: selectedDate, slot: slot)
                        expandedSlot = slot
                    }
                }
            }

            // Expanded booked-slot details — show bookings in this time range
            if isBookedExpanded {
                Divider()
                    .padding(.horizontal, FSSpacing.md)

                bookedSlotDetails(for: slot)
                    .padding(.horizontal, FSSpacing.md)
                    .padding(.vertical, FSSpacing.sm)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Expanded hour-range picker
            if isExpanded {
                Divider()
                    .padding(.horizontal, FSSpacing.md)

                hourRangePicker(for: slot)
                    .padding(.horizontal, FSSpacing.md)
                    .padding(.vertical, FSSpacing.sm)
                    .transition(.opacity.combined(with: .move(edge: .top)))

                // Remove slot button
                Button(role: .destructive) {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        toggleSlot(on: selectedDate, slot: slot)
                        expandedSlot = nil
                    }
                } label: {
                    HStack {
                        Image(systemName: "xmark.circle.fill")
                        Text("הסר זמינות")
                    }
                    .font(.fsCaption)
                    .foregroundStyle(Color.fsDestructive)
                }
                .padding(.bottom, FSSpacing.sm)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: FSRadius.md)
                .fill(booked ? Color.fsWarning.opacity(0.06) : (active ? Color.fsTint.opacity(0.06) : Color.fsBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: FSRadius.md)
                .stroke(booked ? Color.fsWarning.opacity(0.25) : (active ? Color.fsTint.opacity(0.25) : Color.fsSeparator.opacity(0.5)), lineWidth: 1)
        )
    }

    // MARK: - Booked Slot Details

    @ViewBuilder
    private func bookedSlotDetails(for slot: TimeSlot) -> some View {
        let overlappingBookings = bookingsForSlot(on: selectedDate, slot: slot)

        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            HStack(spacing: FSSpacing.xs) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.fsWarning)
                Text("תיאומים בטווח זמן זה")
                    .font(.fsCaption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.fsLabel)
            }

            ForEach(overlappingBookings, id: \.id) { booking in
                Button {
                    selectedBooking = booking
                } label: {
                    HStack(spacing: FSSpacing.sm) {
                        // Parent avatar
                        ZStack {
                            Circle()
                                .fill(Color.fsTertiaryFill)
                                .frame(width: 36, height: 36)

                            if let url = booking.parentImageURL {
                                AsyncImage(url: url) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: {
                                    AvatarPlaceholder(size: 32)
                                }
                                .frame(width: 32, height: 32)
                                .clipShape(Circle())
                            } else {
                                AvatarPlaceholder(size: 32)
                            }
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            Text(booking.parentName ?? "הורה")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color.fsLabel)

                            HStack(spacing: FSSpacing.xxs) {
                                Text("\(booking.startTime)–\(booking.endTime)")
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundStyle(Color.fsSecondaryLabel)

                                Text("•")
                                    .foregroundStyle(Color.fsTertiaryLabel)

                                Text(booking.status.displayName)
                                    .font(.system(size: 11))
                                    .foregroundStyle(booking.status == .confirmed || booking.status == .inProgress ? Color.fsSuccess : Color.fsWarning)
                            }
                        }

                        Spacer()

                        HStack(spacing: FSSpacing.xxs) {
                            Image(systemName: booking.status == .confirmed || booking.status == .inProgress ? "checkmark.circle.fill" : "clock.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(booking.status == .confirmed || booking.status == .inProgress ? Color.fsSuccess : Color.fsWarning)

                            Image(systemName: "chevron.left")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.fsTertiaryLabel)
                        }
                    }
                    .padding(FSSpacing.xs)
                    .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.sm))
                }
                .buttonStyle(.plain)
            }

            // Warning message
            HStack(spacing: FSSpacing.xxs) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.fsWarning)
                Text("כדי להסיר זמינות בטווח זה, יש לבטל את התיאום/ים קודם")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.fsSecondaryLabel)
            }
            .padding(.top, FSSpacing.xxxs)
        }
    }

    /// Returns bookings that overlap with the given slot on the given date.
    private func bookingsForSlot(on date: Date, slot: TimeSlot) -> [Booking] {
        let dateStr = formatDateForKey(date)
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "HH:mm"

        let base = calendar.startOfDay(for: Date())
        let slotStart = calendar.date(bySettingHour: slot.startHour, minute: 0, second: 0, of: base)!
        let slotEnd: Date
        if slot == .night {
            // Night wraps past midnight — for overlap detection use 23:59
            slotEnd = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: base)!
        } else {
            slotEnd = calendar.date(bySettingHour: slot.endHour, minute: 0, second: 0, of: base)!
        }

        return bookings.filter { booking in
            guard booking.bookingDate == dateStr,
                  booking.status == .confirmed || booking.status == .inProgress || booking.status == .pending,
                  booking.finishTime == nil else { return false }
            let bStart = timeFmt.date(from: booking.startTime) ?? Date()
            let bEnd = timeFmt.date(from: booking.endTime) ?? Date()
            return bStart < slotEnd && bEnd > slotStart
        }
    }

    private func slotColor(active: Bool, booked: Bool) -> Color {
        if booked { return Color.fsWarning }
        if active { return Color.fsTint }
        return Color.fsTertiaryLabel
    }

    // MARK: - Hour Range Picker

    @ViewBuilder
    private func hourRangePicker(for slot: TimeSlot) -> some View {
        let dk = dayKey(for: selectedDate)
        let hours = slot.hourOptions

        let currentStart = currentStartHour(day: dk, slot: slot) ?? slot.startHour
        let currentEnd = currentEndHour(day: dk, slot: slot) ?? slot.endHour

        VStack(spacing: FSSpacing.sm) {
            Text("טווח שעות")
                .font(.fsCaption)
                .fontWeight(.semibold)
                .foregroundStyle(Color.fsSecondaryLabel)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: FSSpacing.md) {
                // Start hour picker
                VStack(spacing: FSSpacing.xxs) {
                    Text("מ-")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsSecondaryLabel)

                    Menu {
                        ForEach(hours, id: \.self) { hour in
                            Button(String(format: "%02d:00", hour)) {
                                setStartHour(day: dk, slot: slot, hour: hour)
                            }
                        }
                    } label: {
                        Text(String(format: "%02d:00", currentStart))
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.fsTint)
                            .padding(.horizontal, FSSpacing.md)
                            .padding(.vertical, FSSpacing.xs)
                            .background(Color.fsTint.opacity(0.1), in: RoundedRectangle(cornerRadius: FSRadius.sm))
                    }
                }

                Image(systemName: "arrow.left")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.fsTertiaryLabel)

                // End hour picker
                VStack(spacing: FSSpacing.xxs) {
                    Text("עד")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsSecondaryLabel)

                    Menu {
                        let endOptions = slot.endHourOptions(after: currentStart)
                        ForEach(endOptions, id: \.self) { hour in
                            Button(String(format: "%02d:00", hour)) {
                                setEndHour(day: dk, slot: slot, hour: hour)
                            }
                        }
                    } label: {
                        Text(String(format: "%02d:00", currentEnd))
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.fsTint)
                            .padding(.horizontal, FSSpacing.md)
                            .padding(.vertical, FSSpacing.xs)
                            .background(Color.fsTint.opacity(0.1), in: RoundedRectangle(cornerRadius: FSRadius.sm))
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Hour Range Data

    private func hoursKey(day: String, slot: TimeSlot) -> String {
        "\(day)_\(slot.key)_hours"
    }

    private func currentStartHour(day: String, slot: TimeSlot) -> Int? {
        let key = hoursKey(day: day, slot: slot)
        guard let stored = availabilityHours[key], stored.count >= 1,
              let h = Int(stored[0].prefix(while: { $0 != ":" })) else { return nil }
        return h
    }

    private func currentEndHour(day: String, slot: TimeSlot) -> Int? {
        let key = hoursKey(day: day, slot: slot)
        guard let stored = availabilityHours[key], stored.count >= 2,
              let h = Int(stored[1].prefix(while: { $0 != ":" })) else { return nil }
        return h
    }

    private func setStartHour(day: String, slot: TimeSlot, hour: Int) {
        let key = hoursKey(day: day, slot: slot)
        let currentEnd = currentEndHour(day: day, slot: slot) ?? slot.endHour
        availabilityHours[key] = [String(format: "%02d:00", hour), String(format: "%02d:00", currentEnd)]
        persistAvailability()
    }

    private func setEndHour(day: String, slot: TimeSlot, hour: Int) {
        let key = hoursKey(day: day, slot: slot)
        let currentStart = currentStartHour(day: day, slot: slot) ?? slot.startHour
        availabilityHours[key] = [String(format: "%02d:00", currentStart), String(format: "%02d:00", hour)]
        persistAvailability()
    }

    private func activeHourRangeText(on date: Date, slot: TimeSlot) -> String? {
        let dk = dayKey(for: date)
        guard let start = currentStartHour(day: dk, slot: slot),
              let end = currentEndHour(day: dk, slot: slot) else { return nil }
        if start == slot.startHour && end == slot.endHour { return nil }
        return "\(String(format: "%02d:00", start)) – \(String(format: "%02d:00", end))"
    }

    // MARK: - Weekend Premium Section

    private var weekendPremiumSection: some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            Label("תעריף סוף שבוע", systemImage: "sheqelsign.circle")
                .font(.fsHeadline)
                .foregroundStyle(Color.fsLabel)

            VStack(spacing: FSSpacing.sm) {
                Toggle(isOn: Binding(
                    get: { weekendPremiumEnabled },
                    set: { newValue in
                        weekendPremiumEnabled = newValue
                        persistWeekendPremium()
                    }
                )) {
                    VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                        Text("תעריף גבוה יותר בסוף השבוע")
                            .font(.fsBody)
                            .foregroundStyle(Color.fsLabel)
                        Text("שישי-שבת")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                }
                .tint(Color.fsTint)

                if weekendPremiumEnabled {
                    VStack(spacing: FSSpacing.xs) {
                        HStack {
                            Text("תוספת")
                                .font(.fsSubheadline)
                                .foregroundStyle(Color.fsSecondaryLabel)
                            Spacer()
                            Text("\(Int(weekendPremiumPercent))%")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.fsTint)
                        }

                        Slider(
                            value: Binding(
                                get: { weekendPremiumPercent },
                                set: { newValue in
                                    weekendPremiumPercent = newValue.rounded()
                                }
                            ),
                            in: 5...50,
                            step: 5
                        ) {
                            Text("אחוז תוספת")
                        } onEditingChanged: { editing in
                            if !editing {
                                persistWeekendPremium()
                            }
                        }
                        .tint(Color.fsTint)

                        // Price preview
                        if let minPrice = user?.minPrice {
                            let premiumPrice = minPrice * (1.0 + weekendPremiumPercent / 100.0)
                            HStack(spacing: FSSpacing.xs) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color.fsTint)
                                Text("מחיר לשעה בסופ״ש: ")
                                    .font(.fsCaption)
                                    .foregroundStyle(Color.fsSecondaryLabel)
                                +
                                Text("₪\(Int(premiumPrice))")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.fsTint)
                                +
                                Text(" (במקום ₪\(Int(minPrice)))")
                                    .font(.fsCaption)
                                    .foregroundStyle(Color.fsTertiaryLabel)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(FSSpacing.md)
            .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))
        }
    }

    private func persistWeekendPremium() {
        guard let user else { return }

        Task {
            do {
                var fields: [String: AnyJSON] = [:]
                fields["weekend_premium_enabled"] = .bool(weekendPremiumEnabled)
                fields["weekend_premium_percent"] = .double(weekendPremiumPercent)

                let updatedUser = try await repository.updateProfile(
                    userID: user.id,
                    role: user.role,
                    fields: fields
                )
                authViewModel.updateUser(updatedUser)
            } catch {
                saveError = "שגיאה בשמירת תעריף סופ״ש"
                print("[SitterAvailabilityView] Weekend premium save error: \(error)")
            }
        }
    }

    // MARK: - Legend

    private var legendSection: some View {
        HStack(spacing: FSSpacing.lg) {
            legendItem(color: Color.fsTint, label: "זמין")
            legendItem(color: Color.fsTertiaryFill, label: "לא זמין")
            legendItem(color: Color.fsWarning, label: "תפוס")
        }
        .font(.fsCaption)
        .foregroundStyle(Color.fsSecondaryLabel)
        .frame(maxWidth: .infinity)
        .padding(.top, FSSpacing.xs)
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: 14, height: 14)
            Text(label)
        }
    }

    // MARK: - Availability Logic

    private func dayKey(for date: Date) -> String {
        let weekday = calendar.component(.weekday, from: date)
        return Self.dayKeys[weekday - 1]
    }

    private func slotKey(for date: Date, slot: TimeSlot) -> String {
        "\(dayKey(for: date))_\(slot.key)"
    }

    private func isSlotActive(on date: Date, slot: TimeSlot) -> Bool {
        let key = slotKey(for: date, slot: slot)
        return availability[key] == true
    }

    private func toggleSlot(on date: Date, slot: TimeSlot) {
        let key = slotKey(for: date, slot: slot)
        let newValue = !(availability[key] ?? false)
        availability[key] = newValue

        // Clear custom hours when deactivating
        if !newValue {
            let dk = dayKey(for: date)
            let hKey = hoursKey(day: dk, slot: slot)
            availabilityHours.removeValue(forKey: hKey)
        }

        persistAvailability()
    }

    // MARK: - Booking Overlap Detection

    private func isSlotBooked(on date: Date, slot: TimeSlot) -> Bool {
        let dateStr = formatDateForKey(date)
        let base = calendar.startOfDay(for: Date())
        let slotStart = calendar.date(bySettingHour: slot.startHour, minute: 0, second: 0, of: base)!
        let slotEnd: Date
        if slot == .night {
            slotEnd = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: base)!
        } else {
            slotEnd = calendar.date(bySettingHour: slot.endHour, minute: 0, second: 0, of: base)!
        }

        return bookings.contains { booking in
            guard booking.bookingDate == dateStr,
                  booking.status == .confirmed || booking.status == .inProgress || booking.status == .pending,
                  booking.finishTime == nil else { return false }
            let bStart = parseTime(booking.startTime)
            let bEnd = parseTime(booking.endTime)
            return bStart < slotEnd && bEnd > slotStart
        }
    }

    private func formatDateForKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func parseTime(_ time: String) -> Date {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.date(from: time) ?? Date()
    }

    // MARK: - Sync from AuthViewModel

    /// Sync local @State from the user in AuthViewModel.
    /// Called on appear and whenever the user's availability changes (e.g. via realtime).
    private func syncFromUser() {
        guard let user else { return }
        // Only update if actually different — avoids overwriting in-flight edits
        let newAvailability = user.availability ?? [:]
        let newHours = user.availabilityHours ?? [:]
        if availability != newAvailability {
            availability = newAvailability
        }
        if availabilityHours != newHours {
            availabilityHours = newHours
        }
        weekendPremiumEnabled = user.weekendPremiumEnabled ?? false
        weekendPremiumPercent = user.weekendPremiumPercent ?? 20
    }

    // MARK: - Persist to DB

    private func persistAvailability() {
        guard let user else { return }

        saveError = nil
        Task {
            do {
                var fields: [String: AnyJSON] = [:]

                // Encode availability
                if let data = try? JSONEncoder().encode(availability),
                   let str = String(data: data, encoding: .utf8) {
                    fields["availability"] = .string(str)
                }

                // Encode availability_hours
                if let data = try? JSONEncoder().encode(availabilityHours),
                   let str = String(data: data, encoding: .utf8) {
                    fields["availability_hours"] = .string(str)
                }

                let updatedUser = try await repository.updateProfile(
                    userID: user.id,
                    role: user.role,
                    fields: fields
                )
                authViewModel.updateUser(updatedUser)
            } catch {
                saveError = "שגיאה בשמירת הזמינות"
                print("[SitterAvailabilityView] Save error: \(error)")
            }
        }
    }
}

// MARK: - Previews

#Preview {
    let authVM = AuthViewModel()
    let _ = authVM.setDebugState(.signedIn(PreviewData.mockSitter1))

    NavigationStack {
        SitterAvailabilityView(bookings: [])
            .environment(authVM)
    }
    .environment(\.layoutDirection, .rightToLeft)
}

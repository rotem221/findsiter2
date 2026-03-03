// BookingsView.swift
// Findsiter
//
// Bookings page with native iOS large title (matching ChatsListView style),
// toolbar buttons for calendar and history, status filter chips,
// and modern booking cards. Hebrew RTL.

import SwiftUI

struct BookingsView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(ShiftManager.self) private var shiftManager
    @State private var viewModel = BookingsViewModel()
    @State private var selectedBooking: Booking?
    @State private var showCalendarInline = false
    @State private var showHistory = false
    @State private var historySelectedBooking: Booking?
    @State private var ratingBooking: Booking?

    private let reviewRepository = ReviewRepository()

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }

    var body: some View {
        ZStack {
        List {
            // Inline calendar section (Apple-style collapsible)
            if showCalendarInline {
                inlineCalendarSection
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            VStack(spacing: FSSpacing.md) {
                // Selected date filter chip
                if viewModel.selectedDate != nil {
                    selectedDateChip
                }

                // Status filter chips
                statusFilterChips

                // Booking list content
                bookingListContent
            }
            .padding(.vertical, FSSpacing.sm)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .refreshable {
            await viewModel.refresh()
        }
        .scrollContentBackground(.hidden)
        .background(Color.fsGroupedBackground)
        .searchable(text: $viewModel.searchText, prompt: "חפש לפי שם...")
        .navigationTitle("תיאומים")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    showHistory = true
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundStyle(Color.fsTint)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        showCalendarInline.toggle()
                    }
                } label: {
                    Image(systemName: showCalendarInline ? "calendar.circle.fill" : "calendar")
                        .foregroundStyle(Color.fsTint)
                }
            }
        }
        .sheet(item: $selectedBooking) { booking in
            BookingDetailView(
                booking: booking,
                userRole: currentUser?.role ?? .parent,
                onAction: {
                    await viewModel.refresh()
                }
            )
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showHistory) {
            historySheet
        }
        .task {
            if let user = currentUser {
                // Shift monitoring is handled by ShiftManager's own Realtime subscription.
                // This callback only handles UI-specific reactions (e.g. rating popup).
                viewModel.onRealtimeBookingUpdate = { updatedBooking in
                    Task { @MainActor in
                        // Parent side: sitter just finished → prompt rating
                        if user.role == .parent
                            && (updatedBooking.status == .confirmed || updatedBooking.status == .inProgress)
                            && updatedBooking.finishTime != nil {
                            try? await Task.sleep(for: .milliseconds(800))
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                ratingBooking = updatedBooking
                            }
                        }
                    }
                }

                await viewModel.loadBookings(userID: user.id, role: user.role)
                // Shift monitoring is handled by ShiftManager's own Realtime subscription (set up in AppEntry).

                // Schedule local reminders for upcoming bookings
                BookingNotificationScheduler.shared.scheduleReminders(
                    for: viewModel.bookings,
                    userRole: user.role
                )
            }
        }
        .onChange(of: authViewModel.activeBookingID) { _, _ in
            openBookingIfNeeded()
        }
        .onChange(of: viewModel.bookings) { _, _ in
            openBookingIfNeeded()
        }

            // Rating popup overlay (parent side — triggered by realtime finish)
            if let ratingBooking {
                RatingPopupView(
                    booking: ratingBooking,
                    onSubmit: { rating, comment in
                        await submitReview(booking: ratingBooking, rating: rating, comment: comment)
                    },
                    onDismiss: {
                        withAnimation(.easeOut(duration: 0.25)) {
                            self.ratingBooking = nil
                        }
                    }
                )
                .transition(.opacity)
                .zIndex(100)
            }
        } // ZStack
    }

    /// When activeBookingID is set (e.g. from notification tap), open that booking's detail sheet.
    private func openBookingIfNeeded() {
        guard let id = authViewModel.activeBookingID else { return }
        let idStr = id.uuidString
        if let booking = viewModel.bookings.first(where: { $0.id == idStr }) {
            selectedBooking = booking
            authViewModel.activeBookingID = nil
        }
    }

    // MARK: - Review Submission

    private func submitReview(booking: Booking, rating: Int, comment: String?) async {
        let insert = ReviewInsert(
            parentID: booking.parentID,
            sitterID: booking.sitterID,
            bookingID: booking.id,
            rating: rating,
            comment: comment
        )
        do {
            _ = try await reviewRepository.createReview(insert)
        } catch {
            print("[BookingsView] Failed to submit review: \(error)")
        }
    }

    // MARK: - Selected Date Chip

    private var selectedDateChip: some View {
        HStack(spacing: FSSpacing.xs) {
            Image(systemName: "calendar")
                .font(.system(size: 13))
                .foregroundStyle(Color.fsTint)

            Text(viewModel.selectedDateDisplay ?? "")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.fsTint)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    viewModel.selectedDate = nil
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.fsTint.opacity(0.6))
            }
        }
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.xs)
        .background(Color.fsTint.opacity(0.1), in: Capsule())
        .padding(.horizontal, FSSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: - Inline Calendar Section (Apple UI Design)

    private var inlineCalendarSection: some View {
        VStack(spacing: 0) {
            DatePicker(
                "בחר תאריך",
                selection: Binding(
                    get: { viewModel.selectedDate ?? Date() },
                    set: { newDate in
                        viewModel.selectedDate = newDate
                    }
                ),
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .tint(Color(red: 243/255, green: 200/255, blue: 96/255))
            .environment(\.locale, Locale(identifier: "he_IL"))
            .padding(.horizontal, FSSpacing.sm)

            // Clear filter button
            if viewModel.selectedDate != nil {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        viewModel.selectedDate = nil
                        showCalendarInline = false
                    }
                } label: {
                    Text("נקה סינון")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsDestructive)
                }
                .padding(.bottom, FSSpacing.sm)
            }

            Divider()
                .padding(.horizontal, FSSpacing.lg)
        }
        .padding(.top, FSSpacing.xs)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: - History Sheet

    private var historySheet: some View {
        NavigationStack {
            Group {
                if viewModel.completedBookings.isEmpty {
                    ContentUnavailableView(
                        "אין היסטוריה",
                        systemImage: "clock.badge.checkmark",
                        description: Text("תיאומים שהושלמו יופיעו כאן.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: FSSpacing.sm) {
                            ForEach(viewModel.completedBookings) { booking in
                                BookingCard(
                                    booking: booking,
                                    userRole: currentUser?.role ?? .parent
                                )
                                .onTapGesture {
                                    historySelectedBooking = booking
                                }
                            }
                        }
                        .padding(.horizontal, FSSpacing.md)
                        .padding(.vertical, FSSpacing.sm)
                    }
                }
            }
            .background(Color.fsGroupedBackground)
            .navigationTitle("היסטוריה")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        showHistory = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                }
            }
            .sheet(item: $historySelectedBooking) { booking in
                BookingDetailView(
                    booking: booking,
                    userRole: currentUser?.role ?? .parent,
                    onAction: {
                        await viewModel.refresh()
                    }
                )
                .presentationDragIndicator(.visible)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Status Filter Chips

    private var statusFilterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: FSSpacing.xs) {
                ForEach(BookingsViewModel.StatusFilter.allCases, id: \.self) { filter in
                    FilterChip(
                        title: filter.displayName,
                        isSelected: viewModel.statusFilter == filter,
                        badge: badgeCount(for: filter)
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            viewModel.statusFilter = filter
                        }
                    }
                }
            }
            .padding(.horizontal, FSSpacing.lg)
            .padding(.vertical, FSSpacing.xs)
        }
    }

    private func badgeCount(for filter: BookingsViewModel.StatusFilter) -> Int? {
        switch filter {
        case .pending: viewModel.pendingCount > 0 ? viewModel.pendingCount : nil
        case .confirmed: viewModel.confirmedCount > 0 ? viewModel.confirmedCount : nil
        case .completed: viewModel.completedCount > 0 ? viewModel.completedCount : nil
        default: nil
        }
    }

    // MARK: - Booking List Content

    @ViewBuilder
    private var bookingListContent: some View {
        if let error = viewModel.errorMessage {
            errorState(message: error) {
                viewModel.errorMessage = nil
                if let user = currentUser {
                    Task { await viewModel.loadBookings(userID: user.id, role: user.role) }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 200)
            .padding(.top, 40)
        } else if viewModel.isLoading && viewModel.bookings.isEmpty {
            ProgressView("טוען תיאומים...")
                .frame(maxWidth: .infinity, minHeight: 200)
                .padding(.top, 40)
        } else if viewModel.filteredBookings.isEmpty {
            emptyState
                .padding(.top, 40)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(viewModel.filteredBookings.enumerated()), id: \.element.id) { idx, booking in
                    BookingCard(
                        booking: booking,
                        userRole: currentUser?.role ?? .parent,
                        isListRow: true
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        HapticManager.shared.selection()
                        selectedBooking = booking
                    }
                    if idx < viewModel.filteredBookings.count - 1 {
                        Divider()
                            .padding(.leading, FSSpacing.md)
                    }
                }
            }
            .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.lg))
            .overlay(
                RoundedRectangle(cornerRadius: FSRadius.lg)
                    .strokeBorder(Color.fsSeparator.opacity(0.2), lineWidth: 0.5)
            )
            .padding(.horizontal, FSSpacing.md)
            .padding(.vertical, FSSpacing.xs)
        }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "אין תיאומים",
            systemImage: "calendar.badge.exclamationmark",
            description: Text(
                viewModel.selectedDate != nil
                    ? "אין תיאומים בתאריך שנבחר."
                    : (viewModel.searchText.isEmpty ? "עדיין לא נקבעו תיאומים." : "לא נמצאו תיאומים התואמים את החיפוש.")
            )
        )
    }

    private func errorState(message: String, retry: @escaping () -> Void) -> some View {
        ContentUnavailableView {
            Label("טעינת התיאומים נכשלה", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("נסה שוב", action: retry)
        }
    }

}

// MARK: - Filter Chip

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    var badge: Int?
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var selectedBackground: Color {
        colorScheme == .light
            ? Color(red: 49/255, green: 47/255, blue: 55/255)
            : Color.fsTint
    }
    private var selectedForeground: Color {
        .white
    }
    private var selectedBorder: Color {
        colorScheme == .light
            ? Color(red: 49/255, green: 47/255, blue: 55/255)
            : Color.fsTint
    }

    var body: some View {
        Button {
            HapticManager.shared.selection()
            action()
        } label: {
            HStack(spacing: FSSpacing.xxs) {
                Text(title)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .regular))

                if let badge, badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Color.fsBadge, in: Circle())
                }
            }
            .foregroundStyle(isSelected ? selectedForeground : Color.fsSecondaryLabel)
            .padding(.horizontal, FSSpacing.md)
            .padding(.vertical, FSSpacing.xs)
            .background(
                Capsule()
                    .fill(isSelected ? selectedBackground : Color.fsSecondaryBackground)
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? selectedBorder : Color.fsSeparator.opacity(0.3), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Booking Card (Modern iOS Design)

struct BookingCard: View {
    let booking: Booking
    let userRole: UserRole
    var isListRow: Bool = false

    @Environment(ShiftManager.self) private var shiftManager
    @Environment(\.colorScheme) private var colorScheme

    private var counterpartName: String {
        (userRole == .parent ? booking.sitterName : booking.parentName) ?? "—"
    }

    private var counterpartImageURL: URL? {
        userRole == .parent ? booking.sitterImageURL : booking.parentImageURL
    }

    private var counterpartCity: String? {
        userRole == .parent ? booking.sitterCityDisplay : booking.parentCityDisplay
    }

    /// Whether this booking is currently in progress (arrival marked, not finished).
    private var isInProgress: Bool {
        booking.arrivalTime != nil && booking.finishTime == nil
    }

    /// Whether this booking is completed (confirmed/inProgress+finished or expired).
    private var isCompleted: Bool {
        ((booking.status == .confirmed || booking.status == .inProgress) && booking.finishTime != nil) ||
        booking.status == .expired
    }

    /// Whether this is the active booking tracked by ShiftManager.
    private var isActiveShift: Bool {
        isInProgress && shiftManager.activeBooking?.id == booking.id
    }

    private var statusColor: Color {
        if isInProgress { return Color.fsTint }
        if isCompleted { return Color.fsTint }
        switch booking.status {
        case .pending:    return Color.fsWarning
        case .confirmed:  return Color.fsSuccess
        case .inProgress: return Color.fsTint
        case .cancelled:  return Color.fsDestructive
        case .expired:    return Color.fsTertiaryLabel
        }
    }

    /// Day number from booking date.
    private var dayNumber: String {
        guard let date = booking.date else { return "--" }
        return "\(Calendar.current.component(.day, from: date))"
    }

    /// Short Hebrew month name.
    private var monthShort: String {
        guard let date = booking.date else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateFormat = "MMM"
        return f.string(from: date)
    }

    /// Short Hebrew weekday name.
    private var weekdayShort: String {
        guard let date = booking.date else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateFormat = "EEE"
        return f.string(from: date)
    }

    /// Whether this booking is today.
    private var isToday: Bool {
        guard let date = booking.date else { return false }
        return Calendar.current.isDateInToday(date)
    }

    /// Full start date/time of the booking as a Date.
    private var bookingStartDate: Date? {
        guard let date = booking.date else { return nil }
        let timeParts = booking.startTime.split(separator: ":")
        guard timeParts.count == 2,
              let hour = Int(timeParts[0]),
              let minute = Int(timeParts[1]) else { return nil }
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: date)
        comps.hour = hour
        comps.minute = minute
        return cal.date(from: comps)
    }

    /// Full end date/time of the booking as a Date.
    private var bookingEndDate: Date? {
        guard let date = booking.date else { return nil }
        let timeParts = booking.endTime.split(separator: ":")
        guard timeParts.count == 2,
              let hour = Int(timeParts[0]),
              let minute = Int(timeParts[1]) else { return nil }
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: date)
        comps.hour = hour
        comps.minute = minute
        return cal.date(from: comps)
    }

    /// Countdown text for today's bookings: "עכשיו", "עוד X דקות", "עוד X שעות"
    private var countdownText: String? {
        guard isToday,
              booking.status == .confirmed || booking.status == .inProgress || booking.status == .pending,
              booking.finishTime == nil else { return nil }

        // If currently in progress
        if isInProgress { return "עכשיו" }

        guard let start = bookingStartDate else { return nil }
        let now = Date()

        // If the booking hasn't started yet
        guard start > now else {
            // Booking start time passed but not marked as arrived — could be happening now
            if let end = bookingEndDate, now < end {
                return "עכשיו"
            }
            return nil
        }

        let minutesLeft = Int(start.timeIntervalSince(now) / 60)

        if minutesLeft < 1 {
            return "עכשיו"
        } else if minutesLeft < 60 {
            return "עוד \(minutesLeft) דק׳"
        } else {
            let hours = minutesLeft / 60
            let remainingMinutes = minutesLeft % 60
            if remainingMinutes == 0 {
                return hours == 1 ? "עוד שעה" : "עוד \(hours) שעות"
            }
            return "עוד \(hours) שע׳ ו-\(remainingMinutes) דק׳"
        }
    }

    var body: some View {
        HStack(spacing: FSSpacing.md) {
            // Date block (left side)
            dateBlock

            // Main content
            VStack(alignment: .leading, spacing: FSSpacing.xs) {
                // Name row
                HStack {
                    // Avatar
                    avatarView

                    VStack(alignment: .leading, spacing: 2) {
                        Text(counterpartName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.fsLabel)
                            .lineLimit(1)

                        Text(counterpartCity ?? (userRole == .parent ? "בייביסיטר" : "הורה"))
                            .font(.system(size: 12))
                            .foregroundStyle(Color.fsTertiaryLabel)
                    }

                    Spacer()

                    // Status badge
                    statusBadge
                }

                // Time + Price row
                HStack(spacing: FSSpacing.md) {
                    Label {
                        Text(booking.timeRange)
                            .font(.system(size: 13, weight: .medium))
                    } icon: {
                        Image(systemName: "clock")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(Color.fsSecondaryLabel)

                    Spacer()

                    Text(booking.priceDisplay)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.fsTint)

                    // Active shift timer label
                    if isActiveShift {
                        HStack(spacing: 3) {
                            Image(systemName: "timer")
                                .font(.system(size: 10))
                            Text(shiftManager.isOvertime ? shiftManager.overtimeFormatted : shiftManager.elapsedFormatted)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(avatarRingColor, in: Capsule())
                    } else if isInProgress {
                        // Non-tracked active indicator (fallback)
                        Circle()
                            .fill(Color.fsSuccess)
                            .frame(width: 8, height: 8)
                            .overlay(
                                Circle()
                                    .fill(Color.fsSuccess.opacity(0.3))
                                    .frame(width: 14, height: 14)
                            )
                    }
                }
            }
        }
        .padding(FSSpacing.md)
        .background(
            RoundedRectangle(cornerRadius: FSRadius.lg)
                .fill(isListRow ? Color.clear : Color.fsSecondaryBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: FSRadius.lg)
                .strokeBorder(isListRow ? Color.clear : statusBorderColor, lineWidth: isListRow ? 0 : 1)
        )
        .shadow(color: isListRow ? .clear : .black.opacity(0.04), radius: isListRow ? 0 : 4, x: 0, y: isListRow ? 0 : 1)
    }

    // MARK: - Subviews

    private var dateBlock: some View {
        let isLight = colorScheme == .light
        let blockBackground: Color = isLight
            ? Color(red: 247/255, green: 241/255, blue: 236/255)
            : (isToday ? Color.fsTint.opacity(0.12) : Color.fsTint.opacity(0.06))
        let dayNumberColor: Color = isLight
            ? Color(red: 49/255, green: 47/255, blue: 55/255)
            : Color.fsTint
        let secondaryTextColor: Color = isLight
            ? Color(red: 49/255, green: 47/255, blue: 55/255).opacity(0.55)
            : Color.fsSecondaryLabel

        return VStack(spacing: 2) {
            if isToday {
                Text("היום")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(isLight ? Color(red: 49/255, green: 47/255, blue: 55/255) : Color.fsTint, in: Capsule())

                Text(dayNumber)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(dayNumberColor)

                if let countdown = countdownText {
                    Text(countdown)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(countdown == "עכשיו" ? Color.fsSuccess : Color.fsWarning)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Text(monthShort)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(secondaryTextColor)
                }
            } else {
                Text(weekdayShort)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(secondaryTextColor)
                    .textCase(.uppercase)

                Text(dayNumber)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(dayNumberColor)

                Text(monthShort)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(secondaryTextColor)
            }
        }
        .frame(width: 52)
        .padding(.vertical, FSSpacing.xs)
        .background(blockBackground, in: RoundedRectangle(cornerRadius: FSRadius.sm))
    }

    /// The counterpart's rating (sitter rating for parents, parent rating for sitters).
    private var counterpartRating: Double? {
        userRole == .parent ? booking.sitterRating : booking.parentRating
    }

    private var avatarView: some View {
        let hasRating = (counterpartRating ?? 0) > 0 && !isActiveShift
        return ZStack(alignment: .bottom) {
            ZStack {
                if isActiveShift {
                    // Timer ring track
                    Circle()
                        .stroke(Color.fsTertiaryFill, lineWidth: 3)
                        .frame(width: 42, height: 42)

                    // Timer ring progress fill
                    Circle()
                        .trim(from: 0, to: shiftManager.progress)
                        .stroke(avatarRingColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .frame(width: 42, height: 42)
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: shiftManager.progress)
                }

                Circle()
                    .fill(Color.fsTertiaryFill)
                    .frame(width: 36, height: 36)

                if let url = counterpartImageURL {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        case .failure, .empty:
                            counterpartIcon
                        @unknown default:
                            counterpartIcon
                        }
                    }
                    .frame(width: 36, height: 36)
                    .clipShape(Circle())
                } else {
                    counterpartIcon
                }
            }

            // Floating rating badge — centered at bottom of avatar
            if let rating = counterpartRating, rating > 0, !isActiveShift {
                HStack(spacing: 3) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.orange)
                    Text(String(format: "%.1f", rating))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.fsLabel)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 2.5)
                .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Color.fsSeparator, lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.1), radius: 2, x: 0, y: 1)
                .offset(y: 8)
            }
        }
        // Extra bottom padding gives the badge visual room outside the avatar frame
        .padding(.bottom, hasRating ? 8 : 0)
        .frame(width: isActiveShift ? 46 : 38)
    }

    /// Ring color for the active shift timer on the avatar.
    private var avatarRingColor: Color {
        if shiftManager.isOvertime {
            return Color.fsDestructive
        }
        let fraction = shiftManager.progress
        if fraction < 0.7 {
            return Color.fsSuccess
        } else if fraction < 0.9 {
            return Color.fsWarning
        } else {
            return Color.fsDestructive
        }
    }

    private var counterpartIcon: some View {
        Image(systemName: userRole == .parent ? "person.badge.shield.checkmark" : "figure.and.child.holdinghands")
            .font(.system(size: 12))
            .foregroundStyle(Color.fsSecondaryLabel)
    }

    private var statusBadge: some View {
        HStack(spacing: 4) {
            if isInProgress {
                Image(systemName: "waveform")
                    .font(.system(size: 10))
                    .symbolEffect(.variableColor.iterative, isActive: true)
                Text("בביצוע")
                    .font(.system(size: 11, weight: .semibold))
            } else {
                Image(systemName: isCompleted ? "checkmark.seal.fill" : booking.status.systemImage)
                    .font(.system(size: 10))
                Text(isCompleted ? "הושלם" : booking.status.displayName)
                    .font(.system(size: 11, weight: .medium))
            }
        }
        .foregroundStyle(statusColor)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(statusColor.opacity(0.1), in: Capsule())
    }

    private var statusBorderColor: Color {
        if isInProgress { return Color.fsTint.opacity(0.3) }
        if isCompleted { return Color.fsTint.opacity(0.2) }
        switch booking.status {
        case .confirmed:  return Color.fsSuccess.opacity(0.2)
        case .inProgress: return Color.fsTint.opacity(0.3)
        case .pending:    return Color.fsWarning.opacity(0.2)
        default:          return Color.fsSeparator.opacity(0.3)
        }
    }
}

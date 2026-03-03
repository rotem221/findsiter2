// BookingDetailView.swift
// Findsiter
//
// Detailed view for a single booking.
// Apple-style design with grouped inset sections,
// clean typography, and smooth timer ring animation.

import SwiftUI
import CoreLocation

struct BookingDetailView: View {

    let booking: Booking
    let userRole: UserRole
    let onAction: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ShiftManager.self) private var shiftManager
    @Environment(BadgeManager.self) private var badgeManager
    @Environment(LocationManager.self) private var locationManager
    @Environment(SubscriptionManager.self) private var subscriptionManager
    @State private var isProcessing = false
    @State private var showCancelConfirmation = false
    @State private var cancelReason = ""
    @State private var errorMessage: String?
    @State private var showProfileImage = false
    @State private var showCounterpartProfile = false
    @State private var counterpartUser: AppUser?
    @State private var isLoadingProfile = false
    @State private var showRatingPopup = false
    @State private var hasReviewed = false
    @State private var existingRating: Int = 0
    @State private var showEndRequestConfirmation = false
    @State private var showPaywall = false

    // Timer state
    @State private var elapsedSeconds: Int = 0
    @State private var timerActive = false
    @State private var ringAppeared = false
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private let repository = BookingRepository()
    private let reviewRepository = ReviewRepository()
    private let notificationRepository = NotificationRepository()

    private var counterpartName: String {
        (userRole == .parent ? booking.sitterName : booking.parentName) ?? "—"
    }

    private var counterpartImageURL: URL? {
        userRole == .parent ? booking.sitterImageURL : booking.parentImageURL
    }

    private var isActive: Bool {
        booking.arrivalTime != nil && booking.finishTime == nil
    }

    private var isCompleted: Bool {
        ((booking.status == .confirmed || booking.status == .inProgress) && booking.finishTime != nil) ||
        booking.status == .expired
    }

    /// Planned duration from arrival to scheduled end (in seconds).
    private var plannedDurationSeconds: Double {
        guard let arrivalStr = booking.arrivalTime else { return 3600 }
        let isoFmt = ISO8601DateFormatter()
        isoFmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let arrivalDate = isoFmt.date(from: arrivalStr)
            ?? ISO8601DateFormatter().date(from: arrivalStr)
            ?? Date()
        guard let end = parseTime(booking.endTime) else { return 3600 }
        return max(1, end.timeIntervalSince(arrivalDate))
    }

    /// Progress 0→1 based on elapsed time vs planned duration.
    private var timerProgress: Double {
        guard plannedDurationSeconds > 0 else { return 0 }
        return min(1.0, max(0, Double(elapsedSeconds) / plannedDurationSeconds))
    }

    /// Whether overtime (elapsed > planned).
    private var isOvertime: Bool {
        Double(elapsedSeconds) > plannedDurationSeconds
    }

    private var timerColor: Color {
        if isOvertime {
            return .fsDestructive
        } else if timerProgress < 0.7 {
            return .fsTint
        } else if timerProgress < 0.9 {
            return .fsWarning
        } else {
            return .fsDestructive
        }
    }

    /// Whether the sitter is near the parent's location (within 200 meters).
    private var isNearParent: Bool {
        guard let sitterLoc = locationManager.currentLocation,
              let parentLat = booking.parentLatitude,
              let parentLon = booking.parentLongitude else {
            return false
        }
        let sitterLocation = CLLocation(latitude: sitterLoc.latitude, longitude: sitterLoc.longitude)
        let parentLocation = CLLocation(latitude: parentLat, longitude: parentLon)
        return sitterLocation.distance(from: parentLocation) <= 200
    }

    /// Whether the booking is today.
    private var isBookingToday: Bool {
        guard let bookingDate = booking.date else { return false }
        return Calendar.current.isDateInToday(bookingDate)
    }

    /// Whether the sitter can mark arrival.
    /// - If near parent (≤200m) AND booking is today → always allowed (no 15-min window)
    /// - Otherwise → allowed from 15 min before startTime until endTime
    private var canMarkArrival: Bool {
        let calendar = Calendar.current

        guard let startDate = parseBookingDateTime(booking.bookingDate, booking.startTime),
              let endDate = parseBookingDateTime(booking.bookingDate, booking.endTime) else {
            return false
        }

        // Location-based: if sitter is near parent and booking is today, allow arrival
        if isNearParent && isBookingToday && now <= endDate {
            return true
        }

        // Time-based fallback: 15 min window before start
        let windowStart = calendar.date(byAdding: .minute, value: -15, to: startDate) ?? startDate
        return now >= windowStart && now <= endDate
    }

    private var arrivalDisabledReason: String? {
        guard let startDate = parseBookingDateTime(booking.bookingDate, booking.startTime) else {
            return nil
        }

        let calendar = Calendar.current
        let windowStart = calendar.date(byAdding: .minute, value: -15, to: startDate) ?? startDate

        if let endDate = parseBookingDateTime(booking.bookingDate, booking.endTime),
           now > endDate {
            return "חלון סימון ההגעה עבר"
        }

        if now < windowStart {
            // If near parent, this shouldn't appear because canMarkArrival would be true
            let timeFmt = DateFormatter()
            timeFmt.locale = Locale(identifier: "he_IL")
            timeFmt.dateFormat = "HH:mm"
            let timeStr = timeFmt.string(from: windowStart)
            if isBookingToday && booking.parentLatitude != nil {
                return "ניתן לסמן הגעה החל מ-\(timeStr), או כשתגיע למיקום ההורה"
            }
            return "ניתן לסמן הגעה החל מ-\(timeStr)"
        }

        return nil
    }

    /// Parses "yyyy-MM-dd" + "HH:mm" or "HH:mm:ss" into a Date.
    private func parseBookingDateTime(_ dateStr: String, _ timeStr: String) -> Date? {
        let trimmedTime = String(timeStr.prefix(5)) // "HH:mm:ss" → "HH:mm"
        let dateFmt = DateFormatter()
        dateFmt.dateFormat = "yyyy-MM-dd HH:mm"
        return dateFmt.date(from: "\(dateStr) \(trimmedTime)")
    }

    private var counterpartRole: String {
        userRole == .parent ? "בייביסיטר" : "הורה"
    }

    private var statusColor: Color {
        if isActive { return .fsTint }
        if isCompleted { return .fsTint }
        switch booking.status {
        case .pending:    return .fsWarning
        case .confirmed:  return .fsSuccess
        case .inProgress: return .fsTint
        case .cancelled:  return .fsDestructive
        case .expired:    return .fsTertiaryLabel
        }
    }

    private var statusDisplayName: String {
        if isActive { return "בביצוע" }
        if isCompleted { return "הושלם" }
        return booking.status.displayName
    }

    private var statusIcon: String {
        if isActive { return "waveform" }
        if isCompleted { return "checkmark.seal.fill" }
        return booking.status.systemImage
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 0) {
                        // Profile header — always centered
                        profileHeader
                            .padding(.top, FSSpacing.lg)
                            .padding(.bottom, FSSpacing.md)

                        // Status pill
                        statusPill
                            .padding(.bottom, FSSpacing.lg)

                        // Active timer ring (only when in progress)
                        if isActive {
                            timerRingSection
                                .padding(.bottom, FSSpacing.lg)
                        }

                        // Info cards
                        VStack(spacing: FSSpacing.md) {
                            bookingInfoCard

                            if isCompleted {
                                completedSummaryCard
                            }

                            if let notes = booking.notes, !notes.isEmpty {
                                notesCard(notes)
                            }

                            // Error
                            if let error = errorMessage {
                                Text(error)
                                    .font(.fsCaption)
                                    .foregroundStyle(Color.fsDestructive)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, FSSpacing.md)
                            }

                            // Action buttons
                            actionButtons
                                .padding(.top, FSSpacing.xs)
                        }
                        .padding(.horizontal, FSSpacing.md)
                        .padding(.bottom, FSSpacing.xxl)
                    }
                }
                .background(Color.fsGroupedBackground)
                .navigationTitle("פרטי תיאום")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.fsSecondaryLabel)
                                .padding(7)
                                .background(Color.fsTertiaryFill, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .onAppear {
                    startTimerIfNeeded()
                    checkExistingReview()
                    // Start location updates for sitter proximity check
                    if userRole == .sitter && booking.arrivalTime == nil && booking.parentLatitude != nil {
                        locationManager.requestPermission()
                        locationManager.startUpdating()
                    }
                }
                .onDisappear {
                    // Stop location updates when leaving the view
                    if userRole == .sitter {
                        locationManager.stopUpdating()
                    }
                }
                .onReceive(timer) { tick in
                    now = tick
                    if timerActive {
                        updateElapsedTime()
                    }
                }
                .alert("ביטול תיאום", isPresented: $showCancelConfirmation) {
                    TextField("סיבת ביטול (אופציונלי)", text: $cancelReason)
                    Button("בטל תיאום", role: .destructive) {
                        Task { await performCancel() }
                    }
                    Button("חזור", role: .cancel) {}
                } message: {
                    Text("האם אתה בטוח שברצונך לבטל את התיאום?")
                }
                .alert("בקשה לסיום מוקדם", isPresented: $showEndRequestConfirmation) {
                    Button("שלח בקשה", role: .destructive) {
                        Task { await performRequestEnd() }
                    }
                    Button("חזור", role: .cancel) {}
                } message: {
                    Text("הבייביסיטר יקבל התראה ויוכל לאשר או לדחות את הבקשה.")
                }
                .fullScreenCover(isPresented: $showProfileImage) {
                    if let url = counterpartImageURL {
                        ProfileImageViewer(imageURL: url)
                    }
                }
                .sheet(isPresented: $showCounterpartProfile) {
                    if let user = counterpartUser {
                        if user.role == .sitter {
                            SitterDetailSheet(sitter: user)
                                .presentationDetents([.large])
                                .presentationDragIndicator(.visible)
                        } else {
                            ParentDetailSheet(parent: user)
                                .presentationDetents([.large])
                                .presentationDragIndicator(.visible)
                        }
                    }
                }
                .sheet(isPresented: $showPaywall) {
                    PaywallView()
                }
            }

            // Rating popup overlay (parent only, after booking completed)
            if showRatingPopup {
                RatingPopupView(
                    booking: booking,
                    onSubmit: { rating, comment in
                        await submitReview(rating: rating, comment: comment)
                    },
                    onDismiss: {
                        withAnimation(.easeOut(duration: 0.25)) {
                            showRatingPopup = false
                        }
                    }
                )
                .transition(.opacity)
                .zIndex(100)
            }
        }
    }

    // MARK: - Profile Header

    private var profileHeader: some View {
        VStack(spacing: FSSpacing.sm) {
            // Avatar — tap opens counterpart profile
            ZStack {
                Circle()
                    .fill(Color.fsTertiaryFill)
                    .frame(width: 80, height: 80)

                if let url = counterpartImageURL {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            Image(systemName: userRole == .parent ? "person.badge.shield.checkmark" : "figure.and.child.holdinghands")
                                .font(.system(size: 30))
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                    }
                    .frame(width: 80, height: 80)
                    .clipShape(Circle())
                } else {
                    Image(systemName: userRole == .parent ? "person.badge.shield.checkmark" : "figure.and.child.holdinghands")
                        .font(.system(size: 30))
                        .foregroundStyle(Color.fsSecondaryLabel)
                }
            }
            .onTapGesture {
                openCounterpartProfile()
            }

            // Name + Role — tap also opens profile
            VStack(spacing: FSSpacing.xxxs) {
                HStack(spacing: FSSpacing.xxs) {
                    Text(counterpartName)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Color.fsLabel)

                    if !isLoadingProfile {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.fsTertiaryLabel)
                    } else {
                        ProgressView()
                            .controlSize(.mini)
                    }
                }

                Text(counterpartRole)
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
            }
            .onTapGesture {
                openCounterpartProfile()
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Open Counterpart Profile

    private func openCounterpartProfile() {
        guard !isLoadingProfile else { return }
        isLoadingProfile = true
        HapticManager.shared.selection()
        Task {
            do {
                let repo = SitterRepository()
                if userRole == .parent {
                    // Parent viewing → load sitter profile
                    var sitter = try await repo.fetchSitter(id: booking.sitterID)
                    sitter.role = .sitter
                    counterpartUser = sitter
                } else {
                    // Sitter viewing → load parent profile
                    var parent = try await repo.fetchParent(id: booking.parentID)
                    parent.role = .parent
                    counterpartUser = parent
                }
                showCounterpartProfile = true
            } catch {
                print("[BookingDetailView] Error loading counterpart profile: \(error)")
            }
            isLoadingProfile = false
        }
    }

    // MARK: - Status Pill

    private var statusPill: some View {
        HStack(spacing: FSSpacing.xxs) {
            Image(systemName: statusIcon)
                .font(.system(size: 12, weight: .semibold))
                .symbolEffect(.variableColor.iterative, isActive: isActive)

            Text(statusDisplayName)
                .font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(statusColor)
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.xs)
        .background(statusColor.opacity(0.12), in: Capsule())
    }

    // MARK: - Timer Ring Section

    private let ringDiameter: CGFloat = 140
    private let ringStroke: CGFloat = 10
    /// Usable inner diameter for text content (ring diameter – 2× stroke – padding)
    private var innerContentWidth: CGFloat { ringDiameter - ringStroke * 2 - 8 }

    private var timerRingSection: some View {
        VStack(spacing: FSSpacing.md) {
            // Circular progress ring
            ZStack {
                // Track
                Circle()
                    .stroke(Color.fsTertiaryFill, lineWidth: ringStroke)
                    .frame(width: ringDiameter, height: ringDiameter)

                // Animated fill — enters from 0 and fills to current progress
                Circle()
                    .trim(from: 0, to: ringAppeared ? timerProgress : 0)
                    .stroke(
                        timerColor,
                        style: StrokeStyle(lineWidth: ringStroke, lineCap: .round)
                    )
                    .frame(width: ringDiameter, height: ringDiameter)
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.8), value: ringAppeared)
                    .animation(.linear(duration: 1), value: timerProgress)

                // Center content — constrained to stay inside the ring
                VStack(spacing: 2) {
                    Text(formatDuration(seconds: elapsedSeconds))
                        .font(.system(size: 26, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(timerColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())

                    if isOvertime {
                        Text("שעות נוספות")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.fsDestructive)
                            .lineLimit(1)
                    } else {
                        Text("זמן פעיל")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.fsSecondaryLabel)
                            .lineLimit(1)
                    }
                }
                .frame(width: innerContentWidth)
            }
            .onAppear {
                // Trigger ring fill-in animation
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    ringAppeared = true
                }
            }

            // Arrival / Scheduled End times row
            HStack(spacing: FSSpacing.xxl) {
                VStack(spacing: 2) {
                    Text("הגעה")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.fsTertiaryLabel)
                    Text(booking.arrivalTime.map { formatISO($0) } ?? "--:--")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.fsLabel)
                }

                // Separator dot
                Circle()
                    .fill(Color.fsTertiaryLabel)
                    .frame(width: 4, height: 4)

                VStack(spacing: 2) {
                    Text("סיום מתוכנן")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.fsTertiaryLabel)
                    Text(booking.endTime)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.fsLabel)
                }
            }
        }
        .padding(.vertical, FSSpacing.md)
        .padding(.horizontal, FSSpacing.lg)
        .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.lg))
        .padding(.horizontal, FSSpacing.md)
        .transition(.asymmetric(
            insertion: .scale(scale: 0.85).combined(with: .opacity),
            removal: .opacity
        ))
    }

    // MARK: - Booking Info Card

    private var bookingInfoCard: some View {
        VStack(spacing: 0) {
            infoRow(icon: "calendar", label: "תאריך", value: booking.formattedDate)
            infoDivider
            infoRow(icon: "clock", label: "שעות", value: booking.timeRange)

            if let hours = booking.durationHours {
                infoDivider
                infoRow(icon: "hourglass", label: "משך", value: "\(String(format: "%.1f", hours)) שעות")
            }

            infoDivider
            infoRow(icon: "sheqelsign.circle", label: "מחיר", value: booking.priceDisplay, valueColor: .fsTint)

            if !booking.kidsIDs.isEmpty {
                infoDivider
                infoRow(icon: "figure.2.and.child.holdinghands", label: "ילדים", value: "\(booking.kidsIDs.count)")
            }

            if let arrival = booking.arrivalTime, !isActive {
                infoDivider
                infoRow(icon: "arrow.down.to.line", label: "זמן הגעה", value: formatISO(arrival))
            }

            if let finish = booking.finishTime {
                infoDivider
                infoRow(icon: "arrow.up.to.line", label: "זמן סיום", value: formatISO(finish))
            }

            if let reason = booking.cancellationReason, !reason.isEmpty {
                infoDivider
                infoRow(icon: "exclamationmark.bubble", label: "סיבת ביטול", value: reason, valueColor: .fsDestructive)
            }
        }
        .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.lg))
    }

    private func infoRow(icon: String, label: String, value: String, valueColor: Color = .fsLabel) -> some View {
        HStack(spacing: FSSpacing.sm) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundStyle(Color.fsTertiaryLabel)
                .frame(width: 24, height: 24)

            Text(label)
                .font(.fsSubheadline)
                .foregroundStyle(Color.fsSecondaryLabel)

            Spacer()

            Text(value)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(valueColor)
        }
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.sm)
    }

    private var infoDivider: some View {
        Divider()
            .padding(.leading, FSSpacing.md + 24 + FSSpacing.sm)
    }

    // MARK: - Notes Card

    private func notesCard(_ notes: String) -> some View {
        VStack(alignment: .leading, spacing: FSSpacing.xs) {
            HStack(spacing: FSSpacing.xs) {
                Image(systemName: "note.text")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.fsTertiaryLabel)
                Text("הערות")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.fsLabel)
            }

            Text(notes)
                .font(.fsBody)
                .foregroundStyle(Color.fsSecondaryLabel)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(FSSpacing.md)
        .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.lg))
    }

    // MARK: - Completed Summary

    private var bookingSummary: (
        arrivalTime: String,
        finishTime: String,
        totalMinutes: Int,
        overtimeMinutes: Int,
        basePrice: Double,
        overtimeCost: Double,
        totalPrice: Double
    ) {
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let arrivalStr = booking.arrivalTime ?? ""
        let finishStr = booking.finishTime ?? ""

        let arrivalDate = isoFormatter.date(from: arrivalStr)
            ?? ISO8601DateFormatter().date(from: arrivalStr)
        let finishDate = isoFormatter.date(from: finishStr)
            ?? ISO8601DateFormatter().date(from: finishStr)

        let timeFmt = DateFormatter()
        timeFmt.locale = Locale(identifier: "he_IL")
        timeFmt.dateFormat = "HH:mm"

        let arrivalDisplay = arrivalDate.map { timeFmt.string(from: $0) } ?? "--:--"
        let finishDisplay = finishDate.map { timeFmt.string(from: $0) } ?? "--:--"

        var totalMinutes = 0
        if let a = arrivalDate, let f = finishDate {
            totalMinutes = max(0, Int(f.timeIntervalSince(a) / 60))
        }

        var overtimeMinutes = 0
        if let f = finishDate {
            if let plannedEnd = parseBookingDateTime(booking.bookingDate, booking.endTime) {
                overtimeMinutes = max(0, Int(f.timeIntervalSince(plannedEnd) / 60))
            }
        }

        let basePrice = booking.totalPrice
        let durationHours = booking.durationHours ?? 1
        let hourlyRate = durationHours > 0 ? basePrice / durationHours : 0
        let overtimeCost = overtimeMinutes > 0 ? (Double(overtimeMinutes) / 60.0) * hourlyRate : 0
        let totalPrice = basePrice + overtimeCost

        return (arrivalDisplay, finishDisplay, totalMinutes, overtimeMinutes, basePrice, overtimeCost, totalPrice)
    }

    private var completedSummaryCard: some View {
        let summary = bookingSummary

        return VStack(spacing: 0) {
            // Header
            HStack(spacing: FSSpacing.xs) {
                Image(systemName: "doc.text.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.fsTint)
                Text("סיכום הזמנה")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.fsLabel)
                Spacer()
            }
            .padding(.horizontal, FSSpacing.md)
            .padding(.vertical, FSSpacing.sm)

            Divider().padding(.horizontal, FSSpacing.md)

            VStack(spacing: 0) {
                summaryRow(label: "שעת הגעה", value: summary.arrivalTime)
                summaryRow(label: "שעת סיום", value: summary.finishTime)

                let totalHrs = summary.totalMinutes / 60
                let totalMins = summary.totalMinutes % 60
                let durationStr = totalHrs > 0
                    ? "\(totalHrs) שעות\(totalMins > 0 ? " \(totalMins) דקות" : "")"
                    : "\(totalMins) דקות"
                summaryRow(label: "משך כולל", value: durationStr)

                if summary.overtimeMinutes > 0 {
                    let otHrs = summary.overtimeMinutes / 60
                    let otMins = summary.overtimeMinutes % 60
                    let otStr = otHrs > 0
                        ? "+\(otHrs) שעות\(otMins > 0 ? " \(otMins) דקות" : "")"
                        : "+\(otMins) דקות"
                    summaryRow(label: "זמן חריגה", value: otStr, isHighlighted: true)
                }

                Divider()
                    .padding(.horizontal, FSSpacing.md)
                    .padding(.vertical, FSSpacing.xxs)

                summaryRow(label: "מחיר בסיס", value: "₪\(Int(summary.basePrice))")

                if summary.overtimeCost > 0 {
                    summaryRow(label: "תוספת חריגה", value: "+₪\(Int(summary.overtimeCost))", isHighlighted: true)
                }

                Divider()
                    .padding(.horizontal, FSSpacing.md)
                    .padding(.vertical, FSSpacing.xxs)

                // Total
                HStack {
                    Text("סה״כ לתשלום")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.fsLabel)
                    Spacer()
                    Text("₪\(Int(summary.totalPrice))")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.fsTint)
                }
                .padding(.horizontal, FSSpacing.md)
                .padding(.vertical, FSSpacing.sm)
            }
        }
        .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.lg))
    }

    private func summaryRow(label: String, value: String, isHighlighted: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(.fsSubheadline)
                .foregroundStyle(isHighlighted ? Color.fsDestructive : Color.fsSecondaryLabel)
            Spacer()
            Text(value)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isHighlighted ? Color.fsDestructive : Color.fsLabel)
        }
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.xxs + 2)
    }

    // MARK: - Action Buttons

    @ViewBuilder
    private var actionButtons: some View {
        if isProcessing {
            ProgressView()
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .padding(.vertical, FSSpacing.lg)
        } else {
            VStack(spacing: FSSpacing.sm) {
                if userRole == .sitter {
                    sitterActions
                }
                if userRole == .parent {
                    parentActions
                }
            }
        }
    }

    @ViewBuilder
    private var sitterActions: some View {
        switch booking.status {
        case .pending:
            Button {
                Task { await performConfirm() }
            } label: {
                Label("אשר תיאום", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button(role: .destructive) {
                showCancelConfirmation = true
            } label: {
                Label("דחה תיאום", systemImage: "xmark.circle")
                    .font(.system(size: 17, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)

        case .confirmed, .inProgress:
            if booking.arrivalTime == nil {
                // Location proximity indicator
                if isBookingToday && booking.parentLatitude != nil {
                    HStack(spacing: FSSpacing.xs) {
                        Image(systemName: isNearParent ? "location.fill" : "location")
                            .font(.system(size: 13))
                        Text(isNearParent ? "נמצאת ליד מיקום ההורה" : "עדיין לא ליד מיקום ההורה")
                            .font(.fsCaption)
                            .fontWeight(.medium)
                    }
                    .foregroundStyle(isNearParent ? Color.fsSuccess : Color.fsSecondaryLabel)
                    .padding(.horizontal, FSSpacing.md)
                    .padding(.vertical, FSSpacing.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        (isNearParent ? Color.fsSuccess : Color.fsFill).opacity(0.12),
                        in: RoundedRectangle(cornerRadius: FSRadius.sm)
                    )
                    .animation(.easeInOut(duration: 0.3), value: isNearParent)
                }

                if shiftManager.isActive {
                    VStack(spacing: FSSpacing.xs) {
                        Label("הגעתי", systemImage: "arrow.down.to.line")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .foregroundStyle(Color.fsTertiaryLabel)
                            .background(Color.fsFill, in: RoundedRectangle(cornerRadius: 12))

                        HStack(spacing: FSSpacing.xxs) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                            Text("לא ניתן לסמן הגעה — יש תיאום פעיל אחר בביצוע")
                                .font(.fsCaption)
                        }
                        .foregroundStyle(Color.fsWarning)
                    }
                } else if !canMarkArrival {
                    VStack(spacing: FSSpacing.xs) {
                        Label("הגעתי", systemImage: "arrow.down.to.line")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .foregroundStyle(Color.fsTertiaryLabel)
                            .background(Color.fsFill, in: RoundedRectangle(cornerRadius: 12))

                        if let reason = arrivalDisabledReason {
                            HStack(spacing: FSSpacing.xxs) {
                                Image(systemName: "clock.badge.exclamationmark")
                                    .font(.system(size: 12))
                                Text(reason)
                                    .font(.fsCaption)
                            }
                            .foregroundStyle(Color.fsSecondaryLabel)
                        }
                    }
                } else {
                    Button {
                        Task { await performArrival() }
                    } label: {
                        Label("הגעתי", systemImage: "arrow.down.to.line")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            } else if booking.finishTime == nil {
                // Active shift — show end request banner if applicable
                if booking.hasActiveEndRequest {
                    endRequestBanner
                }

                Button {
                    Task { await performFinish() }
                } label: {
                    Label("סיימתי", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.fsSuccess)
                .controlSize(.large)
            }

            if booking.finishTime == nil && !booking.hasActiveEndRequest {
                Button(role: .destructive) {
                    showCancelConfirmation = true
                } label: {
                    Label("בטל תיאום", systemImage: "xmark.circle")
                        .font(.fsSubheadline)
                }
                .padding(.top, FSSpacing.xxs)
            }

        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var parentActions: some View {
        switch booking.status {
        case .pending, .confirmed, .inProgress:
            if booking.finishTime == nil {
                if isActive {
                    // Active shift — show request end or waiting state
                    if booking.hasActiveEndRequest {
                        // Pending end request — show waiting label
                        HStack(spacing: FSSpacing.xs) {
                            ProgressView()
                                .controlSize(.small)
                            Text("ממתין לאישור הבייביסיטר")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.fsFill, in: RoundedRectangle(cornerRadius: 12))
                    } else {
                        // No end request yet — show request button
                        Button {
                            showEndRequestConfirmation = true
                        } label: {
                            Label("בקשה לסיום", systemImage: "hand.raised.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.fsWarning)
                        .controlSize(.large)
                    }
                } else {
                    // Not active — show regular cancel
                    Button(role: .destructive) {
                        showCancelConfirmation = true
                    } label: {
                        Label("בטל תיאום", systemImage: "xmark.circle")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            } else if hasReviewed && existingRating > 0 {
                // Already rated — show the rating that was given
                VStack(spacing: FSSpacing.xs) {
                    Text("הדירוג שלך")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.fsSecondaryLabel)
                    HStack(spacing: 4) {
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: star <= existingRating ? "star.fill" : "star")
                                .font(.system(size: 22))
                                .foregroundStyle(star <= existingRating ? .orange : Color.fsTertiaryLabel)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: 12))
            } else if !hasReviewed {
                // Booking completed — prompt parent to rate sitter
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                        showRatingPopup = true
                    }
                } label: {
                    Label("דרג את הבייביסיטר", systemImage: "star.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.fsWarning)
                .controlSize(.large)
            }

        default:
            EmptyView()
        }
    }

    // MARK: - End Request Banner (Sitter Side)

    private var endRequestBanner: some View {
        VStack(spacing: FSSpacing.sm) {
            // Alert banner
            HStack(spacing: FSSpacing.xs) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Color.fsWarning)
                Text("ההורה מבקש לסיים מוקדם")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.fsLabel)
                Spacer()
            }
            .padding(FSSpacing.sm)
            .background(Color.fsWarning.opacity(0.12), in: RoundedRectangle(cornerRadius: FSRadius.md))

            // Approve / Decline buttons
            HStack(spacing: FSSpacing.sm) {
                Button {
                    Task { await performApproveEndRequest() }
                } label: {
                    Label("אשר סיום", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.fsSuccess)

                Button {
                    Task { await performDeclineEndRequest() }
                } label: {
                    Label("דחה בקשה", systemImage: "xmark.circle")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.bottom, FSSpacing.xs)
    }

    // MARK: - Actions

    private func performConfirm() async {
        isProcessing = true
        errorMessage = nil

        // Check booking limit for free-tier sitters
        if userRole == .sitter && !subscriptionManager.isEntitled {
            do {
                let count = try await repository.countActiveBookingsThisMonth(sitterID: booking.sitterID)
                if count >= 3 {
                    isProcessing = false
                    showPaywall = true
                    return
                }
            } catch {
                print("[BookingDetail] Limit check failed: \(error)")
            }
        }

        HapticManager.shared.notification(.success)
        do {
            _ = try await repository.updateBookingStatus(id: booking.id, status: .confirmed)
            await onAction()
            dismiss()
        } catch {
            errorMessage = "אישור התיאום נכשל."
        }
        isProcessing = false
    }

    private func performCancel() async {
        HapticManager.shared.impact(.medium)
        isProcessing = true
        errorMessage = nil
        do {
            _ = try await repository.cancelBooking(id: booking.id, reason: cancelReason.isEmpty ? nil : cancelReason)
            await onAction()
            dismiss()
        } catch {
            errorMessage = "ביטול התיאום נכשל."
        }
        isProcessing = false
    }

    private func performArrival() async {
        HapticManager.shared.impact(.light)
        isProcessing = true
        errorMessage = nil
        do {
            // Suppress the toast for our own arrival update
            badgeManager.suppressedBookingID = booking.id
            let updatedBooking = try await repository.markArrival(id: booking.id)
            ShiftManager.shared.startShift(booking: updatedBooking, userRole: userRole)
            await onAction()
            dismiss()
        } catch {
            badgeManager.suppressedBookingID = nil
            errorMessage = "סימון ההגעה נכשל."
        }
        isProcessing = false
    }

    private func performFinish() async {
        HapticManager.shared.notification(.success)
        isProcessing = true
        errorMessage = nil
        do {
            _ = try await repository.markFinished(id: booking.id)
            ShiftManager.shared.endShift()
            await onAction()
            dismiss()
        } catch {
            errorMessage = "סימון הסיום נכשל."
        }
        isProcessing = false
    }

    // MARK: - End Request Actions

    private func performRequestEnd() async {
        isProcessing = true
        errorMessage = nil
        do {
            _ = try await repository.requestEnd(id: booking.id)
            // Notify the sitter
            try? await notificationRepository.createNotification(
                userID: booking.sitterID,
                type: "end_requested",
                title: "בקשה לסיום מוקדם",
                message: "\(booking.parentName ?? "ההורה") מבקש/ת לסיים את השמרטפות מוקדם",
                status: nil,
                bookingId: booking.id,
                relatedUserId: booking.parentID
            )
            await onAction()
        } catch {
            errorMessage = "שליחת הבקשה נכשלה."
        }
        isProcessing = false
    }

    private func performApproveEndRequest() async {
        HapticManager.shared.notification(.success)
        isProcessing = true
        errorMessage = nil
        do {
            _ = try await repository.approveEndRequest(id: booking.id)
            ShiftManager.shared.endShift()
            // Notify the parent
            try? await notificationRepository.createNotification(
                userID: booking.parentID,
                type: "end_request_approved",
                title: "הבקשה אושרה",
                message: "\(booking.sitterName ?? "הבייביסיטר") אישר/ה את בקשת הסיום",
                status: nil,
                bookingId: booking.id,
                relatedUserId: booking.sitterID
            )
            await onAction()
            dismiss()
        } catch {
            errorMessage = "אישור הבקשה נכשל."
        }
        isProcessing = false
    }

    private func performDeclineEndRequest() async {
        HapticManager.shared.impact(.medium)
        isProcessing = true
        errorMessage = nil
        do {
            _ = try await repository.declineEndRequest(id: booking.id)
            // Notify the parent
            try? await notificationRepository.createNotification(
                userID: booking.parentID,
                type: "end_request_declined",
                title: "הבקשה נדחתה",
                message: "\(booking.sitterName ?? "הבייביסיטר") דחה/תה את בקשת הסיום",
                status: nil,
                bookingId: booking.id,
                relatedUserId: booking.sitterID
            )
            await onAction()
        } catch {
            errorMessage = "דחיית הבקשה נכשלה."
        }
        isProcessing = false
    }

    // MARK: - Review

    /// Check if the parent already reviewed this booking (avoid duplicate reviews).
    private func checkExistingReview() {
        guard userRole == .parent, isCompleted else { return }
        Task {
            do {
                let reviews = try await reviewRepository.fetchReviewsByParent(parentID: booking.parentID)
                if let existingReview = reviews.first(where: { $0.bookingID == booking.id }) {
                    hasReviewed = true
                    existingRating = existingReview.rating
                }
            } catch {
                // Silently fail — button will stay visible but submit will fail gracefully
                print("[BookingDetail] Failed to check existing review: \(error)")
            }
        }
    }

    /// Submit the review to Supabase.
    private func submitReview(rating: Int, comment: String?) async {
        let insert = ReviewInsert(
            parentID: booking.parentID,
            sitterID: booking.sitterID,
            bookingID: booking.id,
            rating: rating,
            comment: comment
        )
        do {
            _ = try await reviewRepository.createReview(insert)
            hasReviewed = true
            existingRating = rating
        } catch {
            print("[BookingDetail] Failed to submit review: \(error)")
            errorMessage = "שליחת הדירוג נכשלה."
        }
    }

    // MARK: - Helpers

    private func startTimerIfNeeded() {
        if isActive, let arrivalStr = booking.arrivalTime {
            let isoFmt = ISO8601DateFormatter()
            isoFmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let arrivalDate = isoFmt.date(from: arrivalStr)
                ?? ISO8601DateFormatter().date(from: arrivalStr)
            if let arrival = arrivalDate {
                elapsedSeconds = Int(Date().timeIntervalSince(arrival))
                timerActive = true
            }
        }
    }

    private func updateElapsedTime() {
        if let arrivalStr = booking.arrivalTime {
            let isoFmt = ISO8601DateFormatter()
            isoFmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let arrivalDate = isoFmt.date(from: arrivalStr)
                ?? ISO8601DateFormatter().date(from: arrivalStr)
            if let arrival = arrivalDate {
                elapsedSeconds = Int(Date().timeIntervalSince(arrival))
            }
        }
    }

    private func formatDuration(seconds: Int) -> String {
        let isOT = seconds > Int(plannedDurationSeconds)
        let displaySeconds = isOT ? seconds - Int(plannedDurationSeconds) : seconds
        let prefix = isOT ? "+" : ""
        let hrs = displaySeconds / 3600
        let mins = (displaySeconds % 3600) / 60
        let secs = displaySeconds % 60
        if hrs > 0 {
            return "\(prefix)\(String(format: "%d:%02d:%02d", hrs, mins, secs))"
        } else {
            return "\(prefix)\(String(format: "%02d:%02d", mins, secs))"
        }
    }

    private func parseTime(_ timeStr: String) -> Date? {
        parseBookingDateTime(booking.bookingDate, timeStr)
    }

    private func formatISO(_ isoString: String) -> String {
        let isoFmt = ISO8601DateFormatter()
        isoFmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = isoFmt.date(from: isoString) ?? ISO8601DateFormatter().date(from: isoString)
        guard let d = date else { return isoString }
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }
}

// MARK: - Detail Row (kept for backward compatibility)

struct DetailRow: View {
    let icon: String
    let label: String
    let value: String

    var body: some View {
        HStack {
            Label(label, systemImage: icon)
                .font(.fsSubheadline)
                .foregroundStyle(Color.fsSecondaryLabel)
                .frame(width: 100, alignment: .leading)

            Spacer()

            Text(value)
                .font(.fsBody)
                .foregroundStyle(Color.fsLabel)
        }
    }
}

// ProfileView.swift
// Findsiter
//
// Displays the authenticated user's profile with options
// to edit, manage subscription, appearance, and sign out.

import SwiftUI
import StoreKit

struct ProfileView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(SubscriptionManager.self) private var subscriptionManager
    @Environment(AppearanceManager.self) private var appearanceManager
    @Environment(AppVersionManager.self) private var versionManager
    @Environment(\.colorScheme) private var colorScheme
    @State private var showPaywall = false
    @State private var bookings: [Booking] = []
    @State private var showNotificationPrefs = false
    @State private var showAppStoreOverlay = false

    @State private var webSheetItem: WebSheetItem?
    @State private var showIDVerification = false
    @State private var showDeleteConfirmation = false
    @State private var deleteConfirmationText = ""
    @State private var isDeleting = false
    @State private var navigateToAvailability = false
    @State private var showSubscriptionDetail = false

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }


    var body: some View {
        @Bindable var appearance = appearanceManager

        List {
            // New version available — above profile, below "הגדרות" title
            if let version = versionManager.availableVersion, versionManager.updateType == .none {
                Section {
                    Button {
                        showAppStoreOverlay = true
                    } label: {
                        HStack(spacing: FSSpacing.md) {
                            ZStack {
                                Circle()
                                    .fill(Color.fsTint.opacity(0.15))
                                    .frame(width: 40, height: 40)
                                Image(systemName: "arrow.down.app.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(Color.fsTint)
                            }

                            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                                Text("גרסה חדשה זמינה")
                                    .font(.fsHeadline)
                                    .foregroundStyle(Color.fsLabel)
                                Text("גרסה \(version)")
                                    .font(.fsCaption)
                                    .foregroundStyle(Color.fsSecondaryLabel)
                            }

                            Spacer()

                            Text("עדכן")
                                .font(.fsSubheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, FSSpacing.sm)
                                .padding(.vertical, FSSpacing.xxs)
                                .background(Color.fsTint)
                                .clipShape(Capsule())
                        }
                        .padding(.vertical, FSSpacing.xs)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Profile header section — tappable block → opens profile page
            if let user = currentUser {
                Section {
                    NavigationLink {
                        UserProfileView()
                            .environment(authViewModel)
                    } label: {
                        HStack(spacing: FSSpacing.md) {
                            profileAvatar(user: user)

                            VStack(alignment: .leading, spacing: FSSpacing.xxs) {
                                // Name first, verified icon after (after last name in RTL)
                                HStack(spacing: FSSpacing.xs) {
                                    Text(user.name)
                                        .font(.fsTitle)
                                        .foregroundStyle(Color.fsLabel)
                                    if user.role == .sitter && user.idVerified == true {
                                        Image(systemName: "checkmark.seal.fill")
                                            .font(.system(size: 16))
                                            .foregroundStyle(Color.fsVerified)
                                    }
                                }

                                if let city = user.cityDisplayName {
                                    Text(city)
                                        .font(.fsSubheadline)
                                        .foregroundStyle(Color.fsTertiaryLabel)
                                }
                            }

                            Spacer()
                        }
                        .padding(.vertical, FSSpacing.xs)
                    }
                }
            }

            // ID Verification reminder (unverified sitters only)
            if let user = currentUser, user.role == .sitter, user.idVerified != true {
                Section {
                    Button {
                        showIDVerification = true
                    } label: {
                        HStack(spacing: FSSpacing.md) {
                            ZStack {
                                Circle()
                                    .fill(Color.fsWarning.opacity(0.15))
                                    .frame(width: 40, height: 40)
                                Image(systemName: "exclamationmark.shield.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(Color.fsWarning)
                            }

                            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                                Text("אמת את הזהות שלך")
                                    .font(.fsHeadline)
                                    .foregroundStyle(Color.fsLabel)
                                Text("אימות זהות מגביר את האמון של הורים ומקדם את הפרופיל שלך")
                                    .font(.fsCaption)
                                    .foregroundStyle(Color.fsSecondaryLabel)
                                    .lineLimit(2)
                            }

                            Spacer()

                            Image(systemName: "chevron.left")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.fsTertiaryLabel)
                        }
                        .padding(.vertical, FSSpacing.xs)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Sitter availability management
            if let user = currentUser, user.role == .sitter {
                Section(header: Text("זמינות")) {
                    NavigationLink {
                        SitterAvailabilityView(bookings: bookings)
                    } label: {
                        Label("ניהול זמינות", systemImage: "calendar.badge.plus")
                    }

                    // Availability summary blocks
                    availabilitySummary(user: user)
                }
            }

            // Subscription section (both roles)
            if currentUser != nil {
                Section(header: Text("מנוי")) {
                    subscriptionRow
                }
            }

            // Premium features (sitters only)
            if let user = currentUser, user.role == .sitter {
                Section(header: Text("פרימיום")) {
                    NavigationLink {
                        EarningsView(sitterID: user.id)
                    } label: {
                        HStack {
                            Label("נתוני הכנסות", systemImage: "chart.bar.fill")
                            Spacer()
                            if !subscriptionManager.isEntitled {
                                Image(systemName: "crown.fill")
                                    .font(.fsCaption)
                                    .foregroundStyle(Color.fsTint)
                            }
                        }
                    }

                    NavigationLink {
                        MyFansView(sitterID: user.id)
                    } label: {
                        HStack {
                            Label("מי שמר אותי", systemImage: "heart.text.square")
                            Spacer()
                            if !subscriptionManager.isEntitled {
                                Image(systemName: "crown.fill")
                                    .font(.fsCaption)
                                    .foregroundStyle(Color.fsTint)
                            }
                        }
                    }
                }
            }

            // Preferences section
            Section(header: Text("העדפות")) {
                Picker(selection: $appearance.mode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.displayName)
                            .tag(mode)
                    }
                } label: {
                    SettingsRow(title: "מראה", icon: appearance.mode.systemImage, color: .purple)
                }
                .tint(.secondary)

                Picker(selection: $appearance.activeSitterMode) {
                    ForEach(ActiveSitterDisplayMode.allCases) { mode in
                        Text(mode.pickerDisplayName)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .tag(mode)
                    }
                } label: {
                    SettingsRow(title: "בייביסיטר פעיל", icon: "timer.circle.fill", color: .orange)
                }
                .tint(.secondary)
                
                notificationPreferencesRow
                SettingsRow(title: "שפה", icon: "globe", color: .blue)
            }
            
            // Privacy & Security section
            Section(header: Text("פרטיות ואבטחה")) {
                NavigationLink(destination: PrivacySecurityView()) {
                   SettingsRow(title: "פרטיות ואבטחה", icon: "lock.shield.fill", color: .gray)
                }
                
                NavigationLink(destination: BlockedUsersView()) {
                    SettingsRow(title: "משתמשים חסומים", icon: "person.slash.fill", color: .red)
                }
                
                NavigationLink(destination: CalendarSyncView()) {
                    SettingsRow(title: "סנכרון יומן", icon: "calendar", color: .green)
                }
            }

            // About section
            Section(header: Text("אודות")) {
                NavigationLink(destination: AboutView()) {
                    SettingsRow(title: "אודות", icon: "info.circle.fill", color: .gray)
                }
                
                Button {
                    openWebView(url: "https://findsiter.com/legal/privacy", title: "מדיניות פרטיות")
                } label: {
                   SettingsRow(title: "מדיניות פרטיות", icon: "hand.raised.fill", color: .blue)
                }
                
                Button {
                    openWebView(url: "https://findsiter.com/legal/terms", title: "תנאי שימוש")
                } label: {
                   SettingsRow(title: "תנאי שימוש", icon: "doc.text.fill", color: .gray)
                }
                
                Button {
                    openWebView(url: "https://findsiter.com/legal/accessibility", title: "הצהרת נגישות")
                } label: {
                   SettingsRow(title: "הצהרת נגישות", icon: "accessibility", color: .blue)
                }
                
                NavigationLink(destination: SupportView()) {
                    SettingsRow(title: "תמיכה ועזרה", icon: "questionmark.circle.fill", color: .purple)
                }
            }
            
            // Account actions
            Section(header: Text("חשבון")) {
                Button(role: .destructive) {
                    Task { await authViewModel.signOut() }
                } label: {
                    Label("התנתק", systemImage: "rectangle.portrait.and.arrow.forward")
                        .foregroundStyle(Color.fsDestructive)
                }
            }

            // Delete account — separate section
            Section(footer: Text("מחיקת החשבון תסיר את כל המידע שלך לצמיתות ולא ניתן יהיה לשחזר אותו.")) {
                Button(role: .destructive) {
                    deleteConfirmationText = ""
                    showDeleteConfirmation = true
                } label: {
                    Label("מחיקת חשבון", systemImage: "trash.fill")
                        .foregroundStyle(Color.fsDestructive)
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .contentMargins(.top, 16, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color.fsGroupedBackground)
        #else
        .listStyle(.sidebar)
        #endif
        .navigationTitle("הגדרות")
        .appStoreOverlay(isPresented: $showAppStoreOverlay) {
            SKOverlay.AppConfiguration(appIdentifier: "6758737943", position: .bottom)
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .sheet(isPresented: $showSubscriptionDetail) {
            ActiveSubscriptionSheet()
        }
        .sheet(item: $webSheetItem) { item in
            WebViewSheet(url: item.url, title: item.title)
        }
        .sheet(isPresented: $showIDVerification) {
            IDVerificationView(
                onVerified: {
                    // User state is already updated inside IDVerificationView
                },
                userID: currentUser?.id,
                onboardingBirthDate: currentUser?.birthdate.flatMap {
                    let fmt = DateFormatter()
                    fmt.dateFormat = "yyyy-MM-dd"
                    return fmt.date(from: $0)
                },
                onboardingFirstName: currentUser?.name.components(separatedBy: " ").first,
                onboardingLastName: currentUser?.name.components(separatedBy: " ").last
            )
            .environment(authViewModel)
        }
        .alert("הפעלה מחדש נדרשת", isPresented: $appearance.showRestartAlertForDynamicIsland) {
            Button("ביטול", role: .cancel) {
                appearance.showRestartAlertForDynamicIsland = false
            }
            Button("הפעלה מחדש") {
                appearance.showRestartAlertForDynamicIsland = false
                #if os(iOS)
                exit(0)
                #endif
            }
        } message: {
            Text("יש להפעיל מחדש את האפליקציה כדי שדינמיק איילנד יחזור לעבוד.")
        }
        .alert("מחיקת חשבון", isPresented: $showDeleteConfirmation) {
            TextField("הקלד delete לאישור", text: $deleteConfirmationText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("ביטול", role: .cancel) {
                deleteConfirmationText = ""
            }
            Button("מחק לצמיתות", role: .destructive) {
                if deleteConfirmationText.lowercased() == "delete" {
                    performDeleteAccount()
                }
            }
            .disabled(deleteConfirmationText.lowercased() != "delete")
        } message: {
            Text("האם אתה בטוח? פעולה זו הינה בלתי הפיכה.\nכל המידע שלך יימחק לצמיתות.\nכדי לאשר, הקלד 'delete'.")
        }
        .overlay {
            if isDeleting {
                ZStack {
                    Color.black.opacity(0.4).ignoresSafeArea()
                    ProgressView("מוחק חשבון...")
                        .padding(FSSpacing.lg)
                        .background(.regularMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                }
            }
        }
        .task {
            if let user = currentUser, user.role == .sitter {
                do {
                    let repo = BookingRepository()
                    bookings = try await repo.fetchBookings(userID: user.id, userRole: .sitter)
                } catch {
                    print("[ProfileView] Error fetching bookings: \(error)")
                }
            }
        }
        .onChange(of: authViewModel.showIDVerificationFromReminder) { _, show in
            if show {
                showIDVerification = true
                authViewModel.showIDVerificationFromReminder = false
            }
        }
        .onChange(of: authViewModel.showAvailabilityFromPrompt) { _, show in
            if show {
                navigateToAvailability = true
                authViewModel.showAvailabilityFromPrompt = false
            }
        }
        .navigationDestination(isPresented: $navigateToAvailability) {
            SitterAvailabilityView(bookings: bookings)
        }
    }
    
    private func performDeleteAccount() {
        isDeleting = true
        Task {
            do {
                try await authViewModel.deleteAccount()
            } catch {
                print("[ProfileView] Delete account error: \(error)")
            }
            isDeleting = false
        }
    }

    private func openWebView(url: String, title: String) {
        if let link = URL(string: url) {
            self.webSheetItem = WebSheetItem(url: link, title: title)
        }
    }

    // MARK: - Profile Avatar

    @ViewBuilder
    private func profileAvatar(user: AppUser) -> some View {
        ZStack {
            Circle()
                .fill(Color.fsTertiaryFill)
                .frame(width: 72, height: 72)

            if let url = user.profileImageURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure, .empty:
                        AvatarPlaceholder(size: 72)
                    @unknown default:
                        AvatarPlaceholder(size: 72)
                    }
                }
                .frame(width: 72, height: 72)
                .clipShape(Circle())
            } else {
                AvatarPlaceholder(size: 72)
            }
        }
    }

    // MARK: - Availability Summary Grid

    private static let dayKeys = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    private static let dayLabels = ["א׳", "ב׳", "ג׳", "ד׳", "ה׳", "ו׳", "ש׳"]
    private static let slotKeys = ["morning", "afternoon", "evening", "night"]
    private static let slotLabels = ["בוקר", "צהריים", "ערב", "לילה"]
    private static let slotIcons = ["sunrise.fill", "sun.max.fill", "sunset.fill", "moon.fill"]

    @ViewBuilder
    private func availabilitySummary(user: AppUser) -> some View {
        let availability = user.availability ?? [:]
        let calendar = Calendar.current

        let hasAnySlot = Self.dayKeys.contains { dayKey in
            Self.slotKeys.contains { slotKey in
                availability["\(dayKey)_\(slotKey)"] == true
            }
        }

        if !hasAnySlot {
            HStack(spacing: FSSpacing.xs) {
                Image(systemName: "calendar.badge.exclamationmark")
                    .foregroundStyle(Color.fsTertiaryLabel)
                Text("לא הוגדרה זמינות")
                    .font(.fsCaption)
                    .foregroundStyle(Color.fsSecondaryLabel)
            }
        } else {
            // Grid layout matching SitterAvailabilityGrid style (enlarged for settings)
            Grid(horizontalSpacing: FSSpacing.xs, verticalSpacing: FSSpacing.xs) {
                // Header row — day labels
                GridRow {
                    Color.clear
                        .gridCellUnsizedAxes([.horizontal, .vertical])

                    ForEach(0..<7, id: \.self) { index in
                        Text(Self.dayLabels[index])
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.fsSecondaryLabel)
                            .frame(maxWidth: .infinity)
                    }
                }

                // Time-slot rows
                ForEach(Array(zip(Self.slotKeys, Self.slotLabels).enumerated()), id: \.offset) { idx, pair in
                    let (slotKey, _) = pair

                    GridRow {
                        // Slot icon
                        Image(systemName: Self.slotIcons[idx])
                            .font(.system(size: 12))
                            .foregroundStyle(Color.fsSecondaryLabel)
                            .frame(width: 28, alignment: .center)

                        // Day cells
                        ForEach(Array(Self.dayKeys.enumerated()), id: \.offset) { dayIdx, dayKey in
                            let fullKey = "\(dayKey)_\(slotKey)"
                            let isActive = availability[fullKey] == true
                            let isBooked = isActive && hasBookingForSlot(dayKey: dayKey, slotKey: slotKey, calendar: calendar)

                            let activeSlotColor = colorScheme == .light
                                ? Color(red: 49/255, green: 47/255, blue: 55/255)
                                : Color.fsTint.opacity(0.85)
                            let checkmarkColor = Color.white

                            RoundedRectangle(cornerRadius: 6)
                                .fill(isBooked ? Color.fsWarning.opacity(0.85) : (isActive ? activeSlotColor : Color.fsTertiaryFill))
                                .frame(height: 36)
                                .overlay {
                                    if isBooked {
                                        Image(systemName: "lock.fill")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(.white)
                                    } else if isActive {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(checkmarkColor)
                                    }
                                }
                        }
                    }
                }
            }
            .padding(FSSpacing.md)
            .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))
        }
    }

    /// Check if a day+slot has any active bookings (for summary grid lock icons).
    private func hasBookingForSlot(dayKey: String, slotKey: String, calendar: Calendar) -> Bool {
        let today = calendar.startOfDay(for: Date())
        let dayIndex = Self.dayKeys.firstIndex(of: dayKey) ?? 0

        let slotRange: (start: Int, end: Int)
        switch slotKey {
        case "morning": slotRange = (6, 12)
        case "afternoon": slotRange = (12, 18)
        case "evening": slotRange = (18, 22)
        case "night": slotRange = (22, 24)
        default: slotRange = (0, 24)
        }

        let base = calendar.startOfDay(for: Date())
        let slotStart = calendar.date(bySettingHour: slotRange.start, minute: 0, second: 0, of: base)!
        let slotEnd = slotRange.end == 24
            ? calendar.date(bySettingHour: 23, minute: 59, second: 59, of: base)!
            : calendar.date(bySettingHour: slotRange.end, minute: 0, second: 0, of: base)!

        let dateFmt = DateFormatter()
        dateFmt.dateFormat = "yyyy-MM-dd"
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "HH:mm"

        // Check next 5 weeks for this weekday
        for weekOffset in 0..<5 {
            let todayWeekday = calendar.component(.weekday, from: today) - 1
            let daysToAdd = (dayIndex - todayWeekday + 7) % 7 + weekOffset * 7
            guard let targetDate = calendar.date(byAdding: .day, value: daysToAdd, to: today) else { continue }
            let dateStr = dateFmt.string(from: targetDate)

            let hasBooking = bookings.contains { booking in
                guard booking.bookingDate == dateStr,
                      booking.status == .confirmed || booking.status == .inProgress || booking.status == .pending,
                      booking.finishTime == nil else { return false }
                let bStart = timeFmt.date(from: booking.startTime) ?? Date()
                let bEnd = timeFmt.date(from: booking.endTime) ?? Date()
                return bStart < slotEnd && bEnd > slotStart
            }
            if hasBooking { return true }
        }
        return false
    }

    // MARK: - Notification Preferences Row

    @ViewBuilder
    private var notificationPreferencesRow: some View {
        let notifPrefs = NotificationPreferencesManager.shared

        VStack(spacing: 0) {
            // Main row — tap to expand/collapse
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showNotificationPrefs.toggle()
                }
            } label: {
                HStack(spacing: FSSpacing.md) {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.fsLabel)
                        .frame(width: 28, height: 28)

                    Text("התראות")
                        .font(.fsBody)
                        .foregroundStyle(Color.fsLabel)

                    Spacer()

                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .rotationEffect(.degrees(showNotificationPrefs ? 180 : 0))
                        .animation(.easeInOut(duration: 0.25), value: showNotificationPrefs)
                }
            }
            .buttonStyle(.plain)

            // Expandable toggles
            if showNotificationPrefs {
                VStack(spacing: 0) {
                    Divider()
                        .padding(.leading, 44)
                        .padding(.top, FSSpacing.sm)

                    notifToggleRow(
                        title: "הודעות",
                        icon: "message.fill",
                        isOn: Binding(
                            get: { notifPrefs.messagesEnabled },
                            set: { notifPrefs.messagesEnabled = $0 }
                        )
                    )

                    Divider()
                        .padding(.leading, 44)

                    notifToggleRow(
                        title: "תיאומים",
                        icon: "calendar.badge.clock",
                        isOn: Binding(
                            get: { notifPrefs.bookingsEnabled },
                            set: { notifPrefs.bookingsEnabled = $0 }
                        )
                    )

                    if currentUser?.role == .parent {
                        Divider()
                            .padding(.leading, 44)

                        premiumNotifToggleRow(
                            title: "בייביסיטר חדשה באזור",
                            icon: "person.badge.plus",
                            isOn: Binding(
                                get: { notifPrefs.newSitterInAreaEnabled },
                                set: { notifPrefs.newSitterInAreaEnabled = $0 }
                            )
                        )

                        Divider()
                            .padding(.leading, 44)

                        premiumNotifToggleRow(
                            title: "בייביסיטר זמין באזור",
                            icon: "bolt.fill",
                            isOn: Binding(
                                get: { notifPrefs.instantAvailabilityEnabled },
                                set: { notifPrefs.instantAvailabilityEnabled = $0 }
                            )
                        )
                    }

                    if currentUser?.role == .sitter {
                        Divider()
                            .padding(.leading, 44)

                        notifToggleRow(
                            title: "הורים מחפשים באזור",
                            icon: "megaphone.fill",
                            isOn: Binding(
                                get: { notifPrefs.jobListingsEnabled },
                                set: { notifPrefs.jobListingsEnabled = $0 }
                            )
                        )
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func notifToggleRow(title: String, icon: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: FSSpacing.md) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(Color.fsLabel)
                .frame(width: 28, height: 28)

            Text(title)
                .font(.fsBody)
                .foregroundStyle(Color.fsLabel)

            Spacer()

            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(Color.fsTint)
        }
        .padding(.vertical, FSSpacing.xs)
    }

    /// Premium-gated notification toggle: disabled with crown icon when not entitled.
    @ViewBuilder
    private func premiumNotifToggleRow(title: String, icon: String, isOn: Binding<Bool>) -> some View {
        if subscriptionManager.isEntitled {
            notifToggleRow(title: title, icon: icon, isOn: isOn)
        } else {
            Button {
                showPaywall = true
            } label: {
                HStack(spacing: FSSpacing.md) {
                    Image(systemName: icon)
                        .font(.system(size: 20))
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .frame(width: 28, height: 28)

                    Text(title)
                        .font(.fsBody)
                        .foregroundStyle(Color.fsTertiaryLabel)

                    Spacer()

                    Image(systemName: "crown.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.fsTint)
                }
                .padding(.vertical, FSSpacing.xs)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Subscription Row

    @ViewBuilder
    private var subscriptionRow: some View {
        if subscriptionManager.isEntitled {
            // Entitled — tappable row that opens detail sheet
            Button {
                showSubscriptionDetail = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: FSSpacing.xxs) {
                        if currentUser?.subscriptionCancelled == true {
                            Label("מנוי בוטל", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        } else {
                            Label("מנוי פעיל", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(Color.fsSuccess)
                        }

                        if let dateText = subscriptionExpirationText {
                            Text(dateText)
                                .font(.fsCaption)
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.left")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
            }
            .buttonStyle(.plain)
        } else if case .unknown = subscriptionManager.subscriptionState {
            ProgressView()
        } else {
            // Not entitled — show subscribe CTA
            Button {
                showPaywall = true
            } label: {
                Label("הירשם למנוי לפתיחת תכונות", systemImage: "crown")
                    .foregroundStyle(Color.fsTint)
            }
        }
    }

    /// Expiration/renewal text for the subscription row.
    private var subscriptionExpirationText: String? {
        let user = currentUser

        // Cancelled — show "active until"
        if user?.subscriptionCancelled == true {
            if let end = user?.parsedSubscriptionEndDate {
                return "פעיל עד \(end.formatted(date: .abbreviated, time: .omitted))"
            }
            if case .subscribed(_, let exp) = subscriptionManager.subscriptionState, let exp {
                return "פעיל עד \(exp.formatted(date: .abbreviated, time: .omitted))"
            }
            return nil
        }

        // Premium override — show "valid until"
        if subscriptionManager.premiumOverrideActive,
           let overrideDate = user?.parsedPremiumOverrideUntil {
            return "בתוקף עד \(overrideDate.formatted(date: .abbreviated, time: .omitted))"
        }

        // StoreKit expiration
        if case .subscribed(_, let expiration) = subscriptionManager.subscriptionState,
           let expiration {
            return "מתחדש ב-\(expiration.formatted(date: .abbreviated, time: .omitted))"
        }

        // DB subscription end date
        if let end = user?.parsedSubscriptionEndDate {
            return "מתחדש ב-\(end.formatted(date: .abbreviated, time: .omitted))"
        }

        return nil
    }
}


// MARK: - Preview

#Preview {
    let mockRepo = MockAuthRepository()
    let authViewModel = AuthViewModel(repository: mockRepo)
    let subscriptionManager = SubscriptionManager.shared

    let _ = authViewModel.setDebugState(.signedIn(PreviewData.mockSitter1))
    let _ = subscriptionManager.setDebugState(.subscribed(productID: "monthly", expirationDate: Date().addingTimeInterval(86400 * 30)))

    NavigationStack {
        ProfileView()
            .environment(authViewModel)
            .environment(subscriptionManager)
            .environment(AppearanceManager.shared)
            .environment(AppVersionManager.shared)
    }
}

#Preview("Not Subscribed") {
    let mockRepo = MockAuthRepository()
    let authViewModel = AuthViewModel(repository: mockRepo)
    let subscriptionManager = SubscriptionManager.shared

    let _ = authViewModel.setDebugState(.signedIn(PreviewData.mockSitter1))
    let _ = subscriptionManager.setDebugState(.notSubscribed)

    NavigationStack {
        ProfileView()
            .environment(authViewModel)
            .environment(subscriptionManager)
            .environment(AppearanceManager.shared)
            .environment(AppVersionManager.shared)
    }
}

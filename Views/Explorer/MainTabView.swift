// MainTabView.swift
// Findsiter
//
// The primary navigation container for authenticated users.
// Tab structure adapts based on the user's role (parent vs sitter).
//
// Includes SitterDashboard components to ensure compilation in Xcode.

import SwiftUI
import Observation

struct MainTabView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(BadgeManager.self) private var badgeManager
    @State private var selectedTab = 0
    @State private var showAuthPrompt = false
    @State private var didShowInitialPrompt = false
    /// When true, ChatsListView resets to active mode. Toggled each time user taps Messages tab.
    @State private var resetMessagesToActive = false

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }

    private var isGuest: Bool { authViewModel.isGuest }

    var body: some View {
        TabView(selection: guestGuardedTab) {
            // Tab 0: Home — always accessible
            NavigationStack {
                if currentUser?.role == .sitter {
                    SitterDashboardView()
                } else {
                    SitterExplorerView()
                }
            }
            .tabItem {
                Label("בית", systemImage: "house")
            }
            .tag(0)

            // Tab 1: Bookings — requires auth
            NavigationStack {
                if isGuest {
                    GuestPlaceholderView(
                        icon: "calendar.badge.clock",
                        message: "יש להתחבר כדי לצפות בתיאומים"
                    ) {
                        showAuthPrompt = true
                    }
                } else {
                    BookingsView()
                }
            }
            .tabItem {
                Label("תיאומים", systemImage: "calendar.badge.clock")
            }
            .badge(shouldShowBadge(count: badgeManager.bookingBadge) ? badgeManager.bookingBadge : 0)
            .tag(1)

            // Tab 2: Chats — requires auth
            NavigationStack {
                if isGuest {
                    GuestPlaceholderView(
                        icon: "message.badge",
                        message: "יש להתחבר כדי לצפות בהודעות"
                    ) {
                        showAuthPrompt = true
                    }
                } else {
                    ChatsListView(resetToActiveTrigger: $resetMessagesToActive)
                }
            }
            .tabItem {
                Label("הודעות", systemImage: "message")
            }
            .badge(shouldShowBadge(count: badgeManager.messageBadge) ? badgeManager.messageBadge : 0)
            .tag(2)

            // Tab 3: Notifications — requires auth
            NavigationStack {
                if isGuest {
                    GuestPlaceholderView(
                        icon: "bell.badge",
                        message: "יש להתחבר כדי לצפות בהתראות"
                    ) {
                        showAuthPrompt = true
                    }
                } else {
                    NotificationsView()
                }
            }
            .tabItem {
                Label("התראות", systemImage: "bell")
            }
            .badge(shouldShowBadge(count: badgeManager.notificationBadge) ? badgeManager.notificationBadge : 0)
            .tag(3)

            // Tab 4: Profile — requires auth
            NavigationStack {
                if isGuest {
                    GuestPlaceholderView(
                        icon: "person.crop.circle",
                        message: "יש להתחבר כדי לצפות בפרופיל"
                    ) {
                        showAuthPrompt = true
                    }
                } else {
                    ProfileView()
                }
            }
            .tabItem {
                Label("פרופיל", systemImage: "person.crop.circle")
            }
            .tag(4)
        }
        .tint(Color.fsTint)
        .background(
            TabBarRetapDetector(
                selectedTab: $selectedTab,
                onRetap: { tab in
                    if tab == 2 {
                        resetMessagesToActive = true
                    }
                }
            )
        )
        .sheet(isPresented: $showAuthPrompt) {
            AuthPromptSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: authViewModel.activeChatID) { _, newValue in
            if newValue != nil {
                selectedTab = 2 // Tab 2 is Messages
            }
        }
        .onChange(of: authViewModel.activeTab) { _, newValue in
            if let tab = newValue {
                selectedTab = tab
                authViewModel.activeTab = nil
            }
        }
        .onChange(of: authViewModel.activeBookingID) { _, id in
            if id != nil {
                selectedTab = 1
            }
        }
        .task {
            // After 5 seconds, prompt guest users to login for the first time
            if isGuest && !didShowInitialPrompt {
                try? await Task.sleep(nanoseconds: 5 * 1_000_000_000)
                if isGuest && !didShowInitialPrompt {
                    showAuthPrompt = true
                    didShowInitialPrompt = true
                }
            }
        }
    }

    /// Binding that intercepts tab selection for guests.
    /// Guests can freely switch tabs — but restricted tabs show a placeholder with a login prompt.
    private var guestGuardedTab: Binding<Int> {
        Binding(
            get: { selectedTab },
            set: { newTab in
                if newTab == 2 {
                    resetMessagesToActive = true
                }
                selectedTab = newTab
            }
        )
    }
    
    private func shouldShowBadge(count: Int) -> Bool {
        return count > 0 && !isGuest
    }
}

// MARK: - Guest Placeholder View

/// Shown in restricted tabs when the user is browsing as a guest.
struct GuestPlaceholderView: View {

    let icon: String
    let message: String
    let onLogin: () -> Void

    var body: some View {
        VStack(spacing: FSSpacing.lg) {
            Spacer()

            Image(systemName: icon)
                .font(.system(size: 56))
                .foregroundStyle(Color.fsTertiaryLabel)

            Text(message)
                .font(.fsHeadline)
                .foregroundStyle(Color.fsSecondaryLabel)
                .multilineTextAlignment(.center)

            Button {
                onLogin()
            } label: {
                Label("התחבר", systemImage: "person.crop.circle.badge.plus")
                    .font(.fsHeadline)
                    .padding(.horizontal, FSSpacing.xl)
                    .padding(.vertical, FSSpacing.actionButtonVPadding)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(Color.fsBackground)
    }
}

// MARK: - Sitter Dashboard ViewModel

@Observable
@MainActor
final class SitterDashboardViewModel {
    
    // MARK: - State
    
    private(set) var isLoading = false
    var errorMessage: String?
    
    var totalEarnings: Double = 0
    var completedBookingsCount: Int = 0
    var activeBookingsCount: Int = 0
    var upcomingBookings: [Booking] = []
    
    // MARK: - Dependencies
    
    private let bookingRepository: BookingRepositoryProtocol
    
    init(bookingRepository: BookingRepositoryProtocol = BookingRepository()) {
        self.bookingRepository = bookingRepository
    }
    
    // MARK: - Actions
    
    func loadDashboard(sitterID: String) async {
        isLoading = true
        errorMessage = nil
        
        do {
            // Load all bookings for this sitter
            let allBookings = try await bookingRepository.fetchBookings(userID: sitterID, userRole: .sitter)
            
            processStats(from: allBookings)

            // Filter for upcoming bookings (confirmed/pending, not yet finished, today or future)
            let calendar = Calendar.current
            let startOfToday = calendar.startOfDay(for: Date())

            let upcoming = allBookings.filter { booking in
                guard let bookingDate = booking.date else { return false }
                // Include confirmed or pending bookings
                return (booking.status == .confirmed || booking.status == .inProgress || booking.status == .pending)
                // Not yet finished
                && booking.finishTime == nil
                // Today or in the future
                && bookingDate >= startOfToday
            }
            .sorted {
                ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture)
            }

            upcomingBookings = Array(upcoming.prefix(5))
            
        } catch {
            print("[DashboardVM] Error: \(error)")
            errorMessage = "לא הצלחנו לטעון את הנתונים."
        }
        
        isLoading = false
    }
    
    private func processStats(from bookings: [Booking]) {
        let completed = bookings.filter { $0.finishTime != nil }
        completedBookingsCount = completed.count
        activeBookingsCount = bookings.filter { $0.status == .pending }.count
        totalEarnings = completed.reduce(0) { $0 + $1.totalPrice }
    }
}

// MARK: - Sitter Dashboard View

struct SitterDashboardView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(SubscriptionManager.self) private var subscriptionManager
    @State private var viewModel = SitterDashboardViewModel()
    @State private var instantAvailVM = InstantAvailabilityViewModel()
    @State private var selectedBooking: Booking?
    @State private var showPaywall = false
    @State private var showPublishSheet = false
    @State private var showBroadcastHistory = false
    @State private var activeBookingsThisMonth: Int = 0
    
    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: FSSpacing.lg) {
                // Header
                headerSection

                // Booking limit banner (free-tier sitters only)
                if !subscriptionManager.isEntitled {
                    BookingLimitBanner(
                        used: activeBookingsThisMonth,
                        limit: 3,
                        onUpgrade: { showPaywall = true }
                    )
                }

                // Instant availability publish button
                publishAvailabilityButton
                    .padding(.horizontal, FSSpacing.md)

                // Broadcast history link
                Button {
                    showBroadcastHistory = true
                } label: {
                    HStack(spacing: FSSpacing.sm) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 16))
                            .foregroundStyle(Color.fsSecondaryLabel)

                        Text("היסטוריית שידורים")
                            .font(.fsSubheadline)
                            .foregroundStyle(Color.fsSecondaryLabel)

                        Spacer()

                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.fsTertiaryLabel)
                    }
                    .padding(.horizontal, FSSpacing.md)
                }
                .buttonStyle(.plain)

                // Stats Grid
                statsGrid
                
                // Upcoming Bookings (Title + List)
                VStack(alignment: .leading, spacing: FSSpacing.md) {
                    Text("תיאומים קרובים")
                        .font(.fsTitle)
                        .foregroundStyle(Color.fsLabel)
                        .padding(.horizontal, FSSpacing.md)

                    if viewModel.upcomingBookings.isEmpty {
                        emptyBookingsState
                    } else {
                        LazyVStack(spacing: FSSpacing.sm) {
                            ForEach(viewModel.upcomingBookings) { booking in
                                BookingCard(
                                    booking: booking,
                                    userRole: .sitter
                                )
                                .onTapGesture {
                                    selectedBooking = booking
                                }
                            }
                        }
                        .padding(.horizontal, FSSpacing.md)
                    }
                }
            }
            .padding(.vertical, FSSpacing.lg)
        }
        .background(Color.fsGroupedBackground)
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(item: $selectedBooking) { booking in
            BookingDetailView(
                booking: booking,
                userRole: .sitter,
                onAction: { 
                    if let user = currentUser {
                        await viewModel.loadDashboard(sitterID: user.id)
                    }
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .sheet(isPresented: $showPublishSheet) {
            PublishAvailabilitySheet(viewModel: instantAvailVM)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showBroadcastHistory) {
            SitterBroadcastHistoryView(viewModel: instantAvailVM)
        }
        .task {
            if let user = currentUser {
                await viewModel.loadDashboard(sitterID: user.id)
                await instantAvailVM.loadCurrentBroadcast(sitterID: user.id)
                if !subscriptionManager.isEntitled {
                    activeBookingsThisMonth = (try? await BookingRepository().countActiveBookingsThisMonth(sitterID: user.id)) ?? 0
                }
            }
        }
        .refreshable {
            if let user = currentUser {
                await viewModel.loadDashboard(sitterID: user.id)
                await instantAvailVM.loadCurrentBroadcast(sitterID: user.id)
                if !subscriptionManager.isEntitled {
                    activeBookingsThisMonth = (try? await BookingRepository().countActiveBookingsThisMonth(sitterID: user.id)) ?? 0
                }
            }
        }
    }
    
    // MARK: - Components
    
    private var headerSection: some View {
        HStack(spacing: FSSpacing.md) {
            // Avatar
            if let url = currentUser?.profileImageURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "person.circle.fill")
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
                .frame(width: 60, height: 60)
                .clipShape(Circle())
            } else {
                Image(systemName: "person.circle.fill")
                    .resizable()
                    .foregroundStyle(Color.fsTertiaryLabel)
                    .frame(width: 60, height: 60)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text("שלום, \(currentUser?.name ?? "אורח")")
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)
                
                Text("הנה סיכום הפעילות שלך")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
            }
            
            Spacer()
        }
        .padding(.horizontal, FSSpacing.md)
    }
    
    private var statsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: FSSpacing.md) {
            StatsCard(
                title: "הכנסות",
                value: "₪\(Int(viewModel.totalEarnings))", // formatting needed
                icon: "sheqelsign.circle.fill",
                color: Color.fsSuccess
            )
            
            StatsCard(
                title: "תיאומים שהושלמו",
                value: "\(viewModel.completedBookingsCount)",
                icon: "checkmark.circle.fill",
                color: Color.fsTint
            )
            
            StatsCard(
                title: "בקשות פעילות",
                value: "\(viewModel.activeBookingsCount)",
                icon: "clock.fill",
                color: Color.fsWarning
            )
            
            StatsCard(
                title: "דירוג (בקרוב)",
                value: "★ 5.0", // mock for now
                icon: "star.fill",
                color: Color.orange
            )
        }
        .padding(.horizontal, FSSpacing.md)
    }
    
    @ViewBuilder
    private var publishAvailabilityButton: some View {
        Button {
            if subscriptionManager.isEntitled {
                showPublishSheet = true
            } else {
                showPaywall = true
            }
        } label: {
            HStack(spacing: FSSpacing.sm) {
                Image(systemName: instantAvailVM.isBroadcasting
                      ? "antenna.radiowaves.left.and.right"
                      : "bolt.fill")
                    .font(.title2)
                    .foregroundStyle(instantAvailVM.isBroadcasting ? Color.fsSuccess : Color.white)
                    .symbolEffect(.pulse, isActive: instantAvailVM.isBroadcasting)

                VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                    if instantAvailVM.isBroadcasting {
                        Text("הזמינות שלך משודרת")
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsLabel)
                        if let minutes = instantAvailVM.currentBroadcast?.remainingMinutes {
                            Text("נותרו \(minutes) דקות")
                                .font(.fsCaption)
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                    } else {
                        Text("פרסם זמינות מיידית")
                            .font(.fsHeadline)
                            .foregroundStyle(.white)
                        Text("הורים בסביבה יקבלו התראה")
                            .font(.fsCaption)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }

                Spacer()

                if !subscriptionManager.isEntitled {
                    Image(systemName: "crown.fill")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.9))
                }

                Image(systemName: "chevron.left")
                    .font(.fsSubheadline)
                    .foregroundStyle(instantAvailVM.isBroadcasting ? Color.fsTertiaryLabel : .white.opacity(0.6))
            }
            .padding(FSSpacing.md)
            .background(
                RoundedRectangle(cornerRadius: FSRadius.md)
                    .fill(instantAvailVM.isBroadcasting
                          ? Color.fsSuccess.opacity(0.12)
                          : Color.fsTint)
            )
            .overlay(
                RoundedRectangle(cornerRadius: FSRadius.md)
                    .strokeBorder(instantAvailVM.isBroadcasting ? Color.fsSuccess.opacity(0.3) : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var emptyBookingsState: some View {
        VStack(spacing: FSSpacing.sm) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 40))
                .foregroundStyle(Color.fsTertiaryLabel)
            
            Text("אין תיאומים קרובים")
                .font(.fsHeadline)
                .foregroundStyle(Color.fsSecondaryLabel)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, FSSpacing.xl)
        .background(Color.fsSecondaryBackground)
        .cornerRadius(FSRadius.md)
        .padding(.horizontal, FSSpacing.md)
    }
}

// MARK: - Stats Card Component

struct StatsCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            HStack {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(color)
                Spacer()
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.fsLargeTitle) 
                    .fontWeight(.bold)
                    .foregroundStyle(Color.fsLabel)
                
                Text(title)
                    .font(.fsCaption)
                    .foregroundStyle(Color.fsSecondaryLabel)
            }
        }
        .padding(FSSpacing.md)
        .background(Color.fsSecondaryBackground)
        .cornerRadius(FSRadius.md)
        .fsShadow(.subtle)
    }
}

// MARK: - Tab Bar Re-Tap Detector

/// Hooks into UITabBarController's delegate to detect when the user
/// taps an already-selected tab (re-tap). SwiftUI's TabView binding
/// doesn't fire on re-taps, so this bridges UIKit for that detection.
private struct TabBarRetapDetector: UIViewControllerRepresentable {
    @Binding var selectedTab: Int
    let onRetap: (Int) -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()
        vc.view.isHidden = true
        vc.view.frame = .zero
        return vc
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        DispatchQueue.main.async {
            guard let tabBarController = uiViewController.tabBarController else { return }
            // Only set delegate if we haven't already
            if tabBarController.delegate !== context.coordinator {
                context.coordinator.previousDelegate = tabBarController.delegate
                tabBarController.delegate = context.coordinator
            }
            context.coordinator.selectedTab = selectedTab
            context.coordinator.onRetap = onRetap
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    class Coordinator: NSObject, UITabBarControllerDelegate {
        var selectedTab: Int = 0
        var onRetap: ((Int) -> Void)?
        weak var previousDelegate: UITabBarControllerDelegate?

        func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
            let index = tabBarController.viewControllers?.firstIndex(of: viewController) ?? -1
            if index == selectedTab {
                onRetap?(index)
            }
            return previousDelegate?.tabBarController?(tabBarController, shouldSelect: viewController) ?? true
        }
    }
}

#Preview {
    NavigationStack {
        SitterDashboardView()
            .environment(AuthViewModel())
    }
}

// SitterExplorerView.swift
// Findsiter
//
// The main screen: toggle between a Map view
// and a filterable card-grid List view of babysitters.

import SwiftUI
import MapKit
import UIKit

struct SitterExplorerView: View {

    @Environment(LocationManager.self) private var locationManager
    @Environment(AuthViewModel.self) private var authViewModel
    @State private var viewModel: ExplorerViewModel
    @State private var showAuthPrompt = false
    @State private var showFilterSheet = false
    @State private var favoriteSitterIDs: Set<String> = []
    @State private var pendingCenterOnLocation = false
    @State private var hasAutocentered = false

    // Parent FAB state
    @Environment(SubscriptionManager.self) private var subscriptionManager
    @State private var showFABMenu = false
    @State private var showParentRequestSheet = false
    @State private var showRequestHistory = false
    @State private var showAvailableSitters = false
    @State private var showParentPaywall = false
    @State private var parentRequestVM = ParentRequestViewModel()

    private var isGuest: Bool { authViewModel.isGuest }

    /// Whether to show the parent FAB (only for signed-in parents, not guests)
    private var showParentFAB: Bool {
        if case .signedIn(let user) = authViewModel.state {
            return user.role == .parent
        }
        return false
    }

    init(viewModel: ExplorerViewModel = ExplorerViewModel()) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Active content layer
            switch viewModel.displayMode {
            case .map:
                mapContent
            case .list:
                listContent
            }

            // Custom Floating Search Bar + Active Filter Chips (same in map and list)
            VStack(spacing: FSSpacing.xs) {
                searchFloatingBar
                activeFilterChips
            }
            .padding(.top, FSSpacing.sm)
            .zIndex(10) // Ensure floating bar is always tappable above list content
            .allowsHitTesting(true) // Keep filter/search tappable in list view

            // Floating Controls Overlay
            VStack {
                Spacer() // Push to bottom

                HStack(alignment: .bottom) {
                    VStack(spacing: FSSpacing.md) {
                        displayModeButton

                        if viewModel.displayMode == .map {
                            locationButton
                        }
                    }

                    Spacer()

                    // Parent FAB — right side
                    if showParentFAB {
                        parentFABCluster
                    }
                }
                .padding(.horizontal, FSSpacing.lg)
                // Adjust padding if cards are visible
                .padding(.bottom, (viewModel.displayMode == .map && !viewModel.mappableSitters.isEmpty) ? 140 : FSSpacing.lg)
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: viewModel.mappableSitters.isEmpty)
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: viewModel.displayMode)
            }
        }
        .navigationTitle("")
        .toolbar(.hidden, for: .navigationBar) // Hide standard nav bar for clean map look
        .sheet(isPresented: $showFilterSheet) {
            FilterDrawer(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $viewModel.selectedSitter) { (sitter: AppUser) in
            SitterDetailSheet(
                sitter: sitter,
                onSitterBlocked: { blockedID in
                    viewModel.addBlockedUser(blockedID)
                }
            )
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(24)
                .presentationBackground {
                    Color(.systemBackground)
                }
        }
        .sheet(isPresented: $showAuthPrompt) {
            AuthPromptSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        // Parent FAB sheets
        .sheet(isPresented: $showParentRequestSheet) {
            PublishParentRequestSheet(viewModel: parentRequestVM)
        }
        .sheet(isPresented: $showRequestHistory) {
            ParentRequestHistoryView(viewModel: parentRequestVM)
        }
        .sheet(isPresented: $showAvailableSitters) {
            NearbyAvailableSittersView()
        }
        .sheet(isPresented: $showParentPaywall) {
            PaywallView()
        }
        .alert("שגיאה בטעינת בייביסיטרים", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("נסה שוב") {
                viewModel.errorMessage = nil
                Task { await viewModel.loadSitters() }
            }
            Button("אישור", role: .cancel) {
                viewModel.errorMessage = nil
            }
        } message: {
            viewModel.errorMessage.map { Text($0) }
        }
        .task {
            locationManager.isExplicitlyRequested = true
            locationManager.requestPermission()
            locationManager.startUpdating()
            viewModel.userLocation = locationManager.currentLocation
            await viewModel.loadSitters()

            // Load favorite sitter IDs and blocked user IDs for the current parent
            if case .signedIn(let user) = authViewModel.state, user.role == .parent {
                do {
                    let repo = FavoriteRepository()
                    let favs = try await repo.fetchFavorites(parentID: user.id)
                    favoriteSitterIDs = Set(favs.map(\.sitterID))
                } catch {
                    print("[SitterExplorer] Error loading favorites: \(error)")
                }
                await viewModel.loadBlockedUsers()
            }

            // Auto-center on user location after a short delay
            if !hasAutocentered {
                if let coord = locationManager.currentLocation {
                    hasAutocentered = true
                    try? await Task.sleep(for: .seconds(1.5))
                    withAnimation(.spring(duration: 0.6)) {
                        viewModel.centerOnUser(coord)
                    }
                } else {
                    pendingCenterOnLocation = true
                }
            }
        }
        .onChange(of: locationManager.currentLocation?.latitude) { _, _ in
            viewModel.userLocation = locationManager.currentLocation
            if pendingCenterOnLocation, let coord = locationManager.currentLocation {
                pendingCenterOnLocation = false
                if !hasAutocentered {
                    hasAutocentered = true
                    // Auto-center with a small delay for smooth UX
                    Task {
                        try? await Task.sleep(for: .seconds(1))
                        withAnimation(.spring(duration: 0.6)) {
                            viewModel.centerOnUser(coord)
                        }
                    }
                } else {
                    withAnimation(.spring()) {
                        viewModel.centerOnUser(coord)
                    }
                }
            }
        }
        .onChange(of: viewModel.filterDistance) { _, newDistance in
            // When distance filter changes, adjust map zoom to match
            if let dist = newDistance, let coord = locationManager.currentLocation {
                withAnimation(.spring(duration: 0.5)) {
                    viewModel.centerOnUser(coord, radiusKM: dist)
                }
            }
        }
    }

    // MARK: - Favorite Toggle

    private func toggleFavorite(sitterID: String) {
        guard case .signedIn(let user) = authViewModel.state, user.role == .parent else { return }

        let isFav = favoriteSitterIDs.contains(sitterID)
        let repo = FavoriteRepository()

        // Optimistic update (heart state + likes count)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
            if isFav {
                favoriteSitterIDs.remove(sitterID)
                viewModel.updateLikesCount(sitterID: sitterID, delta: -1)
            } else {
                favoriteSitterIDs.insert(sitterID)
                viewModel.updateLikesCount(sitterID: sitterID, delta: +1)
            }
        }

        Task {
            do {
                if isFav {
                    try await repo.removeFavorite(parentID: user.id, sitterID: sitterID)
                } else {
                    _ = try await repo.addFavorite(parentID: user.id, sitterID: sitterID)
                }
            } catch {
                // Revert on failure (heart state + likes count)
                withAnimation {
                    if isFav {
                        favoriteSitterIDs.insert(sitterID)
                        viewModel.updateLikesCount(sitterID: sitterID, delta: +1)
                    } else {
                        favoriteSitterIDs.remove(sitterID)
                        viewModel.updateLikesCount(sitterID: sitterID, delta: -1)
                    }
                }
                print("[SitterExplorer] Error toggling favorite: \(error)")
            }
        }
    }

    /// Handles sitter selection — shows detail sheet for authenticated users,
    /// or auth prompt for guests.
    private func selectSitter(_ sitter: AppUser) {
        if isGuest {
            showAuthPrompt = true
        } else {
            viewModel.selectedSitter = sitter
        }
    }

    // MARK: - Map Content

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    @ViewBuilder
    private var mapContent: some View {
        Map(position: $viewModel.cameraPosition) {
            UserAnnotation()

            ForEach(viewModel.mapDisplayItems, id: \.id) { item in
                Annotation(
                    item.isCluster ? "\(item.count) בייביסיטריות" : item.sitters.first!.name,
                    coordinate: item.coordinate
                ) {
                    if item.isCluster {
                        MapClusterPin(count: item.count)
                            .onTapGesture {
                                withAnimation(.spring()) {
                                    viewModel.cameraPosition = .region(
                                        MKCoordinateRegion(
                                            center: item.coordinate,
                                            latitudinalMeters: 8_000,
                                            longitudinalMeters: 8_000
                                        )
                                    )
                                }
                            }
                    } else if let sitter = item.sitters.first {
                        SitterMapPin(
                            sitter: sitter,
                            availability: viewModel.sitterAvailability[sitter.id],
                            isInstantlyAvailable: viewModel.instantAvailableSitterIDs.contains(sitter.id)
                        )
                        .scaleEffect(viewModel.selectedSitter?.id == sitter.id ? 1.2 : 1.0)
                        .onTapGesture {
                            HapticManager.shared.impact(.medium)
                            withAnimation(.spring()) {
                                selectSitter(sitter)
                                if !isGuest {
                                    viewModel.centerOnUser(item.coordinate)
                                }
                            }
                        }
                    }
                }
            }
        }
        .onMapCameraChange(frequency: .continuous) { context in
            viewModel.visibleRegion = context.region
            if viewModel.clusterRegion == nil {
                viewModel.clusterRegion = context.region
            }
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            viewModel.clusterRegion = context.region
        }
        .mapStyle(.standard(elevation: .realistic))
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .safeAreaInset(edge: .top) {
            Color.clear.frame(height: viewModel.hasActiveFilters ? 95 : 60) // Space for floating search bar + chips
        }
        .ignoresSafeArea(edges: .bottom)
        .simultaneousGesture(TapGesture().onEnded { hideKeyboard() })
        
        // Horizontal Card List Overlay
        VStack {
            Spacer()
            if !viewModel.mappableSitters.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(viewModel.mappableSitters) { sitter in
                            Button {
                                HapticManager.shared.impact(.medium)
                                withAnimation {
                                    selectSitter(sitter)
                                    if !isGuest, let coord = viewModel.coordinate(for: sitter) {
                                        viewModel.centerOnUser(coord)
                                    }
                                }
                            } label: {
                                SitterMapCardView(
                                    sitter: sitter,
                                    distanceText: viewModel.distanceString(from: locationManager.currentLocation, to: sitter)
                                )
                            }
                            .buttonStyle(.plain)
                            .contentShape(Rectangle())
                            .scaleEffect(viewModel.selectedSitter?.id == sitter.id ? 1.05 : 1.0)
                            .shadow(color: viewModel.selectedSitter?.id == sitter.id ? Color.fsTint.opacity(0.3) : Color.clear, radius: 8)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20) // Lift above tab bar slightly
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    // MARK: - List Content (Apple HIG)

    @ViewBuilder
    private var listContent: some View {
        Group {
            if viewModel.isLoading && viewModel.sitters.isEmpty {
                ProgressView("טוען בייביסיטריות...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.filteredSitters.isEmpty {
                ContentUnavailableView(
                    "לא נמצאו בייביסיטריות",
                    systemImage: "person.slash",
                    description: Text("נסה לשנות את החיפוש או הסינון.")
                )
            } else {
                List {
                    // Sort picker row — transparent background to blend with grouped style
                    Section {
                        sortPicker
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)

                    // Sitter rows
                    Section {
                        ForEach(viewModel.filteredSitters) { sitter in
                            Button {
                                HapticManager.shared.impact(.medium)
                                selectSitter(sitter)
                            } label: {
                                SitterListRow(
                                    sitter: sitter,
                                    distanceText: viewModel.distanceString(from: locationManager.currentLocation, to: sitter),
                                    isFavorited: favoriteSitterIDs.contains(sitter.id),
                                    isInstantlyAvailable: viewModel.instantAvailableSitterIDs.contains(sitter.id),
                                    onFavoriteToggle: isGuest ? nil : { toggleFavorite(sitterID: sitter.id) }
                                )
                            }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                        }
                    } header: {
                        Text("\(viewModel.filteredSitters.count) בייביסיטריות")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(Color.fsGroupedBackground)
                .safeAreaInset(edge: .top) {
                    Color.clear.frame(height: viewModel.hasActiveFilters ? 95 : 60) // Space for floating search bar + chips
                }
                .scrollDismissesKeyboard(.immediately)
            }
        }
        .background(Color.fsGroupedBackground)
        .simultaneousGesture(TapGesture().onEnded { hideKeyboard() })
    }

    // MARK: - Sort Picker

    @ViewBuilder
    private var sortPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: FSSpacing.xs) {
                ForEach(ExplorerViewModel.SortOption.allCases) { option in
                    Button {
                        HapticManager.shared.selection()
                        withAnimation(.spring(duration: 0.25)) {
                            viewModel.sortOption = option
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: option.systemImage)
                                .font(.system(size: 11))
                            Text(option.displayName)
                                .font(.system(size: 13, weight: .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            viewModel.sortOption == option ? Color.fsTint : Color.fsSecondaryFill,
                            in: Capsule()
                        )
                        .foregroundStyle(viewModel.sortOption == option ? .white : Color.fsLabel)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private let searchBarCornerRadius: CGFloat = 22

    @ViewBuilder
    private var searchFloatingBar: some View {
        HStack(spacing: FSSpacing.md) {
            // Search field container
            HStack(spacing: FSSpacing.xs) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.fsSecondaryLabel)
                
                TextField("חיפוש לפי שם, עיר...", text: $viewModel.searchText)
                    .textFieldStyle(.plain)
                    .font(.fsBody)
                
                if !viewModel.searchText.isEmpty {
                    Button {
                        viewModel.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.fsTertiaryLabel)
                    }
                }
            }
            .padding(.horizontal, FSSpacing.md)
            .padding(.vertical, 12)
            .modifier(GlassSearchBarModifier(cornerRadius: searchBarCornerRadius))
            
            // Filter Button
            Button {
                HapticManager.shared.impact(.light)
                showFilterSheet = true
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(viewModel.hasActiveFilters ? Color.fsTint : Color.fsLabel)
                    .frame(width: 48, height: 48)
                    .modifier(GlassSearchBarModifier(cornerRadius: 24))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, FSSpacing.lg)
    }

    // MARK: - Active Filter Chips

    @ViewBuilder
    private var activeFilterChips: some View {
        let chips = viewModel.activeFilterDescriptions
        if !chips.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: FSSpacing.xs) {
                    ForEach(chips, id: \.id) { chip in
                        HStack(spacing: 4) {
                            Text(chip.label)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color.fsLabel)

                            Button {
                                HapticManager.shared.impact(.light)
                                withAnimation(.spring(duration: 0.3)) {
                                    viewModel.removeFilter(chip.id)
                                }
                                // Re-center map if distance filter was removed
                                if chip.id == "distance", let coord = locationManager.currentLocation {
                                    withAnimation(.spring()) {
                                        viewModel.centerOnUser(coord)
                                    }
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Color.fsSecondaryLabel)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .modifier(GlassCapsuleModifier())
                    }

                    // Clear all button
                    if chips.count > 1 {
                        Button {
                            HapticManager.shared.impact(.light)
                            withAnimation(.spring(duration: 0.3)) {
                                viewModel.resetFilters()
                            }
                        } label: {
                            Text("נקה הכל")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.fsTint)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                        .modifier(GlassCapsuleModifier())
                    }
                }
                .padding(.horizontal, FSSpacing.lg)
            }
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    /// Floating control button: Liquid Glass effect (iOS 26+) or Material fallback, 52pt hit target (Apple HIG).
    @ViewBuilder
    private func floatingControlButton(label: () -> some View) -> some View {
        let content = label()
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(Color.fsLabel)
            .frame(minWidth: 52, minHeight: 52)
            .contentShape(Circle())

        if #available(iOS 26.0, *) {
            content
                .glassEffect(.clear, in: .circle)
                .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 4)
        } else {
            content
                .background(.regularMaterial, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(.white.opacity(0.25), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 4)
        }
    }

    @ViewBuilder
    private var displayModeButton: some View {
        Button {
            HapticManager.shared.impact(.medium)
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                viewModel.displayMode = viewModel.displayMode == .map ? .list : .map
            }
        } label: {
            floatingControlButton {
                Image(systemName: viewModel.displayMode == .map ? ExplorerViewModel.DisplayMode.list.systemImage : ExplorerViewModel.DisplayMode.map.systemImage)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(viewModel.displayMode == .map ? "תצוגת רשימה" : "תצוגת מפה")
    }

    @ViewBuilder
    private var locationButton: some View {
        Button {
            HapticManager.shared.impact(.light)
            locationManager.requestPermission()
            locationManager.startUpdating()
            if let coord = locationManager.currentLocation {
                withAnimation(.spring()) {
                    viewModel.centerOnUser(coord)
                }
            } else {
                pendingCenterOnLocation = true
            }
        } label: {
            floatingControlButton {
                Image(systemName: "location.fill")
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("מרכז על המיקום שלי")
    }

    // MARK: - Parent FAB Cluster

    @ViewBuilder
    private var parentFABCluster: some View {
        VStack(spacing: FSSpacing.sm) {
            // Expandable menu items
            if showFABMenu {
                VStack(spacing: FSSpacing.sm) {
                    // Available sitters
                    Button {
                        HapticManager.shared.impact(.light)
                        showFABMenu = false
                        if subscriptionManager.isEntitled {
                            showAvailableSitters = true
                        } else {
                            showParentPaywall = true
                        }
                    } label: {
                        fabMenuItem(
                            icon: "bolt.fill",
                            label: "זמינים עכשיו",
                            showCrown: !subscriptionManager.isEntitled
                        )
                    }
                    .buttonStyle(.plain)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.5).combined(with: .opacity),
                        removal: .scale(scale: 0.5).combined(with: .opacity)
                    ))

                    // History
                    Button {
                        HapticManager.shared.impact(.light)
                        showFABMenu = false
                        if subscriptionManager.isEntitled {
                            showRequestHistory = true
                        } else {
                            showParentPaywall = true
                        }
                    } label: {
                        fabMenuItem(
                            icon: "clock.arrow.circlepath",
                            label: "ההיסטוריה שלי",
                            showCrown: !subscriptionManager.isEntitled
                        )
                    }
                    .buttonStyle(.plain)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.5).combined(with: .opacity),
                        removal: .scale(scale: 0.5).combined(with: .opacity)
                    ))

                    // New request
                    Button {
                        HapticManager.shared.impact(.light)
                        showFABMenu = false
                        if subscriptionManager.isEntitled {
                            showParentRequestSheet = true
                        } else {
                            showParentPaywall = true
                        }
                    } label: {
                        fabMenuItem(
                            icon: "megaphone.fill",
                            label: "בקשה חדשה",
                            showCrown: !subscriptionManager.isEntitled
                        )
                    }
                    .buttonStyle(.plain)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.5).combined(with: .opacity),
                        removal: .scale(scale: 0.5).combined(with: .opacity)
                    ))
                }
            }

            // Main FAB button
            Button {
                HapticManager.shared.impact(.medium)
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                    showFABMenu.toggle()
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.fsTint)
                        .frame(width: 56, height: 56)
                        .shadow(color: Color.fsTint.opacity(0.35), radius: 12, x: 0, y: 6)

                    Image(systemName: showFABMenu ? "xmark" : "plus")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .rotationEffect(.degrees(showFABMenu ? 90 : 0))
                        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: showFABMenu)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showFABMenu ? "סגור תפריט" : "פתח תפריט פעולות")
        }
    }

    @ViewBuilder
    private func fabMenuItem(icon: String, label: String, showCrown: Bool = false) -> some View {
        HStack(spacing: FSSpacing.xs) {
            if showCrown {
                Image(systemName: "crown.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.fsTint)
            }

            Text(label)
                .font(.fsCaption.weight(.semibold))
                .foregroundStyle(Color.fsLabel)

            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.fsTint)
        }
        .padding(.horizontal, FSSpacing.sm)
        .padding(.vertical, FSSpacing.xs)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(.white.opacity(0.25), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.1), radius: 6, x: 0, y: 3)
    }
}

// MARK: - Glass Search Bar (iOS 26+ Liquid Glass / Material fallback)

private struct GlassSearchBarModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.clear, in: .rect(cornerRadius: cornerRadius))
                .fsShadow(.subtle)
        } else {
            content
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(.white.opacity(0.25), lineWidth: 0.5)
                )
                .fsShadow(.subtle)
        }
    }
}

private struct GlassCapsuleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.clear, in: .capsule)
                .fsShadow(.subtle)
        } else {
            content
                .background(.regularMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(.white.opacity(0.25), lineWidth: 0.5)
                )
                .fsShadow(.subtle)
        }
    }
}

// MARK: - Sitter List Row (Apple HIG)

struct SitterListRow: View {
    let sitter: AppUser
    var distanceText: String? = nil
    var isFavorited: Bool = false
    var isInstantlyAvailable: Bool = false
    var onFavoriteToggle: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme

    private var cityAndDistance: String? {
        let city = sitter.cityDisplayName ?? ""
        if let d = distanceText, !d.isEmpty {
            return city.isEmpty ? "(\(d))" : "\(city) (\(d))"
        }
        return city.isEmpty ? nil : city
    }

    var body: some View {
        HStack(spacing: 14) {
            // Avatar with floating rating badge
            ZStack(alignment: .bottom) {
                ZStack(alignment: .bottomTrailing) {
                    if let url = sitter.profileImageURL {
                        AsyncImage(url: url) { image in
                            image
                                .resizable()
                                .scaledToFill()
                        } placeholder: {
                            AvatarPlaceholder(size: 56)
                        }
                        .frame(width: 56, height: 56)
                        .clipShape(Circle())
                    } else {
                        AvatarPlaceholder(size: 56)
                    }

                    if sitter.idVerified == true {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.fsVerified)
                            .background(Color.fsBackground, in: Circle())
                            .offset(x: 2, y: 2)
                    }
                }

                // Floating rating badge
                if let rating = sitter.rating, rating > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.orange)
                        Text(String(format: "%.1f", rating))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.fsLabel)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.fsSeparator, lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.08), radius: 2, x: 0, y: 1)
                    .offset(y: 8)
                }
            }
            .padding(.bottom, (sitter.rating ?? 0) > 0 ? 4 : 0)

            // Info
            VStack(alignment: .leading, spacing: 4) {
                Text(sitter.name)
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)
                    .lineLimit(1)

                if let cityLine = cityAndDistance, !cityLine.isEmpty {
                    Label(cityLine, systemImage: "mappin.and.ellipse")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .lineLimit(1)
                }

                if let exp = sitter.experienceDisplay {
                    Text(exp)
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .lineLimit(1)
                }

                if isInstantlyAvailable {
                    Text("זמינה עכשיו")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.fsSuccess, in: Capsule())
                }
            }

            Spacer()

            // Trailing: Price + availability + heart
            VStack(alignment: .trailing, spacing: 6) {
                // Heart with likes count
                if let onFavoriteToggle {
                    Button {
                        HapticManager.shared.impact(.medium)
                        onFavoriteToggle()
                    } label: {
                        ZStack {
                            Image(systemName: isFavorited ? "heart.fill" : "heart")
                                .font(.system(size: 22))
                                .foregroundStyle(isFavorited ? Color.fsDestructive : Color.fsSecondaryLabel)

                            // Likes count inside heart
                            if let likes = sitter.likes, likes > 0 {
                                Text("\(likes)")
                                    .font(.system(size: likes >= 10 ? 8 : 9, weight: .bold))
                                    .foregroundStyle(isFavorited ? .white : Color.fsLabel)
                                    .shadow(color: isFavorited ? .black.opacity(0.4) : .clear, radius: 1, x: 0, y: 0)
                            }
                        }
                        .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                }

                if let price = sitter.priceRangeDisplay {
                    Text(price)
                        .font(.fsHeadline)
                        .foregroundStyle(
                            colorScheme == .light
                                ? Color(red: 49/255, green: 47/255, blue: 55/255)
                                : Color.fsTint
                        )
                }

                if sitter.immediateAvailabilityText != nil {
                    Text("זמינה")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.fsSuccess, in: Capsule())
                }
            }

            Image(systemName: "chevron.left")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.fsTertiaryLabel)
        }
    }
}


// MARK: - Map Cluster Pin (circle with count when zoomed out)

struct MapClusterPin: View {
    let count: Int

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.fsTint.opacity(0.9))
                .frame(width: 44, height: 44)
                .overlay(
                    Circle()
                        .stroke(Color.white, lineWidth: 3)
                )
                .fsShadow(.card)
            Text(count > 99 ? "99+" : "\(count)")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
        }
        .offset(y: -22)
    }
}

// MARK: - Sitter Map Pin (Roshaket Style)

struct SitterMapPin: View {
    let sitter: AppUser
    let availability: JobListing?
    var isInstantlyAvailable: Bool = false

    private var hasRating: Bool { (sitter.rating ?? 0) > 0 }
    private var firstName: String { sitter.name.components(separatedBy: " ").first ?? sitter.name }

    var body: some View {
        VStack(spacing: 0) {
            // Name callout bubble
            nameBubble
                .padding(.bottom, 3)

            if isInstantlyAvailable {
                Text("זמינה עכשיו")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.fsSuccess, in: Capsule())
                    .padding(.bottom, 4)
            } else if let listing = availability {
                AvailabilityBubble(listing: listing)
                    .padding(.bottom, 4)
            }

            ZStack(alignment: .bottom) {
                ZStack {
                    Circle()
                        .fill(Color.fsTertiaryFill)
                        .frame(width: 44, height: 44)
                        .fsShadow(.card)

                    if let url = sitter.profileImageURL {
                        AsyncImage(url: url) { image in
                            image
                                .resizable()
                                .scaledToFill()
                        } placeholder: {
                            PinPlaceholderView()
                        }
                        .frame(width: 38, height: 38)
                        .clipShape(Circle())
                    } else {
                        PinPlaceholderView()
                            .frame(width: 38, height: 38)
                            .clipShape(Circle())
                    }
                }

                // Floating rating badge — centered at bottom of circle
                if let rating = sitter.rating, rating > 0 {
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
                    .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(Color.fsSeparator, lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.12), radius: 3, x: 0, y: 1)
                    .offset(y: 9)
                }
            }
            // Extra padding lets the badge sit between the circle and the triangle
            .padding(.bottom, hasRating ? 8 : 0)

            Triangle()
                .fill(Color.fsTertiaryFill)
                .frame(width: 12, height: 8)
        }
        .offset(y: -26)
    }

    private var nameBubble: some View {
        VStack(spacing: 0) {
            Text(firstName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.fsLabel)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.fsBackground)
                        .shadow(color: .black.opacity(0.18), radius: 4, x: 0, y: 2)
                )
            // Small pointer arrow pointing down
            Triangle()
                .fill(Color.fsBackground)
                .frame(width: 8, height: 5)
                .shadow(color: .black.opacity(0.1), radius: 2, x: 0, y: 1)
        }
    }
}

private struct PinPlaceholderView: View {
    var body: some View {
        AvatarPlaceholder(size: 32)
    }
}

private struct AvailabilityBubble: View {
    let listing: JobListing

    var body: some View {
        VStack(spacing: -1) {
            Text("זמינה עכשיו")
                .font(.fsCaption)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.fsTint)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 8))

            Triangle()
                .fill(Color.fsTint)
                .frame(width: 8, height: 6)
        }
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.closeSubpath()
        }
    }
}

struct SitterDetailSheet: View {
    let sitter: AppUser
    var onSitterBlocked: ((String) -> Void)? = nil

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var bookings: [Booking] = []
    @State private var showBookingSheet = false
    @State private var isOpeningChat = false
    @State private var showProfileImage = false
    @State private var isFavorited = false
    @State private var isFavoriteLoading = false
    @State private var favoriteErrorMessage: String?
    @State private var localLikes: Int = 0
    @State private var showReportSheet = false
    @State private var showBlockConfirmation = false
    @State private var reportAlertMessage: String?
    @State private var showReportAlert = false
    @State private var reviews: [Review] = []
    @State private var showCompactHeader = false

    /// Effective rating: sitter model value, or computed average from fetched reviews.
    private var effectiveRating: Double? {
        if let r = sitter.rating, r > 0 { return r }
        guard !reviews.isEmpty else { return nil }
        let avg = Double(reviews.map(\.rating).reduce(0, +)) / Double(reviews.count)
        return avg > 0 ? avg : nil
    }

    private var effectiveReviewCount: Int {
        if let c = sitter.reviewCount, c > 0 { return c }
        return reviews.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: FSSpacing.lg) {

                // Avatar (larger) with floating rating badge
                ZStack(alignment: .bottom) {
                    ZStack {
                        Circle()
                            .fill(Color.fsTertiaryFill)
                            .frame(width: 120, height: 120)
                        if let url = sitter.profileImageURL {
                            AsyncImage(url: url) { image in
                                image
                                    .resizable()
                                    .scaledToFill()
                            } placeholder: {
                                AvatarPlaceholder(size: 114)
                            }
                            .frame(width: 114, height: 114)
                            .clipShape(Circle())
                        } else {
                            AvatarPlaceholder(size: 114)
                        }
                    }
                    if let rating = effectiveRating {
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                            Text(String(format: "%.1f", rating))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.fsLabel)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Color.fsSeparator, lineWidth: 0.5)
                        )
                        .shadow(color: .black.opacity(0.1), radius: 3, x: 0, y: 2)
                        .offset(y: 10)
                    }
                }
                .padding(.bottom, effectiveRating != nil ? 6 : 0)
                .onTapGesture {
                    if sitter.profileImageURL != nil {
                        showProfileImage = true
                    }
                }

                // Name + verified icon only (inline)
                HStack(spacing: FSSpacing.xs) {
                    Text(sitter.name)
                        .font(.fsTitle)
                        .foregroundStyle(Color.fsLabel)
                    if sitter.idVerified == true {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(Color.fsVerified)
                    }
                }

                // Scroll anchor — tracks position of the name in global coordinates
                GeometryReader { geo in
                    Color.clear
                        .preference(key: NameAnchorOffsetKey.self, value: geo.frame(in: .global).maxY)
                }
                .frame(height: 0)

                if effectiveReviewCount > 0 {
                    Text("\(effectiveReviewCount) ביקורות")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }

                // Stats row
                HStack(spacing: FSSpacing.xl) {
                    if let exp = sitter.experienceDisplay {
                        StatView(value: exp, label: "ניסיון", icon: "clock")
                    }

                    if let city = sitter.cityDisplayName {
                        StatView(value: city, label: "עיר", icon: "mappin")
                    }

                    if let priceDisplay = sitter.priceRangeDisplay {
                        StatView(value: priceDisplay, label: "מחיר לשעה", icon: "sheqelsign.circle")
                    }
                }

                // Bio
                if let bio = sitter.bio, !bio.isEmpty {
                    VStack(alignment: .leading, spacing: FSSpacing.xs) {
                        Text("אודות")
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsLabel)

                        Text(bio)
                            .font(.fsBody)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Skills
                if let skills = sitter.skills, !skills.isEmpty {
                    VStack(alignment: .leading, spacing: FSSpacing.xs) {
                        Text("כישורים")
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsLabel)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: FSSpacing.xs) {
                                ForEach(skills, id: \.self) { skill in
                                    Text(skill)
                                        .font(.fsCaption)
                                        .foregroundStyle(Color.skillTagForeground)
                                        .padding(.horizontal, FSSpacing.sm)
                                        .padding(.vertical, FSSpacing.xxs)
                                        .background(Color.skillTagBackground, in: Capsule())
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Availability Grid
                SitterAvailabilityGrid(sitter: sitter, bookings: bookings)

                // Rating & Reviews
                SitterRatingSection(sitter: sitter, reviews: reviews, effectiveRating: effectiveRating)

                // Action button
                Button {
                    showBookingSheet = true
                } label: {
                    Label("הזמנת בייביסיטר", systemImage: "calendar.badge.plus")
                        .font(.fsHeadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.actionButtonVPadding)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding(FSSpacing.lg)
        }
        .background(Color.clear)
        .onPreferenceChange(NameAnchorOffsetKey.self) { maxY in
            withAnimation(.easeInOut(duration: 0.2)) {
                showCompactHeader = maxY < 100
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if showCompactHeader {
                    HStack(spacing: FSSpacing.xs) {
                        if let url = sitter.profileImageURL {
                            AsyncImage(url: url) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                AvatarPlaceholder(size: 28)
                            }
                            .frame(width: 28, height: 28)
                            .clipShape(Circle())
                        } else {
                            AvatarPlaceholder(size: 28)
                        }
                        Text(sitter.name)
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsLabel)
                        if sitter.idVerified == true {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.fsVerified)
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    Task { await toggleFavorite() }
                } label: {
                    Group {
                        if isFavoriteLoading {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            ZStack {
                                Image(systemName: isFavorited ? "heart.fill" : "heart")
                                    .foregroundStyle(isFavorited ? Color.fsDestructive : Color.fsSecondaryLabel)
                                    .contentTransition(.symbolEffect(.replace))
                                if localLikes > 0 {
                                    Text("\(localLikes)")
                                        .font(.system(size: localLikes >= 10 ? 9 : 10, weight: .bold))
                                        .foregroundStyle(isFavorited ? .white : Color.fsLabel)
                                        .shadow(color: isFavorited ? .black.opacity(0.4) : .clear, radius: 1, x: 0, y: 0)
                                }
                            }
                        }
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        openChatAndDismiss()
                    } label: {
                        Label("שליחת הודעה", systemImage: "message.fill")
                    }
                    Button(role: .destructive) {
                        showReportSheet = true
                    } label: {
                        Label("דיווח על בייביסיטר", systemImage: "exclamationmark.bubble")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(Color.fsTint)
                }
            }
        }
        .task {
            // Initialize local likes count from sitter model
            localLikes = sitter.likes ?? 0

            // Fetch bookings, reviews, and favorite status concurrently
            async let bookingsResult: [Booking] = {
                let repo = BookingRepository()
                return (try? await repo.fetchBookings(userID: sitter.id, userRole: .sitter)) ?? []
            }()
            async let reviewsResult: [Review] = {
                let repo = ReviewRepository()
                return (try? await repo.fetchReviewsBySitter(sitterID: sitter.id)) ?? []
            }()

            let (fetchedBookings, fetchedReviews) = await (bookingsResult, reviewsResult)
            bookings = fetchedBookings
            reviews = fetchedReviews

            // Check if this sitter is favorited by current parent
            if case .signedIn(let currentUser) = authViewModel.state, currentUser.role == .parent {
                if let favorited = try? await FavoriteRepository().isFavorited(parentID: currentUser.id, sitterID: sitter.id) {
                    isFavorited = favorited
                }
            }
        }
        .sheet(isPresented: $showBookingSheet) {
            NewBookingSheet(sitter: sitter)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showProfileImage) {
            if let url = sitter.profileImageURL {
                ProfileImageViewer(imageURL: url)
            }
        }
        .alert("שגיאה במועדפים", isPresented: Binding(
            get: { favoriteErrorMessage != nil },
            set: { if !$0 { favoriteErrorMessage = nil } }
        )) {
            Button("אישור", role: .cancel) { favoriteErrorMessage = nil }
        } message: {
            if let msg = favoriteErrorMessage { Text(msg) }
        }
        .sheet(isPresented: $showReportSheet) {
            if case .signedIn(let currentUser) = authViewModel.state {
                ReportSitterSheet(
                    sitter: sitter,
                    currentUser: currentUser,
                    onReportSubmitted: {
                        // After report, offer to block the sitter
                        showBlockConfirmation = true
                    }
                )
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
        }
        .alert("חסימת בייביסיטר", isPresented: $showBlockConfirmation) {
            Button("חסימה", role: .destructive) {
                Task { await blockSitter() }
            }
            Button("לא עכשיו", role: .cancel) { }
        } message: {
            Text("האם ברצונך לחסום את \(sitter.name)?\nלא תראה אותה במפה ולא תוכל/י לשלוח הודעות.")
        }
        .alert("שגיאה", isPresented: $showReportAlert) {
            Button("אישור", role: .cancel) {
                reportAlertMessage = nil
            }
        } message: {
            if let msg = reportAlertMessage { Text(msg) }
        }
        } // end NavigationStack
    }

    // MARK: - Favorite Toggle

    private func toggleFavorite() async {
        guard case .signedIn(let currentUser) = authViewModel.state, currentUser.role == .parent else { return }
        guard !isFavoriteLoading else { return }

        HapticManager.shared.impact(.medium)
        await MainActor.run { isFavoriteLoading = true }
        let repo = FavoriteRepository()

        do {
            if isFavorited {
                try await repo.removeFavorite(parentID: currentUser.id, sitterID: sitter.id)
                await MainActor.run {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                        isFavorited = false
                        localLikes = max(0, localLikes - 1)
                    }
                }
            } else {
                _ = try await repo.addFavorite(parentID: currentUser.id, sitterID: sitter.id)
                await MainActor.run {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                        isFavorited = true
                        localLikes += 1
                    }
                }
            }
        } catch {
            print("[SitterDetailSheet] Error toggling favorite: \(error)")
            await MainActor.run { favoriteErrorMessage = error.localizedDescription }
        }

        await MainActor.run { isFavoriteLoading = false }
    }

    private func openChatAndDismiss() {
        guard case .signedIn(let currentUser) = authViewModel.state else { return }
        isOpeningChat = true
        Task {
            do {
                let repo = ChatRepository()
                let chat = try await repo.getOrCreateChat(parentID: currentUser.id, sitterID: sitter.id)
                await MainActor.run {
                    authViewModel.activeChatID = chat.id
                    dismiss()
                }
            } catch {
                print("[SitterDetailSheet] Error opening chat: \(error)")
                await MainActor.run { reportAlertMessage = "לא ניתן לפתוח צ'אט. נסה שוב."; showReportAlert = true }
            }
            await MainActor.run { isOpeningChat = false }
        }
    }

    private func blockSitter() async {
        guard case .signedIn(let currentUser) = authViewModel.state else { return }
        let chatRepo = ChatRepository()

        do {
            // Block the chat if one exists between current user and sitter
            let chats = try? await chatRepo.fetchChats(
                userID: currentUser.id,
                userRole: currentUser.role,
                isArchived: false,
                isBlocked: false
            )
            if let chat = chats?.first(where: { $0.sitterID == sitter.id || $0.parentID == sitter.id }) {
                try await chatRepo.blockChat(chatID: chat.id, blockedBy: currentUser.id)
            }

            // Notify parent view and dismiss
            HapticManager.shared.notification(.success)
            await MainActor.run {
                onSitterBlocked?(sitter.id)
                dismiss()
            }
        } catch {
            await MainActor.run {
                reportAlertMessage = "החסימה נכשלה. נסה שוב."
                showReportAlert = true
            }
        }
    }
}

// MARK: - Scroll Preference Key

private struct NameAnchorOffsetKey: PreferenceKey {
    nonisolated(unsafe) static var defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Simple flow layout for skill tags.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = flowLayout(proposal: proposal, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = flowLayout(proposal: ProposedViewSize(bounds.size), subviews: subviews)
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y), proposal: .unspecified)
        }
    }

    private func flowLayout(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }

        return (CGSize(width: maxWidth, height: y + rowHeight), positions)
    }
}

/// Small stat display used in the detail sheet.
struct StatView: View {
    let value: String
    let label: String
    let icon: String

    var body: some View {
        VStack(spacing: FSSpacing.xxs) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.fsTint)

            Text(value)
                .font(.fsHeadline)
                .foregroundStyle(Color.fsLabel)

            Text(label)
                .font(.fsCaption)
                .foregroundStyle(Color.fsSecondaryLabel)
        }
    }
}

// MARK: - Sitter Rating & Reviews Section

struct SitterRatingSection: View {

    let sitter: AppUser
    var reviews: [Review] = []
    var effectiveRating: Double? = nil

    private var displayRating: Double? {
        effectiveRating ?? sitter.rating
    }

    private var displayCount: Int {
        if !reviews.isEmpty { return reviews.count }
        return sitter.reviewCount ?? 0
    }

    /// Real bar fractions from fetched reviews (or estimated curve fallback).
    private func realBarFraction(for stars: Int) -> Double {
        guard !reviews.isEmpty else { return barFraction(for: stars, rating: displayRating ?? 0) }
        let count = reviews.filter { $0.rating == stars }.count
        return Double(count) / Double(reviews.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            Label("דירוג וביקורות", systemImage: "star.bubble")
                .font(.fsHeadline)
                .foregroundStyle(Color.fsLabel)

        if let rating = displayRating {

                // Aggregate score block
                HStack(spacing: FSSpacing.md) {
                    VStack(spacing: FSSpacing.xxs) {
                        Text(String(format: "%.1f", rating))
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.fsLabel)

                        HStack(spacing: 2) {
                            ForEach(1...5, id: \.self) { star in
                                starImage(for: star, rating: rating)
                                    .font(.system(size: 14))
                                    .foregroundStyle(.orange)
                            }
                        }

                        if displayCount > 0 {
                            Text("\(displayCount) ביקורות")
                                .font(.fsCaption)
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                    }

                    Spacer()

                    // Bar breakdown (real data when available)
                    VStack(spacing: 4) {
                        ForEach((1...5).reversed(), id: \.self) { stars in
                            HStack(spacing: 6) {
                                Text("\(stars)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Color.fsSecondaryLabel)
                                    .frame(width: 12)

                                Image(systemName: "star.fill")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.orange)

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(Color.fsTertiaryFill)
                                            .frame(height: 6)
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(Color.fsWarning)
                                            .frame(width: geo.size.width * realBarFraction(for: stars), height: 6)
                                    }
                                }
                                .frame(height: 6)
                            }
                        }
                    }
                    .frame(maxWidth: 160)
                }
                .padding(FSSpacing.md)
                .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))

                // Individual review comments
                if !reviews.isEmpty {
                    VStack(spacing: FSSpacing.sm) {
                        ForEach(reviews.prefix(5)) { review in
                            reviewRow(review)
                        }
                    }
                }
        } else {
            HStack(spacing: FSSpacing.xs) {
                Image(systemName: "star")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.fsTertiaryLabel)
                Text("אין ביקורות עדיין")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
            }
            .padding(.vertical, FSSpacing.xs)
        }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func reviewRow(_ review: Review) -> some View {
        VStack(alignment: .leading, spacing: FSSpacing.xxs) {
            HStack(spacing: FSSpacing.xs) {
                // Stars
                HStack(spacing: 2) {
                    ForEach(1...5, id: \.self) { star in
                        Image(systemName: star <= review.rating ? "star.fill" : "star")
                            .font(.system(size: 11))
                            .foregroundStyle(star <= review.rating ? .orange : Color.fsTertiaryLabel)
                    }
                }
                Spacer()
                if let date = review.formattedDate {
                    Text(date)
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
            }
            if let comment = review.comment, !comment.isEmpty {
                Text(comment)
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(FSSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.sm))
    }

    @ViewBuilder
    private func starImage(for position: Int, rating: Double) -> some View {
        let floored = Int(rating)
        let fraction = rating - Double(floored)
        if position <= floored {
            Image(systemName: "star.fill")
        } else if position == floored + 1, fraction >= 0.5 {
            Image(systemName: "star.leadinghalf.filled")
        } else {
            Image(systemName: "star")
        }
    }

    private func barFraction(for stars: Int, rating: Double) -> Double {
        let distance = abs(Double(stars) - rating)
        if distance < 0.5 { return 1.0 }
        if distance < 1.0 { return 0.6 }
        if distance < 1.5 { return 0.3 }
        if distance < 2.5 { return 0.1 }
        return 0.05
    }
}

// MARK: - AppUser Identifiable for Sheet

extension AppUser: Hashable {
    static func == (lhs: AppUser, rhs: AppUser) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

#Preview {
    let mockRepo = MockSitterRepository()
    let viewModel = ExplorerViewModel(repository: mockRepo)
    let locationManager = LocationManager()

    // Seed location
    let _ = locationManager.setDebugState(
        location: CLLocationCoordinate2D(latitude: 32.0853, longitude: 34.7818),
        authorization: .authorizedAlways
    )

    NavigationStack {
        SitterExplorerView(viewModel: viewModel)
            .environment(locationManager)
    }
}

#Preview("Sitter Row") {
    List {
        SitterListRow(sitter: PreviewData.mockSitter1)
    }
    .listStyle(.insetGrouped)
}

// MARK: - Sitter Map Card View

struct SitterMapCardView: View {
    let sitter: AppUser
    var distanceText: String? = nil

    private var cityAndDistance: String? {
        let city = sitter.cityDisplayName ?? ""
        if let d = distanceText, !d.isEmpty {
            return city.isEmpty ? "(\(d))" : "\(city) (\(d))"
        }
        return city.isEmpty ? nil : city
    }

    var body: some View {
        HStack(spacing: 16) {
            // Avatar with floating rating badge
            ZStack(alignment: .bottom) {
                ZStack(alignment: .bottomTrailing) {
                    if let url = sitter.profileImageURL {
                        AsyncImage(url: url) { image in
                            image
                                .resizable()
                                .scaledToFill()
                        } placeholder: {
                            AvatarPlaceholder(size: 60)
                        }
                        .frame(width: 60, height: 60)
                        .clipShape(Circle())
                    } else {
                        AvatarPlaceholder(size: 60)
                    }

                    if sitter.idVerified == true {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.fsVerified)
                            .background(Color.fsBackground, in: Circle())
                            .offset(x: 2, y: 2)
                    }
                }

                if let rating = sitter.rating, rating > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.orange)
                        Text(String(format: "%.1f", rating))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.fsLabel)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.fsSeparator, lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.08), radius: 2, x: 0, y: 1)
                    .offset(y: 8)
                }
            }
            .padding(.bottom, (sitter.rating ?? 0) > 0 ? 4 : 0)

            // Info
            VStack(alignment: .leading, spacing: 2) {
                Text(sitter.name)
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)
                    .lineLimit(1)

                if let cityLine = cityAndDistance {
                    Text(cityLine)
                        .font(.fsCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let price = sitter.priceRangeDisplay {
                    Text(price)
                        .font(.fsSubheadline)
                        .foregroundStyle(.secondary)
                }
            }
            
            Spacer()
            
            // Action Icon (optional, maybe a chevron or message icon)
            Image(systemName: "chevron.left")
                 .font(.caption)
                 .foregroundStyle(Color.fsTertiaryLabel)
        }
        .padding(16)
        .modifier(GlassSearchBarModifier(cornerRadius: 20))
        .shadow(color: .black.opacity(0.12), radius: 12, x: 0, y: 4)
        .frame(width: 320)
        .contentShape(Rectangle())
    }
}

#Preview("Sitter Map Card") {
    ZStack {
        Color.gray
        SitterMapCardView(sitter: PreviewData.mockSitter1)
    }
}

#Preview("Sitter Rating Section") {
    SitterRatingSection(sitter: PreviewData.mockSitter1)
        .padding()
}


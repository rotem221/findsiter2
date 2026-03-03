// PublishAvailabilitySheet.swift
// Findsiter
//
// Sheet for sitters to publish an "I'm available NOW" broadcast.
// Requires premium subscription and location authorization.
// If already broadcasting, shows status + cancel option.
// Includes a map preview with radius circle and address search.

import SwiftUI
import MapKit
import CoreLocation

struct PublishAvailabilitySheet: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(LocationManager.self) private var locationManager
    @Environment(ToastManager.self) private var toastManager
    @State var viewModel: InstantAvailabilityViewModel

    @State private var message = ""
    @State private var selectedDuration: Int = 120 // minutes
    @State private var selectedRadius: Double = 5.0 // km

    // Map & location
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var selectedCoordinate: CLLocationCoordinate2D?
    @State private var selectedAddress: String = ""
    @State private var selectedCityName: String?
    @State private var showAddressSearch = false
    @State private var searchService = AddressSearchService()

    private let durationOptions = [60, 120, 180, 240]
    private let radiusOptions: [Double] = [3, 5, 10]

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: FSSpacing.lg) {
                    if viewModel.isBroadcasting {
                        activeBroadcastSection
                    } else {
                        publishFormSection
                    }
                }
                .padding(.vertical, FSSpacing.lg)
            }
            .background(Color.fsGroupedBackground)
            .navigationTitle(viewModel.isBroadcasting ? "זמינות פעילה" : "פרסום זמינות")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") { dismiss() }
                }
            }
            .sheet(isPresented: $showAddressSearch) {
                AddressSearchSheet(
                    searchQuery: $searchService.searchQuery,
                    results: searchService.results,
                    onSelect: { result in
                        selectSearchResult(result)
                        showAddressSearch = false
                    }
                )
            }
            .onAppear {
                initializeLocation()
            }
        }
    }

    // MARK: - Active Broadcast

    private var activeBroadcastSection: some View {
        VStack(spacing: FSSpacing.lg) {
            // Status indicator
            VStack(spacing: FSSpacing.sm) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 48))
                    .foregroundStyle(Color.fsSuccess)
                    .symbolEffect(.pulse)

                Text("הזמינות שלך משודרת!")
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)

                if let minutes = viewModel.currentBroadcast?.remainingMinutes {
                    Text("נותרו \(minutes) דקות")
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }

                if let msg = viewModel.currentBroadcast?.message, !msg.isEmpty {
                    Text(msg)
                        .font(.fsBody)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, FSSpacing.lg)
                }
            }
            .padding(.top, FSSpacing.xl)

            // Mini map showing broadcast area
            if let broadcast = viewModel.currentBroadcast {
                broadcastMapView(
                    latitude: broadcast.latitude,
                    longitude: broadcast.longitude,
                    radiusKm: broadcast.radiusKm
                )
            }

            // Cancel button
            Button(role: .destructive) {
                Task {
                    await viewModel.cancel()
                    dismiss()
                }
            } label: {
                Label("בטל פרסום", systemImage: "xmark.circle.fill")
                    .font(.fsHeadline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, FSSpacing.actionButtonVPadding)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.fsDestructive)
            .padding(.horizontal, FSSpacing.md)
        }
    }

    // MARK: - Publish Form

    private var publishFormSection: some View {
        VStack(spacing: FSSpacing.lg) {
            // Header
            VStack(spacing: FSSpacing.sm) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(Color.fsTint)

                Text("פרסם זמינות מיידית")
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)

                Text("הורים בסביבה יקבלו התראה שאת/ה זמין/ה עכשיו")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, FSSpacing.lg)
            }
            .padding(.top, FSSpacing.md)

            // Location
            VStack(alignment: .leading, spacing: FSSpacing.xs) {
                Text("מיקום")
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)

                Button {
                    showAddressSearch = true
                } label: {
                    HStack(spacing: FSSpacing.xs) {
                        Image(systemName: "location.fill")
                            .foregroundStyle(Color.fsTint)
                        Text(locationDisplayText)
                            .font(.fsBody)
                            .foregroundStyle(Color.fsSecondaryLabel)
                        Spacer()
                        Image(systemName: "chevron.left")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsTertiaryLabel)
                    }
                    .padding(FSSpacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.fsSecondaryBackground)
                    .cornerRadius(FSRadius.sm)
                }
                .buttonStyle(.plain)

                if !isLocationAuthorized {
                    Button {
                        locationManager.requestPermission()
                    } label: {
                        Label("אשר גישה למיקום", systemImage: "location.circle")
                            .font(.fsSubheadline)
                    }
                    .buttonStyle(.bordered)
                } else {
                    // "Use current location" quick action
                    Button {
                        useCurrentLocation()
                    } label: {
                        Label("השתמש במיקום הנוכחי", systemImage: "location.circle.fill")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsTint)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, FSSpacing.md)

            // Map preview
            if let coord = selectedCoordinate {
                broadcastMapView(
                    latitude: coord.latitude,
                    longitude: coord.longitude,
                    radiusKm: selectedRadius
                )
            }

            // Message (optional)
            VStack(alignment: .leading, spacing: FSSpacing.xs) {
                Text("הודעה (אופציונלי)")
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)

                TextField("למשל: זמינה להיום אחה״צ!", text: $message)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(.horizontal, FSSpacing.md)

            // Duration
            VStack(alignment: .leading, spacing: FSSpacing.xs) {
                Text("משך פרסום")
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)

                HStack(spacing: FSSpacing.xs) {
                    ForEach(durationOptions, id: \.self) { minutes in
                        Button {
                            selectedDuration = minutes
                        } label: {
                            Text(durationLabel(minutes))
                                .font(.fsSubheadline.weight(selectedDuration == minutes ? .semibold : .regular))
                                .padding(.horizontal, FSSpacing.sm)
                                .padding(.vertical, FSSpacing.xs)
                                .background(selectedDuration == minutes ? Color.fsTint : Color.fsSecondaryBackground)
                                .foregroundStyle(selectedDuration == minutes ? .white : Color.fsLabel)
                                .cornerRadius(FSRadius.sm)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, FSSpacing.md)

            // Radius
            VStack(alignment: .leading, spacing: FSSpacing.xs) {
                Text("רדיוס שידור")
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)

                HStack(spacing: FSSpacing.xs) {
                    ForEach(radiusOptions, id: \.self) { km in
                        Button {
                            withAnimation(.easeInOut(duration: 0.3)) {
                                selectedRadius = km
                            }
                            updateMapRegion()
                        } label: {
                            Text("\(Int(km)) ק\"מ")
                                .font(.fsSubheadline.weight(selectedRadius == km ? .semibold : .regular))
                                .padding(.horizontal, FSSpacing.sm)
                                .padding(.vertical, FSSpacing.xs)
                                .background(selectedRadius == km ? Color.fsTint : Color.fsSecondaryBackground)
                                .foregroundStyle(selectedRadius == km ? .white : Color.fsLabel)
                                .cornerRadius(FSRadius.sm)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, FSSpacing.md)

            // Error
            if let error = viewModel.errorMessage {
                Text(error)
                    .font(.fsFootnote)
                    .foregroundStyle(Color.fsDestructive)
                    .multilineTextAlignment(.center)
            }

            // Publish button
            Button {
                Task { await publishAvailability() }
            } label: {
                Group {
                    if viewModel.isPublishing {
                        ProgressView()
                    } else {
                        Label("פרסם זמינות", systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
                .font(.fsHeadline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, FSSpacing.actionButtonVPadding)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canPublish || viewModel.isPublishing)
            .padding(.horizontal, FSSpacing.md)
        }
    }

    // MARK: - Map View

    private func broadcastMapView(latitude: Double, longitude: Double, radiusKm: Double) -> some View {
        let center = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        let radiusMeters = radiusKm * 1000
        // Span should show roughly 2.5x the radius for comfortable viewing
        let spanDegrees = (radiusKm * 2.5) / 111.0 // ~111 km per degree latitude

        return Map(initialPosition: .region(MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: spanDegrees, longitudeDelta: spanDegrees)
        ))) {
            MapCircle(center: center, radius: radiusMeters)
                .foregroundStyle(Color.fsTint.opacity(0.15))
                .stroke(Color.fsTint, lineWidth: 2)

            Annotation("", coordinate: center) {
                Image(systemName: "mappin.circle.fill")
                    .font(.title)
                    .foregroundStyle(Color.fsTint)
            }
        }
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
        .overlay(
            RoundedRectangle(cornerRadius: FSRadius.md)
                .stroke(Color.fsTertiaryFill, lineWidth: 1)
        )
        .padding(.horizontal, FSSpacing.md)
        .allowsHitTesting(false)
    }

    // MARK: - Helpers

    private var isLocationAuthorized: Bool {
        locationManager.authorizationStatus == .authorizedWhenInUse ||
        locationManager.authorizationStatus == .authorizedAlways
    }

    private var canPublish: Bool {
        selectedCoordinate != nil
    }

    private var locationDisplayText: String {
        if !selectedAddress.isEmpty {
            return selectedAddress
        }
        if let city = selectedCityName, !city.isEmpty {
            return city
        }
        if let city = currentUser?.city, !city.isEmpty {
            return CityGeocoder.hebrewName(for: city)
        }
        if selectedCoordinate != nil {
            return "מיקום נוכחי"
        }
        return "לחץ לבחירת מיקום"
    }

    private func durationLabel(_ minutes: Int) -> String {
        let hours = minutes / 60
        return hours == 1 ? "שעה" : "\(hours) שעות"
    }

    // MARK: - Location Actions

    private func initializeLocation() {
        // Try to set initial coordinate from current location or profile
        if let location = locationManager.currentLocation {
            selectedCoordinate = location
        } else if let lat = currentUser?.latitude, let lon = currentUser?.longitude {
            selectedCoordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        } else if let city = currentUser?.city,
                  let coords = CityGeocoder.slugCoordinates[city] {
            selectedCoordinate = coords
            selectedCityName = CityGeocoder.hebrewName(for: city)
        }
    }

    private func useCurrentLocation() {
        locationManager.isExplicitlyRequested = true
        locationManager.requestPermission()
        locationManager.startUpdating()

        Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if let location = locationManager.currentLocation {
                selectedCoordinate = location
                selectedAddress = ""
                selectedCityName = nil

                // Reverse geocode for display
                let clLocation = CLLocation(latitude: location.latitude, longitude: location.longitude)
                if let result = try? await searchService.reverseGeocode(location: clLocation) {
                    selectedAddress = result.address
                    selectedCityName = result.city
                }
                locationManager.stopUpdating()
            }
        }
    }

    private func selectSearchResult(_ result: MKLocalSearchCompletion) {
        let fullAddress = result.subtitle.isEmpty ? result.title : "\(result.title), \(result.subtitle)"
        selectedAddress = fullAddress

        Task { @MainActor in
            if let coords = try? await searchService.getCoordinates(for: result) {
                selectedCoordinate = coords
                selectedCityName = await searchService.getCity(for: result)
            }
        }
    }

    private func updateMapRegion() {
        // Map will re-render via broadcastMapView since selectedRadius changed
    }

    // MARK: - Publish

    private func publishAvailability() async {
        guard let user = currentUser,
              let coord = selectedCoordinate else { return }

        let city = selectedCityName ?? currentUser?.city

        await viewModel.publish(
            sitterID: user.id,
            latitude: coord.latitude,
            longitude: coord.longitude,
            radiusKm: selectedRadius,
            city: city,
            message: message,
            durationMinutes: selectedDuration
        )

        if viewModel.errorMessage == nil {
            HapticManager.shared.notification(.success)
            toastManager.showNotification(
                title: "הזמינות שודרה בהצלחה",
                message: "הורים בסביבה יקבלו התראה",
                imageURL: nil
            )
            dismiss()
        }
    }
}

// LocationPickerView.swift
// Findsiter
//
// A reusable component for selecting a location in onboarding.
// Features address search with autocomplete and a rectangular map display.

import SwiftUI
import MapKit

struct LocationPickerView: View {

    @Binding var address: String
    @Binding var city: String
    @Binding var latitude: Double?
    @Binding var longitude: Double?
    /// When true, the address search field is tinted red to indicate a validation error.
    var hasError: Bool = false

    @State private var locationManager = LocationManager()
    @State private var isLocating = false
    @State private var searchService = AddressSearchService()
    @State private var isShowingResults = false
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var showSearchSheet = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: FSSpacing.md) {
            // Address Field (אותו סגנון כמו שם מלא בפרטים אישיים)
            HStack(alignment: .center, spacing: FSSpacing.sm) {
                Text("כתובת")
                    .frame(minWidth: 70, alignment: .leading)
                
                Button {
                    showSearchSheet = true
                } label: {
                    HStack {
                        Text(address.isEmpty ? "כתובת" : address)
                            .font(.fsBody)
                            .foregroundStyle(address.isEmpty ? Color.fsTertiaryLabel : Color.fsLabel)
                            .multilineTextAlignment(.leading)
                        Spacer()
                    }
                }
                .buttonStyle(.plain)
                
                if !address.isEmpty {
                    Button {
                        address = ""
                        city = ""
                        latitude = nil
                        longitude = nil
                        searchService.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                }
            }

            // Current Location Button (מרכז — tap area restricted to button content only)
            Button {
                useCurrentLocation()
            } label: {
                HStack(spacing: FSSpacing.xs) {
                    if isLocating {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Color.fsTint)
                    } else {
                        Image(systemName: "location.fill")
                    }
                    Text("השתמש/י במיקום הנוכחי")
                }
                .font(.fsSubheadline.weight(.medium))
                .foregroundStyle(Color.fsTint)
                .padding(.vertical, FSSpacing.sm)
                .padding(.horizontal, FSSpacing.md)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .disabled(isLocating)
            .frame(maxWidth: .infinity, alignment: .center)
            
            // Map Display
            Map(position: $mapPosition) {
                if let lat = latitude, let lon = longitude {
                    Marker(address.isEmpty ? "מיקום" : address, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
                }
            }
            .frame(height: 180)
            .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
            .overlay(
                RoundedRectangle(cornerRadius: FSRadius.md)
                    .stroke(Color.fsTertiaryFill, lineWidth: 1)
            )
            .onAppear {
                restoreMapPosition()
            }
            .onChange(of: latitude) { _, _ in restoreMapPosition() }
            .onChange(of: longitude) { _, _ in restoreMapPosition() }
        }
        .sheet(isPresented: $showSearchSheet) {
            AddressSearchSheet(
                searchQuery: $searchService.searchQuery,
                results: searchService.results,
                onSelect: { result in
                    selectResult(result)
                    showSearchSheet = false
                }
            )
        }
        .onAppear {
            if !address.isEmpty && searchService.searchQuery != address {
                searchService.searchQuery = address
            }
        }
    }
    
    private func selectResult(_ result: MKLocalSearchCompletion) {
        let fullAddress = result.subtitle.isEmpty ? result.title : "\(result.title), \(result.subtitle)"
        address = fullAddress
        searchService.searchQuery = fullAddress
        
        Task { @MainActor in
            if let coords = try? await searchService.getCoordinates(for: result) {
                latitude = coords.latitude
                longitude = coords.longitude
                city = (await searchService.getCity(for: result)) ?? ""
                updateMapPosition(lat: coords.latitude, lon: coords.longitude)
            }
        }
    }
    
    private func useCurrentLocation() {
        isLocating = true
        locationManager.isExplicitlyRequested = true
        locationManager.requestPermission()
        locationManager.startUpdating()
        
        // Wait for location update
        Task {
            // Give it a moment to get location
            try? await Task.sleep(nanoseconds: 1 * 1_000_000_000)
            
            if let location = locationManager.currentLocation {
                let clLocation = CLLocation(latitude: location.latitude, longitude: location.longitude)
                
                do {
                    let result = try await searchService.reverseGeocode(location: clLocation)
                    
                    await MainActor.run {
                        self.address = result.address
                        self.city = result.city
                        self.latitude = location.latitude
                        self.longitude = location.longitude
                        self.searchService.searchQuery = result.address
                        self.updateMapPosition(lat: location.latitude, lon: location.longitude)
                        self.isLocating = false
                        self.locationManager.stopUpdating()
                    }
                } catch {
                    print("Reverse geocode failed: \(error)")
                    await MainActor.run {
                        self.isLocating = false
                        self.locationManager.stopUpdating()
                    }
                }
            } else {
                await MainActor.run {
                    self.isLocating = false
                }
            }
        }
    }
    
    private func restoreMapPosition() {
        if let lat = latitude, let lon = longitude {
            updateMapPosition(lat: lat, lon: lon)
        } else {
            mapPosition = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 31.0461, longitude: 34.8516),
                latitudinalMeters: 100000,
                longitudinalMeters: 100000
            ))
        }
    }

    private func updateMapPosition(lat: Double, lon: Double) {
        withAnimation {
            mapPosition = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                latitudinalMeters: 500,
                longitudinalMeters: 500
            ))
        }
    }
    
    private func hideKeyboard() {
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }
}

// MARK: - Address Search Sheet (iOS style)

struct AddressSearchSheet: View {
    @Binding var searchQuery: String
    let results: [MKLocalSearchCompletion]
    let onSelect: (MKLocalSearchCompletion) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isSearchFocused: Bool
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Search Bar
                HStack(spacing: FSSpacing.sm) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Color.fsTertiaryLabel)
                        TextField("חפש/י כתובת...", text: $searchQuery)
                            .font(.fsBody)
                            .focused($isSearchFocused)
                            .textInputAutocapitalization(.never)
                        if !searchQuery.isEmpty {
                            Button {
                                searchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Color.fsSecondaryLabel)
                            }
                        }
                    }
                    .padding(.horizontal, FSSpacing.sm)
                    .padding(.vertical, FSSpacing.xs)
                    .background(Color.fsSecondaryBackground)
                    .clipShape(RoundedRectangle(cornerRadius: FSRadius.sm))
                }
                .padding(FSSpacing.md)

                Divider()
                
                // Results List
                if searchQuery.isEmpty {
                    VStack(spacing: FSSpacing.md) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 48))
                            .foregroundStyle(Color.fsTertiaryLabel)
                        Text("התחל/י להקליד כדי לחפש כתובת")
                            .font(.fsSubheadline)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if results.isEmpty {
                    VStack(spacing: FSSpacing.md) {
                        Image(systemName: "mappin.slash")
                            .font(.system(size: 48))
                            .foregroundStyle(Color.fsTertiaryLabel)
                        Text("לא נמצאו תוצאות")
                            .font(.fsSubheadline)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(results, id: \.self) { result in
                            Button {
                                onSelect(result)
                            } label: {
                                VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                                    Text(result.title)
                                        .font(.fsBody)
                                        .foregroundStyle(Color.fsLabel)
                                    if !result.subtitle.isEmpty {
                                        Text(result.subtitle)
                                            .font(.fsCaption)
                                            .foregroundStyle(Color.fsSecondaryLabel)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("חיפוש כתובת")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("ביטול") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                isSearchFocused = true
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
    }
}

#Preview {
    LocationPickerView(
        address: .constant("הרצל 1"),
        city: .constant("תל אביב"),
        latitude: .constant(32.0628),
        longitude: .constant(34.7701)
    )
    .padding()
    .background(Color.fsBackground)
    .environment(\.layoutDirection, .rightToLeft)
}

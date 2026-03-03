// ExplorerViewModel.swift
// Findsiter
//
// Drives the SitterExplorerView — fetches sitters,
// geocodes them by city for map display, manages
// Map ↔ List toggle and search/filter.

import Foundation
import CoreLocation
import MapKit
import Observation
import SwiftUI

@Observable
@MainActor
final class ExplorerViewModel {

    // MARK: - Display Mode

    enum DisplayMode: String, CaseIterable, Identifiable, Sendable {
        case list
        case map

        var id: String { rawValue }

        var label: String {
            switch self {
            case .map:  "מפה"
            case .list: "רשימה"
            }
        }

        var systemImage: String {
            switch self {
            case .map: "map"
            case .list: "list.bullet"
            }
        }
    }

    // MARK: - Sort Option

    enum SortOption: String, CaseIterable, Identifiable, Sendable {
        case distance
        case priceLow
        case priceHigh
        case rating
        case newest

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .distance:  "מרחק"
            case .priceLow:  "מחיר: נמוך → גבוה"
            case .priceHigh: "מחיר: גבוה → נמוך"
            case .rating:    "דירוג"
            case .newest:    "חדשות"
            }
        }

        var systemImage: String {
            switch self {
            case .distance:  "location"
            case .priceLow:  "arrow.up"
            case .priceHigh: "arrow.down"
            case .rating:    "star.fill"
            case .newest:    "clock"
            }
        }
    }

    // MARK: - State

    var displayMode: DisplayMode = .map
    private(set) var sitters: [AppUser] = []
    private(set) var isLoading = false
    var errorMessage: String?

    /// Whether the initial sitter load has completed at least once.
    private(set) var hasLoadedOnce = false

    /// Camera position for the Map view. Defaulting to Israel center
    /// to avoid zero-size layout passes associated with .automatic.
    var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 31.77, longitude: 35.22),
            latitudinalMeters: 300_000,
            longitudinalMeters: 300_000
        )
    )

    /// The current visible region of the map (set by the View, continuous updates for filtering).
    var visibleRegion: MKCoordinateRegion?

    /// Region used for clustering: updated only when camera movement ends, to avoid jumps during pan/zoom.
    var clusterRegion: MKCoordinateRegion?

    /// Currently selected sitter (for detail sheet).
    var selectedSitter: AppUser?

    /// Sitter ID → geocoded coordinate (for map pins).
    private(set) var sitterCoordinates: [String: CLLocationCoordinate2D] = [:]

    /// Sitter ID → active job listing (for "Available Now" bubble).
    private(set) var sitterAvailability: [String: JobListing] = [:]

    /// Sitter IDs with an active instant availability broadcast.
    private(set) var instantAvailableSitterIDs: Set<String> = []

    /// IDs of sitters blocked by the current user (hidden from map & list).
    private(set) var blockedUserIDs: Set<String> = []

    var searchText = ""
    var filterCity: String?

    // Sort
    var sortOption: SortOption = .distance

    /// Set by the view from LocationManager so we can sort by distance.
    var userLocation: CLLocationCoordinate2D?

    // Detailed Filters
    var filterMinPrice: Double = 0
    var filterMaxPrice: Double = 150
    var filterExperience: String? = nil
    var filterMinRating: Double = 0
    /// Distance filter in km (nil = no distance limit).
    var filterDistance: Double? = nil

    /// Preset distance options in km.
    static let distanceOptions: [Double] = [5, 10, 15, 25, 50]

    var hasActiveFilters: Bool {
        filterMinPrice > 0 || filterMaxPrice < 150 || filterExperience != nil || filterMinRating > 0 || filterDistance != nil
    }

    /// Descriptions of currently active filters for chip display.
    var activeFilterDescriptions: [(id: String, label: String)] {
        var chips: [(id: String, label: String)] = []
        if let dist = filterDistance {
            chips.append((id: "distance", label: "עד \(Int(dist)) ק״מ"))
        }
        if filterMinPrice > 0 || filterMaxPrice < 150 {
            chips.append((id: "price", label: "₪\(Int(filterMinPrice))–₪\(Int(filterMaxPrice))"))
        }
        if let exp = filterExperience {
            chips.append((id: "experience", label: "\(exp) שנים"))
        }
        if filterMinRating > 0 {
            chips.append((id: "rating", label: "★ \(String(format: "%.1f", filterMinRating))+"))
        }
        return chips
    }

    /// Remove a specific filter by its chip ID.
    func removeFilter(_ id: String) {
        switch id {
        case "distance": filterDistance = nil
        case "price": filterMinPrice = 0; filterMaxPrice = 150
        case "experience": filterExperience = nil
        case "rating": filterMinRating = 0
        default: break
        }
    }

    func resetFilters() {
        filterMinPrice = 0
        filterMaxPrice = 150
        filterExperience = nil
        filterMinRating = 0
        filterDistance = nil
        sortOption = .distance
    }

    var filteredSitters: [AppUser] {
        var results = sitters

        // 0. Exclude blocked users
        if !blockedUserIDs.isEmpty {
            results = results.filter { !blockedUserIDs.contains($0.id) }
        }

        // 1. Text Search
        if !searchText.isEmpty {
            let query = searchText
            results = results.filter {
                $0.name.localizedCaseInsensitiveContains(query)
                || ($0.city ?? "").localizedCaseInsensitiveContains(query)
                || ($0.cityDisplayName ?? "").localizedCaseInsensitiveContains(query)
                || ($0.bio ?? "").localizedCaseInsensitiveContains(query)
            }
        }

        // 2. City Filter (if explicitly set)
        if let filterCity {
            results = results.filter { $0.city == filterCity }
        }
        
        // 3. Price Filter
        results = results.filter { sitter in
            let price = sitter.maxPrice ?? 0
            return price >= filterMinPrice && price <= filterMaxPrice
        }
        
        // 4. Experience Filter
        if let expFilter = filterExperience {
            results = results.filter { sitter in
                guard let exp = sitter.experience else { return false }
                
                switch expFilter {
                case "<1": return exp.localizedCaseInsensitiveContains("פחות") || exp.contains("<1")
                case "1-2": return exp.contains("1-2")
                case "3-5": return exp.contains("3-5")
                case "5+": return exp.contains("5+")
                default: return true
                }
            }
        }
        
        // 5. Rating Filter
        if filterMinRating > 0 {
            results = results.filter { $0.rating ?? 0 >= filterMinRating }
        }

        // 5.5 Distance Filter
        if let maxKM = filterDistance, let userLoc = userLocation {
            let userCL = CLLocation(latitude: userLoc.latitude, longitude: userLoc.longitude)
            results = results.filter { sitter in
                guard let coord = sitterCoordinates[sitter.id] else { return true }
                let sitterCL = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
                return userCL.distance(from: sitterCL) / 1000 <= maxKM
            }
        }

        // 6. Map Region Filter
        // Only filter by region if we have a valid visible region and we're in map mode.
        // We avoid filtering if the region span is essentially zero (uninitialized).
        if displayMode == .map, let region = visibleRegion, region.span.latitudeDelta > 0.0001 {
            results = results.filter { sitter in
                guard let coord = sitterCoordinates[sitter.id] else {
                    // If no coordinate yet, include it so it might appear later
                    // or stay in the carousel if selected.
                    return true
                }
                let minLat = region.center.latitude - region.span.latitudeDelta / 2
                let maxLat = region.center.latitude + region.span.latitudeDelta / 2
                let minLon = region.center.longitude - region.span.longitudeDelta / 2
                let maxLon = region.center.longitude + region.span.longitudeDelta / 2

                return coord.latitude >= minLat && coord.latitude <= maxLat &&
                       coord.longitude >= minLon && coord.longitude <= maxLon
            }
        }

        // 7. Sort
        results = sortedSitters(results)

        return results
    }

    /// Sort sitters based on the selected sort option.
    private func sortedSitters(_ sitters: [AppUser]) -> [AppUser] {
        switch sortOption {
        case .distance:
            guard let userLoc = userLocation else { return sitters }
            let userCL = CLLocation(latitude: userLoc.latitude, longitude: userLoc.longitude)
            return sitters.sorted { a, b in
                let distA = distanceMeters(from: userCL, to: a) ?? .greatestFiniteMagnitude
                let distB = distanceMeters(from: userCL, to: b) ?? .greatestFiniteMagnitude
                return distA < distB
            }

        case .priceLow:
            return sitters.sorted {
                ($0.maxPrice ?? 0) < ($1.maxPrice ?? 0)
            }

        case .priceHigh:
            return sitters.sorted {
                ($0.maxPrice ?? 0) > ($1.maxPrice ?? 0)
            }

        case .rating:
            return sitters.sorted {
                ($0.rating ?? 0) > ($1.rating ?? 0)
            }

        case .newest:
            // Already sorted by created_at DESC from the repository
            return sitters
        }
    }

    /// Sitters that have a valid geocoded coordinate (for map display).
    var mappableSitters: [AppUser] {
        filteredSitters.filter { sitterCoordinates[$0.id] != nil }
    }

    /// Map items for display: either a single sitter pin or a cluster (circle with count).
    /// Uses a stable world-aligned grid and discrete zoom levels so clusters don't jump during pan/zoom.
    var mapDisplayItems: [MapDisplayItem] {
        let sitters = mappableSitters
        guard !sitters.isEmpty else { return [] }

        // When a distance filter is active the user explicitly asked to see
        // sitters around their location — always show individual icons,
        // never cluster them into number badges.
        if filterDistance != nil {
            return sitters.compactMap { sitter in
                guard let coord = sitterCoordinates[sitter.id] else { return nil }
                return MapDisplayItem(id: sitter.id, coordinate: coord, count: 1, sitters: [sitter])
            }
        }

        guard let region = clusterRegion ?? visibleRegion, region.span.latitudeDelta > 0.0001 else {
            return sitters.compactMap { sitter in
                guard let coord = sitterCoordinates[sitter.id] else { return nil }
                return MapDisplayItem(id: sitter.id, coordinate: coord, count: 1, sitters: [sitter])
            }
        }

        let span = region.span.latitudeDelta

        // Very zoomed out — collapse ALL sitters into a single cluster
        if span >= 6.0 {
            let allCoords = sitters.compactMap { sitterCoordinates[$0.id] }
            guard !allCoords.isEmpty else { return [] }
            let center = CLLocationCoordinate2D(
                latitude: allCoords.map(\.latitude).reduce(0, +) / Double(allCoords.count),
                longitude: allCoords.map(\.longitude).reduce(0, +) / Double(allCoords.count)
            )
            return [MapDisplayItem(
                id: "cluster_all",
                coordinate: center,
                count: sitters.count,
                sitters: sitters
            )]
        }

        // Discrete zoom levels: same level for a range of spans so small changes don't change clustering.
        // 15 000 m radius ≈ 0.135° span — must show individual pins at that level.
        // Threshold raised to 0.5° (~55 km) so neighborhood/city views show icons, not numbers.
        let cellSize: Double
        if span >= 4.0 { cellSize = 3.0 }       // 2–3 large clusters at most
        else if span >= 2.5 { cellSize = 2.0 }   // country-wide view — few clusters
        else if span >= 2.0 { cellSize = 1.0 }
        else if span >= 0.9 { cellSize = 0.45 }
        else if span >= 0.5 { cellSize = 0.2 }
        else {
            // Zoomed in enough: show single pins (no clustering).
            // Covers ~55 km radius and closer — city/neighborhood level.
            return sitters.compactMap { sitter in
                guard let coord = sitterCoordinates[sitter.id] else { return nil }
                return MapDisplayItem(id: sitter.id, coordinate: coord, count: 1, sitters: [sitter])
            }
        }

        // World-aligned grid: floor to cell indices so grid doesn't move when panning
        var cells: [String: [(AppUser, CLLocationCoordinate2D)]] = [:]
        for sitter in sitters {
            guard let coord = sitterCoordinates[sitter.id] else { continue }
            let key = "\(Int(floor(coord.latitude / cellSize)))_\(Int(floor(coord.longitude / cellSize)))"
            cells[key, default: []].append((sitter, coord))
        }

        return cells.values.map { list in
            let coords = list.map(\.1)
            let center = CLLocationCoordinate2D(
                latitude: coords.map(\.latitude).reduce(0, +) / Double(coords.count),
                longitude: coords.map(\.longitude).reduce(0, +) / Double(coords.count)
            )
            let sittersInCell = list.map(\.0)
            return MapDisplayItem(
                id: "cluster_\(center.latitude)_\(center.longitude)",
                coordinate: center,
                count: sittersInCell.count,
                sitters: sittersInCell
            )
        }
    }

    // MARK: - Dependencies

    private let repository: SitterRepositoryProtocol

    init(repository: SitterRepositoryProtocol = SitterRepository()) {
        self.repository = repository
    }

    // MARK: - Blocked Users

    /// Load admin-blocked user IDs from the blocked_users table.
    func loadBlockedUsers() async {
        do {
            let repo = BlockRepository()
            let ids = try await repo.fetchBlockedUserIDs()
            blockedUserIDs = Set(ids)
            print("[ExplorerVM] Loaded \(blockedUserIDs.count) blocked user IDs")
        } catch {
            print("[ExplorerVM] Error loading blocked users: \(error)")
        }
    }

    /// Immediately add a blocked user ID (called after inline block action).
    func addBlockedUser(_ userID: String) {
        blockedUserIDs.insert(userID)
    }

    // MARK: - Likes

    /// Update the likes count for a sitter when a parent toggles favorite.
    /// Also updates selectedSitter if it matches.
    func updateLikesCount(sitterID: String, delta: Int) {
        if let idx = sitters.firstIndex(where: { $0.id == sitterID }) {
            let current = sitters[idx].likes ?? 0
            sitters[idx].likes = max(0, current + delta)
        }
        if selectedSitter?.id == sitterID {
            let current = selectedSitter?.likes ?? 0
            selectedSitter?.likes = max(0, current + delta)
        }
    }

    // MARK: - Data Loading

    func loadSitters() async {
        isLoading = true
        errorMessage = nil

        do {
            // Step 1: Fetch raw data from DB
            sitters = try await repository.fetchSitters(city: filterCity)
            print("[ExplorerVM] Fetched \(sitters.count) sitters")
            
            // FIX: Show list IMMEDIATELY after fetch, don't wait for geocoding
            isLoading = false

            // Step 2: Geocode all sitters by city for map display (Async)
            let coords = await CityGeocoder.shared.geocodeSitters(sitters)
            sitterCoordinates = coords
            print("[ExplorerVM] Geocoded \(sitterCoordinates.count) sitters for map")

            // Step 3: Load immediate availability (Async)
            let listings = try? await repository.fetchImmediateAvailability()
            if let listings {
                sitterAvailability = Dictionary(uniqueKeysWithValues: listings.compactMap {
                    guard let id = $0.sitterID else { return nil }
                    return (id, $0)
                })
                print("[ExplorerVM] Loaded \(sitterAvailability.count) availability entries")
            }

            // Step 3b: Load instant availability broadcasts
            let instantRepo = InstantAvailabilityRepository()
            do {
                let broadcasts = try await instantRepo.fetchActive(city: nil)
                instantAvailableSitterIDs = Set(broadcasts.map(\.sitterID))
                print("[ExplorerVM] Loaded \(instantAvailableSitterIDs.count) instant availability broadcasts")
            } catch {
                print("[ExplorerVM] ❌ Failed to load instant availability: \(error)")
            }

            // Step 4: Center map only on the first load — subsequent loads preserve user's position
            if !hasLoadedOnce {
                if !sitterCoordinates.isEmpty {
                    let coordsArray = Array(sitterCoordinates.values)
                    let avgLat = coordsArray.map(\.latitude).reduce(0, +) / Double(coordsArray.count)
                    let avgLon = coordsArray.map(\.longitude).reduce(0, +) / Double(coordsArray.count)
                    cameraPosition = .region(
                        MKCoordinateRegion(
                            center: CLLocationCoordinate2D(latitude: avgLat, longitude: avgLon),
                            latitudinalMeters: 150_000,
                            longitudinalMeters: 150_000
                        )
                    )
                } else if !sitters.isEmpty {
                    cameraPosition = .region(
                        MKCoordinateRegion(
                            center: CLLocationCoordinate2D(latitude: 31.77, longitude: 35.22),
                            latitudinalMeters: 300_000,
                            longitudinalMeters: 300_000
                        )
                    )
                }
                hasLoadedOnce = true
            }
        } catch {
            print("[ExplorerVM] ERROR: \(error)")
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    // MARK: - Map Helpers

    func centerOnUser(_ coordinate: CLLocationCoordinate2D) {
        let radiusMeters: Double
        if let dist = filterDistance {
            radiusMeters = dist * 1000 * 2.2 // Show slightly more than the filter radius
        } else {
            radiusMeters = 15_000
        }
        cameraPosition = .region(
            MKCoordinateRegion(
                center: coordinate,
                latitudinalMeters: radiusMeters,
                longitudinalMeters: radiusMeters
            )
        )
    }

    /// Center map on a coordinate with a specific radius in km.
    func centerOnUser(_ coordinate: CLLocationCoordinate2D, radiusKM: Double) {
        let meters = radiusKM * 1000 * 2.2
        cameraPosition = .region(
            MKCoordinateRegion(
                center: coordinate,
                latitudinalMeters: meters,
                longitudinalMeters: meters
            )
        )
    }

    func coordinate(for sitter: AppUser) -> CLLocationCoordinate2D? {
        sitterCoordinates[sitter.id]
    }

    /// Raw distance in meters from a CLLocation to a sitter (by sitter's city coordinate).
    func distanceMeters(from userLocation: CLLocation, to sitter: AppUser) -> Double? {
        guard let sitterCoord = sitterCoordinates[sitter.id] else { return nil }
        let sitterCL = CLLocation(latitude: sitterCoord.latitude, longitude: sitterCoord.longitude)
        return userLocation.distance(from: sitterCL)
    }

    /// Distance from user location to sitter (by sitter's city coordinate). Returns formatted string for UI, e.g. "100 מטרים" or "1.3 ק״מ".
    func distanceString(from userCoordinate: CLLocationCoordinate2D?, to sitter: AppUser) -> String? {
        guard let userCoordinate,
              let sitterCoord = sitterCoordinates[sitter.id] else { return nil }
        let from = CLLocation(latitude: userCoordinate.latitude, longitude: userCoordinate.longitude)
        let to = CLLocation(latitude: sitterCoord.latitude, longitude: sitterCoord.longitude)
        let meters = from.distance(from: to)
        if meters < 1000 {
            let m = Int(round(meters))
            return "\(m) מטרים"
        }
        let km = meters / 1000
        return String(format: "%.1f ק״מ", km)
    }
}

// MARK: - Map Display Item (single pin or cluster)

struct MapDisplayItem: Identifiable, Sendable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let count: Int
    let sitters: [AppUser]

    var isCluster: Bool { count > 1 }
}

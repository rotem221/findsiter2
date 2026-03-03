// LocationManager.swift
// Findsiter
//
// Wraps CLLocationManager with async/await and publishes
// the user's current location for the explorer views.

import Foundation
import CoreLocation
import Observation

@Observable
@MainActor
final class LocationManager: NSObject {

    private(set) var currentLocation: CLLocationCoordinate2D?
    private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined

    /// Set to true only when the user explicitly requests location (e.g. tapping "Use Current Location").
    var isExplicitlyRequested = false

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    func startUpdating() {
        manager.startUpdatingLocation()
    }

    func stopUpdating() {
        manager.stopUpdatingLocation()
    }

    #if DEBUG
    func setDebugState(location: CLLocationCoordinate2D?, authorization: CLAuthorizationStatus) {
        self.currentLocation = location
        self.authorizationStatus = authorization
    }
    #endif
}

// MARK: - CLLocationManagerDelegate

extension LocationManager: CLLocationManagerDelegate {

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        guard let location = locations.last else { return }
        let coordinate = location.coordinate
        Task { @MainActor in
            self.currentLocation = coordinate
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status

            #if os(iOS)
            let isAuthorized = (status == .authorizedWhenInUse || status == .authorizedAlways)
            #elseif os(macOS)
            let isAuthorized = (status == .authorizedAlways)
            #else
            let isAuthorized = false
            #endif

            // Only auto-start location updates if the user explicitly requested it
            if isAuthorized && isExplicitlyRequested {
                self.manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {
        // Silently handle — the UI shows a placeholder when location is nil.
    }
}

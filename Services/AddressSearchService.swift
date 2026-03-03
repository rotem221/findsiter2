// AddressSearchService.swift
// Findsiter
//
// Provides real-time address autocomplete using MapKit's MKLocalSearchCompleter.

import Foundation
import MapKit
import Observation

@Observable
@MainActor
final class AddressSearchService: NSObject, @preconcurrency MKLocalSearchCompleterDelegate {
    
    private let completer = MKLocalSearchCompleter()
    
    var searchQuery = "" {
        didSet {
            completer.queryFragment = searchQuery
        }
    }
    
    private(set) var results: [MKLocalSearchCompletion] = []
    
    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = .address
        // Focus results on Israel
        completer.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 31.0461, longitude: 34.8516),
            span: MKCoordinateSpan(latitudeDelta: 2.0, longitudeDelta: 2.0)
        )
    }
    
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        self.results = completer.results
    }
    
    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        print("Address search error: \(error.localizedDescription)")
    }
    
    /// Gets coordinates for a completion result.
    func getCoordinates(for completion: MKLocalSearchCompletion) async throws -> CLLocationCoordinate2D {
        let searchRequest = MKLocalSearch.Request(completion: completion)
        let search = MKLocalSearch(request: searchRequest)
        let response = try await search.start()
        
        guard let item = response.mapItems.first else {
            throw SearchError.noResults
        }
        
        return item.placemark.coordinate
    }
    
    /// Parses a completion result for city name.
    func getCity(for completion: MKLocalSearchCompletion) async -> String? {
        let searchRequest = MKLocalSearch.Request(completion: completion)
        let search = MKLocalSearch(request: searchRequest)
        if let response = try? await search.start(), let item = response.mapItems.first {
            return item.placemark.locality
        }
        return nil
    }

    /// Reverse geocodes coordinates to an address string and city.
    func reverseGeocode(location: CLLocation) async throws -> (address: String, city: String) {
        let geocoder = CLGeocoder()
        guard let placemark = try await geocoder.reverseGeocodeLocation(location).first else {
            throw SearchError.noResults
        }

        // Construct address: Street Number, City
        var addressComponents: [String] = []
        if let thoroughfare = placemark.thoroughfare {
            addressComponents.append(thoroughfare)
        }
        if let subThoroughfare = placemark.subThoroughfare {
             addressComponents.append(subThoroughfare)
        }
        
        let city = placemark.locality ?? ""
        if !city.isEmpty && !addressComponents.contains(city) {
            addressComponents.append(city)
        }
        
        let address = addressComponents.joined(separator: ", ")
        return (address.isEmpty ? city : address, city)
    }
    
    enum SearchError: Error {
        case noResults
    }
}

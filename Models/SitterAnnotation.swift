// SitterAnnotation.swift
// Findsiter

import Foundation
import MapKit

/// Lightweight map annotation model used for the Explorer map view.
struct SitterAnnotation: Identifiable, Sendable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let name: String
    let minPrice: Double?
    let maxPrice: Double?
    let city: String?
    let profileImageURL: URL?

    init(from sitter: AppUser, coordinate: CLLocationCoordinate2D) {
        self.id = sitter.id
        self.coordinate = coordinate
        self.name = sitter.name
        self.minPrice = sitter.minPrice
        self.maxPrice = sitter.maxPrice
        self.city = sitter.city
        self.profileImageURL = sitter.profileImageURL
    }

    var priceDisplay: String? {
        guard let min = minPrice, let max = maxPrice else { return nil }
        return "₪\(Int(min))–\(Int(max))"
    }
}

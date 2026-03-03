// SitterBroadcastDetailSheet.swift
// Findsiter
//
// Detail view for a past sitter availability broadcast — shows map with radius,
// city, message, timestamps, and active/expired status.

import MapKit
import SwiftUI

struct SitterBroadcastDetailSheet: View {

    let broadcast: InstantAvailability
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: FSSpacing.lg) {
                    statusHeader
                    mapSection
                    detailsCard
                }
                .padding(.vertical, FSSpacing.lg)
            }
            .background(Color.fsGroupedBackground)
            .navigationTitle("פרטי שידור")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") { dismiss() }
                }
            }
        }
    }

    // MARK: - Status Header

    private var statusHeader: some View {
        VStack(spacing: FSSpacing.sm) {
            ZStack {
                Circle()
                    .fill(broadcast.isExpired ? Color.fsTertiaryFill : Color.fsSuccess.opacity(0.15))
                    .frame(width: 64, height: 64)

                Image(systemName: broadcast.isExpired ? "clock.arrow.circlepath" : "bolt.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(broadcast.isExpired ? Color.fsTertiaryLabel : Color.fsSuccess)
            }

            Text(broadcast.isExpired ? "שידור שהסתיים" : "שידור פעיל")
                .font(.fsLargeTitle)
                .foregroundStyle(Color.fsLabel)

            if !broadcast.isExpired, let minutes = broadcast.remainingMinutes {
                Text("נותרו \(minutes) דקות")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSuccess)
            }
        }
        .padding(.top, FSSpacing.md)
    }

    // MARK: - Map

    private var mapSection: some View {
        let center = CLLocationCoordinate2D(latitude: broadcast.latitude, longitude: broadcast.longitude)
        let radiusMeters = broadcast.radiusKm * 1000
        let spanDegrees = (broadcast.radiusKm * 2.5) / 111.0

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
        .padding(.horizontal, FSSpacing.md)
    }

    // MARK: - Details Card

    private var detailsCard: some View {
        VStack(spacing: 0) {
            // City
            if let city = broadcast.city, !city.isEmpty {
                detailRow(icon: "mappin.circle.fill", title: "עיר", value: CityGeocoder.hebrewName(for: city))
                Divider().padding(.leading, 52)
            }

            // Message
            if let message = broadcast.message, !message.isEmpty {
                detailRow(icon: "text.bubble.fill", title: "הודעה", value: message)
                Divider().padding(.leading, 52)
            }

            // Radius
            detailRow(icon: "scope", title: "רדיוס", value: "\(Int(broadcast.radiusKm)) ק\"מ")
            Divider().padding(.leading, 52)

            // Created at
            if let createdAt = broadcast.createdAt {
                detailRow(icon: "calendar", title: "שודר ב", value: formattedDate(createdAt))
                Divider().padding(.leading, 52)
            }

            // Expires at
            detailRow(icon: "calendar.badge.clock", title: "פג תוקף ב", value: formattedDate(broadcast.expiresAt))
        }
        .background(Color.fsSecondaryBackground)
        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
        .padding(.horizontal, FSSpacing.md)
    }

    private func detailRow(icon: String, title: String, value: String) -> some View {
        HStack(spacing: FSSpacing.sm) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(Color.fsTint)
                .frame(width: 28, height: 28)

            Text(title)
                .font(.fsBody)
                .foregroundStyle(Color.fsLabel)

            Spacer()

            Text(value)
                .font(.fsBody)
                .foregroundStyle(Color.fsSecondaryLabel)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.sm)
    }

    // MARK: - Helpers

    private func formattedDate(_ isoString: String) -> String {
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var date = isoFormatter.date(from: isoString)
        if date == nil {
            isoFormatter.formatOptions = [.withInternetDateTime]
            date = isoFormatter.date(from: isoString)
        }

        guard let date else { return isoString }

        let displayFormatter = DateFormatter()
        displayFormatter.locale = Locale(identifier: "he_IL")
        displayFormatter.dateStyle = .medium
        displayFormatter.timeStyle = .short
        return displayFormatter.string(from: date)
    }
}

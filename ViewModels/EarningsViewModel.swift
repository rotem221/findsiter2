// EarningsViewModel.swift
// Findsiter
//
// Loads completed bookings for a sitter, calculates monthly
// earnings breakdown, and exports data as PDF or CSV.

import Foundation
import UIKit
import Observation

@Observable
@MainActor
final class EarningsViewModel {

    // MARK: - Types

    struct MonthlyEarning: Identifiable {
        let id: String        // "2026-02"
        let month: String     // "פברואר 2026"
        let total: Double
        let bookingCount: Int
    }

    // MARK: - State

    private(set) var monthlyEarnings: [MonthlyEarning] = []
    private(set) var totalAllTime: Double = 0
    private(set) var thisMonthEarning: Double = 0
    private(set) var completedBookings: [Booking] = []
    private(set) var isLoading = false
    var errorMessage: String?

    // MARK: - Dependencies

    private let bookingRepository: BookingRepositoryProtocol

    init(bookingRepository: BookingRepositoryProtocol = BookingRepository()) {
        self.bookingRepository = bookingRepository
    }

    // MARK: - Load

    func loadEarnings(sitterID: String) async {
        isLoading = true
        errorMessage = nil

        do {
            let allBookings = try await bookingRepository.fetchBookings(
                userID: sitterID, userRole: .sitter
            )
            completedBookings = allBookings.filter { $0.finishTime != nil }
            calculateStats()
        } catch {
            errorMessage = "טעינת נתוני ההכנסות נכשלה."
            print("[EarningsVM] Error: \(error)")
        }

        isLoading = false
    }

    // MARK: - Calculate

    private func calculateStats() {
        totalAllTime = completedBookings.reduce(0) { $0 + $1.totalPrice }

        let keyFormatter = DateFormatter()
        keyFormatter.dateFormat = "yyyy-MM"

        let displayFormatter = DateFormatter()
        displayFormatter.locale = Locale(identifier: "he_IL")
        displayFormatter.dateFormat = "MMMM yyyy"

        var grouped: [String: (total: Double, count: Int, date: Date)] = [:]

        for booking in completedBookings {
            guard let date = booking.date else { continue }
            let key = keyFormatter.string(from: date)
            let existing = grouped[key, default: (0, 0, date)]
            grouped[key] = (existing.total + booking.totalPrice, existing.count + 1, date)
        }

        monthlyEarnings = grouped.map { key, value in
            MonthlyEarning(
                id: key,
                month: displayFormatter.string(from: value.date),
                total: value.total,
                bookingCount: value.count
            )
        }.sorted { $0.id > $1.id }

        let thisMonth = keyFormatter.string(from: Date())
        thisMonthEarning = grouped[thisMonth]?.total ?? 0
    }

    // MARK: - Export CSV

    func exportCSV() -> URL? {
        var csv = "תאריך,שעת התחלה,שעת סיום,שם הורה,סכום\n"
        for booking in completedBookings.sorted(by: { $0.bookingDate > $1.bookingDate }) {
            let parentName = booking.parentName ?? "לא ידוע"
            csv += "\(booking.bookingDate),\(booking.startTime),\(booking.endTime),\(parentName),\(Int(booking.totalPrice))\n"
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("findsiter_earnings.csv")
        do {
            // UTF-8 BOM for Excel Hebrew support
            let bom = "\u{FEFF}"
            try (bom + csv).write(to: tempURL, atomically: true, encoding: .utf8)
            return tempURL
        } catch {
            print("[EarningsVM] CSV export failed: \(error)")
            return nil
        }
    }

    // MARK: - Export PDF

    func exportPDF() -> URL? {
        let pageWidth: CGFloat = 595
        let pageHeight: CGFloat = 842
        let margin: CGFloat = 40
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight))

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("findsiter_earnings.pdf")

        do {
            try renderer.writePDF(to: tempURL) { context in
                context.beginPage()

                var y: CGFloat = margin

                // Title
                let titleAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: 22)
                ]
                let title = "דוח הכנסות — Findsiter" as NSString
                title.draw(at: CGPoint(x: margin, y: y), withAttributes: titleAttrs)
                y += 36

                // Date
                let dateFormatter = DateFormatter()
                dateFormatter.locale = Locale(identifier: "he_IL")
                dateFormatter.dateFormat = "d בMMMM yyyy"
                let dateAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 12),
                    .foregroundColor: UIColor.secondaryLabel
                ]
                let dateStr = "תאריך הפקה: \(dateFormatter.string(from: Date()))" as NSString
                dateStr.draw(at: CGPoint(x: margin, y: y), withAttributes: dateAttrs)
                y += 28

                // Summary
                let summaryAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 14)
                ]
                let summary = "סה״כ הכנסות: ₪\(Int(totalAllTime))    |    החודש: ₪\(Int(thisMonthEarning))    |    תיאומים שהושלמו: \(completedBookings.count)" as NSString
                summary.draw(at: CGPoint(x: margin, y: y), withAttributes: summaryAttrs)
                y += 32

                // Separator
                let separatorPath = UIBezierPath()
                separatorPath.move(to: CGPoint(x: margin, y: y))
                separatorPath.addLine(to: CGPoint(x: pageWidth - margin, y: y))
                UIColor.separator.setStroke()
                separatorPath.lineWidth = 0.5
                separatorPath.stroke()
                y += 16

                // Table header
                let headerAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: 11)
                ]
                ("תאריך" as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: headerAttrs)
                ("שעות" as NSString).draw(at: CGPoint(x: margin + 120, y: y), withAttributes: headerAttrs)
                ("הורה" as NSString).draw(at: CGPoint(x: margin + 250, y: y), withAttributes: headerAttrs)
                ("סכום" as NSString).draw(at: CGPoint(x: margin + 420, y: y), withAttributes: headerAttrs)
                y += 20

                // Table rows
                let rowAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 11)
                ]

                for booking in completedBookings.sorted(by: { $0.bookingDate > $1.bookingDate }) {
                    if y > pageHeight - 60 {
                        context.beginPage()
                        y = margin
                    }
                    (booking.bookingDate as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: rowAttrs)
                    ("\(booking.startTime)–\(booking.endTime)" as NSString).draw(at: CGPoint(x: margin + 120, y: y), withAttributes: rowAttrs)
                    ((booking.parentName ?? "—") as NSString).draw(at: CGPoint(x: margin + 250, y: y), withAttributes: rowAttrs)
                    ("₪\(Int(booking.totalPrice))" as NSString).draw(at: CGPoint(x: margin + 420, y: y), withAttributes: rowAttrs)
                    y += 18
                }
            }
            return tempURL
        } catch {
            print("[EarningsVM] PDF export failed: \(error)")
            return nil
        }
    }
}

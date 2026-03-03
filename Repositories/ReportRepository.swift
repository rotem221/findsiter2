// ReportRepository.swift
// Findsiter
//
// Data access layer for reports CRUD.
// Queries the `reports` table in the Roshaket Supabase DB.

import Foundation
import Supabase

protocol ReportRepositoryProtocol: Sendable {
    func submitReport(_ report: ReportInsert) async throws

    /// Fetch all reports submitted by a given user (for My Reports view).
    func fetchReports(reporterID: String) async throws -> [Report]

    /// Mark a report as read by the reporter (after admin updates status).
    func markReportAsRead(reportID: String) async throws

    /// Get count of unread reports (reports updated by admin that user hasn't seen).
    func getUnreadReportsCount(reporterID: String) async throws -> Int
}

final class ReportRepository: ReportRepositoryProtocol {
    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseClientFactory.shared) {
        self.client = client
    }

    func submitReport(_ report: ReportInsert) async throws {
        _ = try await client
            .from("reports")
            .insert(report)
            .execute()
    }

    func fetchReports(reporterID: String) async throws -> [Report] {
        let reports: [Report] = try await client
            .from("reports")
            .select("*")
            .eq("reporter_id", value: reporterID)
            .order("created_at", ascending: false)
            .execute()
            .value
        return reports
    }

    func markReportAsRead(reportID: String) async throws {
        struct ReadUpdate: Encodable {
            let is_read: Bool
            let read_at: String
        }
        _ = try await client
            .from("reports")
            .update(ReadUpdate(is_read: true, read_at: ISO8601DateFormatter().string(from: Date())))
            .eq("id", value: reportID)
            .execute()
    }

    func getUnreadReportsCount(reporterID: String) async throws -> Int {
        let count: Int = try await client
            .from("reports")
            .select("id", head: true, count: .exact)
            .eq("reporter_id", value: reporterID)
            .eq("is_read", value: false)
            .neq("status", value: "pending")
            .execute()
            .count ?? 0
        return count
    }
}

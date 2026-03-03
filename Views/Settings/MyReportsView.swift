// MyReportsView.swift
// Findsiter
//
// Displays a list of reports submitted by the current user,
// with unread indicators for admin-updated reports.

import SwiftUI

struct MyReportsView: View {
    let userID: String

    @State private var reports: [Report] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading {
                ProgressView("טוען דיווחים...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = errorMessage {
                ContentUnavailableView {
                    Label("שגיאה", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("נסה שוב") {
                        Task { await loadReports() }
                    }
                    .buttonStyle(.bordered)
                }
            } else if reports.isEmpty {
                ContentUnavailableView(
                    "אין דיווחים",
                    systemImage: "checkmark.shield",
                    description: Text("דיווחים שתשלח יופיעו כאן.")
                )
            } else {
                List(reports) { report in
                    ReportRow(report: report)
                        .onTapGesture {
                            if report.hasUnreadUpdate {
                                markAsRead(report)
                            }
                        }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("הדיווחים שלי")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadReports()
        }
        .refreshable {
            await loadReports()
        }
    }

    @MainActor
    private func loadReports() async {
        isLoading = true
        errorMessage = nil
        do {
            let repo = ReportRepository()
            reports = try await repo.fetchReports(reporterID: userID)
        } catch {
            errorMessage = "שגיאה בטעינת דיווחים: \(error.localizedDescription)"
        }
        isLoading = false
    }

    private func markAsRead(_ report: Report) {
        Task {
            let repo = ReportRepository()
            try? await repo.markReportAsRead(reportID: report.id)
            // Update local state
            if let index = reports.firstIndex(where: { $0.id == report.id }) {
                await MainActor.run {
                    // Reload to get updated is_read state
                    Task { await loadReports() }
                }
            }
        }
    }
}

// MARK: - Report Row

private struct ReportRow: View {
    let report: Report

    var body: some View {
        HStack(spacing: FSSpacing.sm) {
            // Unread indicator dot
            Circle()
                .fill(report.hasUnreadUpdate ? Color.fsTint : Color.clear)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: FSSpacing.xs) {
                HStack {
                    Text(report.categoryDisplay)
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsLabel)

                    Spacer()

                    Text(report.statusDisplay)
                        .font(.fsCaption)
                        .padding(.horizontal, FSSpacing.xs)
                        .padding(.vertical, FSSpacing.xxs)
                        .background(report.statusColor.opacity(0.15), in: Capsule())
                        .foregroundStyle(report.statusColor)
                }

                if let name = report.reportedUserName {
                    Label(name, systemImage: "person.fill")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }

                if let desc = report.description, !desc.isEmpty {
                    Text(desc)
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .lineLimit(2)
                }

                // Resolution notes from admin
                if let notes = report.resolutionNotes, !notes.isEmpty {
                    HStack(spacing: FSSpacing.xxs) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: 11))
                        Text(notes)
                            .font(.fsCaption)
                            .lineLimit(2)
                    }
                    .foregroundStyle(Color.fsTint)
                    .padding(.top, FSSpacing.xxs)
                }

                if let dateStr = report.createdAt {
                    Text(formattedDate(dateStr))
                        .font(.fsFootnote)
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
            }
        }
        .padding(.vertical, FSSpacing.xxs)
    }

    private func formattedDate(_ iso: String) -> String {
        let isoFull = ISO8601DateFormatter()
        isoFull.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoBasic = ISO8601DateFormatter()

        guard let date = isoFull.date(from: iso) ?? isoBasic.date(from: iso) else { return iso }

        let display = DateFormatter()
        display.locale = Locale(identifier: "he_IL")
        display.dateFormat = "dd/MM/yyyy HH:mm"
        return display.string(from: date)
    }
}

// ReportSitterSheet.swift
// Findsiter
//
// Apple-style report drawer with reason selection,
// free-text description, and submit button.

import SwiftUI

struct ReportSitterSheet: View {
    let sitter: AppUser
    let currentUser: AppUser
    let onReportSubmitted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedReason: ReportReason?
    @State private var descriptionText = ""
    @State private var isSubmitting = false
    @State private var showSuccessAlert = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                // MARK: - Reason Selection
                Section {
                    ForEach(ReportReason.allCases, id: \.self) { reason in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedReason = reason
                            }
                        } label: {
                            HStack(spacing: FSSpacing.sm) {
                                Image(systemName: iconForReason(reason))
                                    .font(.system(size: 16))
                                    .foregroundStyle(selectedReason == reason ? Color.fsTint : Color.fsSecondaryLabel)
                                    .frame(width: 24)

                                Text(reason.label)
                                    .font(.fsBody)
                                    .foregroundStyle(Color.fsLabel)

                                Spacer()

                                if selectedReason == reason {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 20))
                                        .foregroundStyle(Color.fsTint)
                                        .transition(.scale.combined(with: .opacity))
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("סיבת הדיווח")
                }

                // MARK: - Description
                Section {
                    TextEditor(text: $descriptionText)
                        .frame(minHeight: 100)
                        .font(.fsBody)
                        .scrollContentBackground(.hidden)
                } header: {
                    Text("פירוט נוסף (אופציונלי)")
                } footer: {
                    Text("ניתן לפרט על האירוע שבגללו מדווחים. הצוות שלנו יבדוק את הדיווח בהקדם.")
                }

                // MARK: - Submit
                Section {
                    Button {
                        Task { await submitReport() }
                    } label: {
                        HStack {
                            Spacer()
                            if isSubmitting {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Label("שליחת דיווח", systemImage: "exclamationmark.bubble.fill")
                                    .font(.fsHeadline)
                            }
                            Spacer()
                        }
                        .padding(.vertical, FSSpacing.actionButtonVPadding)
                    }
                    .disabled(selectedReason == nil || isSubmitting)
                    .listRowBackground(
                        (selectedReason != nil && !isSubmitting)
                        ? Color.fsDestructive : Color.fsTertiaryFill
                    )
                    .foregroundStyle(
                        (selectedReason != nil && !isSubmitting)
                        ? .white : Color.fsSecondaryLabel
                    )
                }
            }
            .navigationTitle("דיווח על \(sitter.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("ביטול") { dismiss() }
                }
            }
        }
        .alert("הדיווח נשלח בהצלחה", isPresented: $showSuccessAlert) {
            Button("אישור") {
                dismiss()
                onReportSubmitted()
            }
        } message: {
            Text("צוות Findsiter יבדוק את הנושא בהקדם. תודה שעוזר/ת לנו לשמור על קהילה בטוחה.")
        }
        .alert("שגיאה", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("אישור", role: .cancel) { errorMessage = nil }
        } message: {
            if let msg = errorMessage { Text(msg) }
        }
    }

    // MARK: - Submit

    private func submitReport() async {
        guard let reason = selectedReason else { return }
        isSubmitting = true

        let description = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        // Use auth UUID (not table row ID) — matches Roshaket's reporter_id = supabase.auth.getUser().id
        let reporterID = currentUser.authUserID ?? currentUser.id
        let reportedUserID = sitter.authUserID ?? sitter.id

        let insert = ReportInsert(
            title: "דיווח על בייביסיטר: \(reason.label)",
            description: description.isEmpty ? nil : description,
            reporter_id: reporterID,
            reporter_type: currentUser.role.rawValue,
            reporter_name: currentUser.name,
            reporter_email: currentUser.email,
            reported_user_id: reportedUserID,
            reported_user_type: "sitter",
            reported_user_name: sitter.name,
            reported_user_email: sitter.email,
            status: "pending",
            priority: reason.priority,
            category: reason.rawValue
        )

        do {
            let repo = ReportRepository()
            try await repo.submitReport(insert)
            HapticManager.shared.notification(.success)
            await MainActor.run { showSuccessAlert = true }
        } catch {
            print("[ReportSitterSheet] Submit error: \(error)")
            await MainActor.run {
                errorMessage = "שליחת הדיווח נכשלה. נסה שוב."
            }
        }

        await MainActor.run { isSubmitting = false }
    }

    // MARK: - Icons

    private func iconForReason(_ reason: ReportReason) -> String {
        switch reason {
        case .inappropriateContent: "photo.on.rectangle.angled"
        case .fakeProfile: "person.crop.circle.badge.questionmark"
        case .harassment: "exclamationmark.triangle"
        case .spam: "envelope.badge"
        case .fraud: "creditcard.trianglebadge.exclamationmark"
        case .safetyConcern: "shield.lefthalf.filled"
        case .inappropriateBehavior: "hand.raised"
        case .other: "ellipsis.circle"
        }
    }
}

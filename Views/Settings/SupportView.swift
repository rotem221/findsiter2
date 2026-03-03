// SupportView.swift
// Findsiter
//
// View for support and help options.

import SwiftUI

struct SupportView: View {
    @Environment(AuthViewModel.self) private var authViewModel

    /// Use auth UUID for reporter_id queries (matches Roshaket DB convention).
    private var currentUserID: String? {
        authViewModel.currentUser?.authUserID ?? authViewModel.currentUser?.id
    }

    var body: some View {
        List {
            // MARK: - Support Center
            if currentUserID != nil {
                Section {
                    NavigationLink {
                        SupportCenterView()
                    } label: {
                        HStack(spacing: FSSpacing.md) {
                            ZStack {
                                Circle()
                                    .fill(Color.fsTint.opacity(0.1))
                                    .frame(width: 40, height: 40)
                                Image(systemName: "headphones.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(Color.fsTint)
                            }

                            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                                Text("מרכז תמיכה")
                                    .font(.fsHeadline)
                                    .foregroundStyle(Color.fsLabel)
                                Text("פתח פנייה או צ׳אט עם נציג")
                                    .font(.fsCaption)
                                    .foregroundStyle(Color.fsSecondaryLabel)
                            }
                        }
                    }
                } header: {
                    Text("תמיכה")
                }
            }

            Section {
                Link(destination: URL(string: "mailto:support@findsiter.com")!) {
                    Label("צור קשר במייל", systemImage: "envelope")
                }

                Link(destination: URL(string: "https://wa.me/972500000000")!) { // Placeholder generic WhatsApp
                    Label("תמיכה ב-WhatsApp", systemImage: "message.circle.fill")
                        .foregroundStyle(.green)
                }
            } header: {
                Text("איך נוכל לעזור?")
            }

            if let userID = currentUserID {
                Section {
                    NavigationLink {
                        MyReportsView(userID: userID)
                    } label: {
                        Label("הדיווחים שלי", systemImage: "exclamationmark.bubble")
                    }
                } header: {
                    Text("דיווחים")
                }
            }

            Section(header: Text("שאלות נפוצות")) {
                Text("איך מזמינים בייביסיטר?")
                Text("איך משלמים?")
                Text("איך מבטלים הזמנה?")
            }
        }
        .navigationTitle("תמיכה ועזרה")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        SupportView()
            .environment(AuthViewModel())
    }
}

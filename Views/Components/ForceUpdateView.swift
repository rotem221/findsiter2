// ForceUpdateView.swift
// Findsiter
//
// Full-screen blocking view shown when a mandatory app update is required.
// The user cannot dismiss this view — they must update via the App Store.

import SwiftUI

struct ForceUpdateView: View {

    let version: String
    let notes: String?
    let onUpdate: () -> Void

    var body: some View {
        ZStack {
            Color.fsBackground.ignoresSafeArea()

            VStack(spacing: FSSpacing.lg) {
                Spacer()

                // Icon
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(Color.fsTint)
                    .symbolRenderingMode(.hierarchical)

                // Title
                Text("עדכון חובה")
                    .font(.fsLargeTitle)
                    .foregroundStyle(Color.fsLabel)
                    .multilineTextAlignment(.center)

                // Subtitle
                Text("גרסה חדשה \(version) זמינה.\nיש לעדכן את האפליקציה כדי להמשיך להשתמש.")
                    .font(.fsBody)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, FSSpacing.lg)

                // Release notes
                if let notes, !notes.isEmpty {
                    Text(notes)
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, FSSpacing.xl)
                }

                Spacer()

                // Update button
                Button(action: onUpdate) {
                    Text("עדכן עכשיו")
                        .font(.fsHeadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.actionButtonVPadding)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, FSSpacing.lg)
                .padding(.bottom, FSSpacing.xl)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .interactiveDismissDisabled()
    }
}

#Preview {
    ForceUpdateView(
        version: "2.0.0",
        notes: "שיפורי ביצועים ותיקוני באגים"
    ) {
        print("Update tapped")
    }
}

// AvailabilitySetupPromptView.swift
// Findsiter
//
// Styled half-sheet that prompts sitters to set up their availability schedule.
// Shows on first login and on subsequent logins if availability is still empty.

import SwiftUI

struct AvailabilitySetupPromptView: View {

    /// Whether this is the sitter's first time seeing the prompt.
    let isFirstTime: Bool

    /// Called when the user taps the primary CTA ("Set up schedule").
    var onSetup: () -> Void

    /// Called when the user taps "Later".
    var onDismiss: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: FSSpacing.lg) {
            Spacer()
                .frame(height: FSSpacing.md)

            // Drag indicator style top capsule
            Capsule()
                .fill(Color.fsTertiaryFill)
                .frame(width: 36, height: 5)

            // Icon
            ZStack {
                Circle()
                    .fill(Color.fsTint.opacity(0.12))
                    .frame(width: 80, height: 80)

                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(Color.fsTint)
            }
            .padding(.top, FSSpacing.sm)

            // Title & Subtitle
            VStack(spacing: FSSpacing.xs) {
                Text(titleText)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Color.fsLabel)
                    .multilineTextAlignment(.center)

                Text(subtitleText)
                    .font(.fsBody)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .padding(.horizontal, FSSpacing.md)
            }

            Spacer()

            // Buttons
            VStack(spacing: FSSpacing.sm) {
                // Primary CTA
                Button {
                    dismiss()
                    onSetup()
                } label: {
                    Label("הגדרת לו״ז", systemImage: "calendar.badge.plus")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.actionButtonVPadding)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                // Secondary dismiss
                Button {
                    dismiss()
                    onDismiss()
                } label: {
                    Text("אחר כך")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.fsSecondaryLabel)
                }
                .padding(.bottom, FSSpacing.sm)
            }
            .padding(.horizontal, FSSpacing.lg)
        }
        .padding(.horizontal, FSSpacing.md)
        .frame(maxWidth: .infinity)
        .background(Color.fsBackground)
        .presentationDetents([.medium])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(FSRadius.xl)
    }

    // MARK: - Text

    private var titleText: String {
        isFirstTime
            ? "הגדר את הלו״ז שלך"
            : "עדיין לא הגדרת לו״ז"
    }

    private var subtitleText: String {
        isFirstTime
            ? "כדי שהורים יוכלו למצוא ולהזמין אותך,\nהגדר את הזמינות שלך בלו״ז."
            : "הורים לא יכולים לראות מתי את/ה פנוי/ה.\nהגדר את הלו״ז כדי לקבל הזמנות."
    }
}

#Preview("First Time") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            AvailabilitySetupPromptView(
                isFirstTime: true,
                onSetup: {},
                onDismiss: {}
            )
        }
}

#Preview("Returning") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            AvailabilitySetupPromptView(
                isFirstTime: false,
                onSetup: {},
                onDismiss: {}
            )
        }
}

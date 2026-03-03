// PremiumLockedOverlay.swift
// Findsiter
//
// Reusable overlay shown on premium-only sections for non-subscribers.
// Displays a lock icon, feature name, and an upgrade button.

import SwiftUI

struct PremiumLockedOverlay: View {

    let featureName: String
    let icon: String
    let onUpgrade: () -> Void

    var body: some View {
        VStack(spacing: FSSpacing.md) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(Color.fsTertiaryLabel)

            Text(featureName)
                .font(.fsHeadline)
                .foregroundStyle(Color.fsSecondaryLabel)
                .multilineTextAlignment(.center)

            Button("שדרג למנוי") { onUpgrade() }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, FSSpacing.xl)
        .background(Color.fsSecondaryBackground)
        .cornerRadius(FSRadius.md)
    }
}

#Preview {
    PremiumLockedOverlay(
        featureName: "צפייה במי שמר אותך במועדפים",
        icon: "heart.text.square"
    ) {}
    .padding()
}

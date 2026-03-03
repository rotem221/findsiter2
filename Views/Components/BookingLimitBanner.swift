// BookingLimitBanner.swift
// Findsiter
//
// Warning banner shown on the sitter dashboard when the
// free-tier booking limit is approaching or reached.

import SwiftUI

struct BookingLimitBanner: View {

    let used: Int
    let limit: Int
    let onUpgrade: () -> Void

    private var remaining: Int { max(limit - used, 0) }

    var body: some View {
        HStack(spacing: FSSpacing.sm) {
            Image(systemName: remaining == 0 ? "lock.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(Color.fsWarning)

            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                if remaining == 0 {
                    Text("הגעת למגבלת התיאומים החודשית")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsLabel)
                } else {
                    Text("נותרו לך \(remaining) תיאומים החודש")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsLabel)
                }
                Text("שדרג למנוי לתיאומים ללא הגבלה")
                    .font(.fsCaption)
                    .foregroundStyle(Color.fsSecondaryLabel)
            }

            Spacer()

            Button("שדרג") { onUpgrade() }
                .font(.fsSubheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, FSSpacing.sm)
                .padding(.vertical, FSSpacing.xxs)
                .background(Color.fsTint)
                .clipShape(Capsule())
        }
        .padding(FSSpacing.md)
        .background(Color.fsWarning.opacity(0.1))
        .cornerRadius(FSRadius.md)
        .padding(.horizontal, FSSpacing.md)
    }
}

#Preview {
    VStack(spacing: 16) {
        BookingLimitBanner(used: 2, limit: 3) {}
        BookingLimitBanner(used: 3, limit: 3) {}
    }
}

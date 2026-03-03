// BannedUserView.swift
// Findsiter
//
// Full-screen blocking view shown when the user or their IP is banned.
// Supports both account bans and device/IP bans with different messaging.
// The user cannot dismiss this view — they can only contact support or log out.

import SwiftUI

struct BannedUserView: View {

    let banStatus: BanStatus
    let onRefresh: () async -> Void
    let onLogout: () async -> Void

    @State private var isRefreshing = false

    var body: some View {
        ZStack {
            Color.fsBackground.ignoresSafeArea()

            VStack(spacing: FSSpacing.lg) {
                Spacer()

                // Icon
                Image(systemName: banStatus.banType == .ip ? "wifi.slash" : "person.crop.circle.badge.xmark")
                    .font(.system(size: 64))
                    .foregroundStyle(Color.fsDestructive)
                    .symbolRenderingMode(.hierarchical)

                // Title
                Text(titleText)
                    .font(.fsLargeTitle)
                    .foregroundStyle(Color.fsLabel)
                    .multilineTextAlignment(.center)

                // Subtitle
                Text(subtitleText)
                    .font(.fsBody)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, FSSpacing.lg)

                // Reason
                if let reason = banStatus.reason, !reason.isEmpty {
                    VStack(spacing: FSSpacing.xs) {
                        Text("סיבה:")
                            .font(.fsSubheadline)
                            .foregroundStyle(Color.fsTertiaryLabel)
                        Text(reason)
                            .font(.fsBody)
                            .foregroundStyle(Color.fsSecondaryLabel)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, FSSpacing.xl)
                }

                // Duration
                if let remaining = banStatus.remainingTimeText {
                    HStack(spacing: FSSpacing.xs) {
                        Image(systemName: "clock")
                            .foregroundStyle(Color.fsWarning)
                        Text("זמן נותר: \(remaining)")
                            .font(.fsSubheadline)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                }

                Spacer()

                // Actions
                VStack(spacing: FSSpacing.sm) {
                    // Refresh button
                    Button {
                        Task {
                            isRefreshing = true
                            await onRefresh()
                            isRefreshing = false
                        }
                    } label: {
                        HStack {
                            if isRefreshing {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text("בדוק שוב")
                                .font(.fsHeadline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.actionButtonVPadding)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isRefreshing)

                    // Contact support
                    Button {
                        if let url = URL(string: "mailto:support@findsiter.com") {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Text("פנה לתמיכה")
                            .font(.fsHeadline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, FSSpacing.actionButtonVPadding)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    // Logout
                    Button(role: .destructive) {
                        Task { await onLogout() }
                    } label: {
                        Text("התנתק")
                            .font(.fsSubheadline)
                    }
                    .padding(.top, FSSpacing.xs)
                }
                .padding(.horizontal, FSSpacing.lg)
                .padding(.bottom, FSSpacing.xl)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .interactiveDismissDisabled()
    }

    // MARK: - Text

    private var titleText: String {
        banStatus.banType == .ip
            ? "המכשיר שלך נחסם"
            : "החשבון שלך הושעה"
    }

    private var subtitleText: String {
        banStatus.banType == .ip
            ? "המכשיר שלך נחסם מגישה לאפליקציה.\nאם אתה חושב שזו טעות, פנה לתמיכה."
            : "החשבון שלך הושעה עקב הפרת תנאי השימוש.\nאם אתה חושב שזו טעות, פנה לתמיכה."
    }
}

#Preview("User Ban") {
    BannedUserView(
        banStatus: BanStatus(
            isBanned: true,
            banType: .user,
            reason: "הפרת תנאי שימוש",
            expiresAt: Date().addingTimeInterval(86400 * 3),
            bannedAt: Date()
        ),
        onRefresh: {},
        onLogout: {}
    )
}

#Preview("IP Ban") {
    BannedUserView(
        banStatus: BanStatus(
            isBanned: true,
            banType: .ip,
            reason: nil,
            expiresAt: nil,
            bannedAt: Date()
        ),
        onRefresh: {},
        onLogout: {}
    )
}

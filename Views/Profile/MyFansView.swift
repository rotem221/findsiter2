// MyFansView.swift
// Findsiter
//
// Shows parents who favorited this sitter.
// Gated behind premium subscription — non-subscribers
// see a PremiumLockedOverlay prompting upgrade.

import SwiftUI

struct MyFansView: View {

    @Environment(SubscriptionManager.self) private var subscriptionManager
    @State private var favorites: [Favorite] = []
    @State private var isLoading = false
    @State private var showPaywall = false

    let sitterID: String

    private let repository = FavoriteRepository()

    var body: some View {
        Group {
            if subscriptionManager.isEntitled {
                fansContent
            } else {
                PremiumLockedOverlay(
                    featureName: "צפייה במי שמר אותך במועדפים",
                    icon: "heart.text.square"
                ) { showPaywall = true }
                .frame(maxHeight: .infinity)
            }
        }
        .navigationTitle("המעריצים שלי")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(isPresented: $showPaywall) { PaywallView() }
    }

    // MARK: - Content

    private var fansContent: some View {
        Group {
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if favorites.isEmpty {
                VStack(spacing: FSSpacing.sm) {
                    Image(systemName: "heart.slash")
                        .font(.system(size: 40))
                        .foregroundStyle(Color.fsTertiaryLabel)
                    Text("עדיין אין הורים ששמרו אותך")
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                    Text("כשהורים ישמרו את הפרופיל שלך כמועדף, הם יופיעו כאן.")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, FSSpacing.xl)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(favorites) { favorite in
                    fanRow(favorite)
                }
                .listStyle(.insetGrouped)
            }
        }
        .task {
            guard subscriptionManager.isEntitled else { return }
            await loadFans()
        }
    }

    // MARK: - Row

    private func fanRow(_ favorite: Favorite) -> some View {
        HStack(spacing: FSSpacing.sm) {
            // Avatar
            if let url = favorite.parentImageURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "person.circle.fill")
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
                .frame(width: 44, height: 44)
                .clipShape(Circle())
            } else {
                Image(systemName: "person.circle.fill")
                    .resizable()
                    .foregroundStyle(Color.fsTertiaryLabel)
                    .frame(width: 44, height: 44)
            }

            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                Text(favorite.parentName ?? "הורה")
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)

                if let city = favorite.parentCityDisplay {
                    Text(city)
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }
            }

            Spacer()

            if let dateStr = favorite.createdAt {
                Text(formattedDate(dateStr))
                    .font(.fsCaption)
                    .foregroundStyle(Color.fsTertiaryLabel)
            }
        }
        .padding(.vertical, FSSpacing.xxs)
    }

    // MARK: - Load

    private func loadFans() async {
        isLoading = true
        do {
            favorites = try await repository.fetchFavoritesBySitter(sitterID: sitterID)
        } catch {
            print("[MyFansView] Error: \(error)")
        }
        isLoading = false
    }

    // MARK: - Helpers

    private func formattedDate(_ iso: String) -> String {
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = isoFormatter.date(from: iso) else { return "" }

        let displayFormatter = DateFormatter()
        displayFormatter.locale = Locale(identifier: "he_IL")
        displayFormatter.dateFormat = "d בMMMM"
        return displayFormatter.string(from: date)
    }
}

#Preview {
    let sub = SubscriptionManager.shared
    let _ = sub.setDebugState(.subscribed(productID: "test", expirationDate: nil))

    NavigationStack {
        MyFansView(sitterID: "test")
            .environment(sub)
    }
}

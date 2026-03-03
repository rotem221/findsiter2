// ActiveSubscriptionSheet.swift
// Findsiter
//
// Displays active subscription details — plan type, expiration,
// features list, and "Manage Subscription" (Apple's native UI).
// Adapts to the entitlement source: StoreKit, DB webhook, or admin override.

import SwiftUI
import StoreKit

struct ActiveSubscriptionSheet: View {

    @Environment(SubscriptionManager.self) private var subscriptionManager
    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showPaywall = false

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: FSSpacing.lg) {
                    headerSection
                    cancelledBanner
                    detailsSection
                    featuresSection
                    actionsSection
                }
                .padding(.vertical, FSSpacing.lg)
            }
            .background(Color.fsGroupedBackground)
            .navigationTitle("פרטי מנוי")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") { dismiss() }
                }
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(spacing: FSSpacing.sm) {
            Image(systemName: isPremiumOverride ? "gift.fill" : "crown.fill")
                .font(.system(size: 48))
                .foregroundStyle(Color.fsTint)

            Text(headerTitle)
                .font(.fsLargeTitle)
                .foregroundStyle(Color.fsLabel)

            Text(headerSubtitle)
                .font(.fsSubheadline)
                .foregroundStyle(Color.fsSecondaryLabel)
                .multilineTextAlignment(.center)
                .padding(.horizontal, FSSpacing.lg)
        }
        .padding(.top, FSSpacing.xl)
    }

    // MARK: - Cancelled Banner

    @ViewBuilder
    private var cancelledBanner: some View {
        if isCancelled {
            HStack(spacing: FSSpacing.xs) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.white)
                VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                    Text("המנוי בוטל")
                        .font(.fsHeadline)
                        .foregroundStyle(.white)
                    if let endDate = effectiveEndDate {
                        Text("פעיל עד \(endDate.formatted(date: .abbreviated, time: .omitted))")
                            .font(.fsCaption)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                Spacer()
            }
            .padding(FSSpacing.md)
            .background(Color.orange, in: RoundedRectangle(cornerRadius: FSRadius.md))
            .padding(.horizontal, FSSpacing.md)
        }
    }

    // MARK: - Details

    private var detailsSection: some View {
        VStack(spacing: 0) {
            if let planName = planDisplayName {
                detailRow(icon: "creditcard.fill", title: "תוכנית", value: planName)
                Divider().padding(.leading, 52)
            }

            if let startDate = effectiveStartDate {
                detailRow(icon: "calendar", title: "תחילת מנוי", value: startDate.formatted(date: .abbreviated, time: .omitted))
                Divider().padding(.leading, 52)
            }

            if let endDate = effectiveEndDate {
                let label = isPremiumOverride ? "פג תוקף ב" : (isCancelled ? "פעיל עד" : "מתחדש ב")
                detailRow(icon: "calendar.badge.clock", title: label, value: endDate.formatted(date: .abbreviated, time: .omitted))
            }
        }
        .background(Color.fsSecondaryBackground)
        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
        .padding(.horizontal, FSSpacing.md)
    }

    private func detailRow(icon: String, title: String, value: String) -> some View {
        HStack(spacing: FSSpacing.sm) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(Color.fsTint)
                .frame(width: 28, height: 28)

            Text(title)
                .font(.fsBody)
                .foregroundStyle(Color.fsLabel)

            Spacer()

            Text(value)
                .font(.fsBody)
                .foregroundStyle(Color.fsSecondaryLabel)
        }
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.sm)
    }

    // MARK: - Features

    private var featuresSection: some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            Text("תכונות כלולות")
                .font(.fsHeadline)
                .foregroundStyle(Color.fsLabel)
                .padding(.horizontal, FSSpacing.md)

            VStack(spacing: 0) {
                if subscriptionManager.activeRole == .parent {
                    featureRow(icon: "infinity", text: "תיאומים ללא הגבלה עם בייביסיטרים")
                    Divider().padding(.leading, 52)
                    featureRow(icon: "person.badge.plus", text: "קבלת התראות על בייביסיטר חדש שנרשם באזור")
                    Divider().padding(.leading, 52)
                    featureRow(icon: "bell.badge.fill", text: "התראות על בייביסיטר שזמין באזורכם")
                    Divider().padding(.leading, 52)
                    featureRow(icon: "megaphone.fill", text: "פרסום חיפוש בייביסיטר — התראה לבייביסיטרים בסביבה")
                } else {
                    featureRow(icon: "infinity", text: "תיאומים ללא הגבלה עם הורים")
                    Divider().padding(.leading, 52)
                    featureRow(icon: "bell.badge.fill", text: "התראות על הורים מחפשים באזור")
                    Divider().padding(.leading, 52)
                    featureRow(icon: "bolt.fill", text: "פרסום זמינות מיידית להורים בסביבה")
                    Divider().padding(.leading, 52)
                    featureRow(icon: "heart.text.square", text: "צפייה במי שמר אותך במועדפים")
                    Divider().padding(.leading, 52)
                    featureRow(icon: "chart.bar.fill", text: "נתוני הכנסות מפורטים ויצוא PDF")
                }
            }
            .background(Color.fsSecondaryBackground)
            .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
            .padding(.horizontal, FSSpacing.md)
        }
    }

    private func featureRow(icon: String, text: String) -> some View {
        HStack(spacing: FSSpacing.sm) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundStyle(Color.fsTint)
                .frame(width: 28, height: 28)

            Text(text)
                .font(.fsBody)
                .foregroundStyle(Color.fsLabel)

            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.fsSuccess)
        }
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.xs)
    }

    // MARK: - Actions

    @ViewBuilder
    private var actionsSection: some View {
        VStack(spacing: FSSpacing.sm) {
            if isPremiumOverride {
                // Admin-granted — no manage button
                Text("מנוי זה הוענק על ידי צוות Findsiter")
                    .font(.fsFootnote)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, FSSpacing.lg)
            } else if isCancelled {
                // Cancelled — offer to re-subscribe
                Button {
                    showPaywall = true
                } label: {
                    Text("חדש מנוי")
                        .font(.fsHeadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.actionButtonVPadding)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal, FSSpacing.md)
            } else {
                // Active — show manage button
                Button {
                    openManageSubscriptions()
                } label: {
                    Text("נהל מנוי")
                        .font(.fsHeadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.actionButtonVPadding)
                }
                .buttonStyle(.bordered)
                .padding(.horizontal, FSSpacing.md)

                Text("ניהול המנוי, שינוי תוכנית או ביטול מתבצעים דרך Apple.")
                    .font(.fsCaption)
                    .foregroundStyle(Color.fsTertiaryLabel)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, FSSpacing.lg)
            }
        }
        .padding(.bottom, FSSpacing.lg)
    }

    // MARK: - Manage Subscriptions

    private func openManageSubscriptions() {
        #if os(iOS)
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first else { return }

        Task {
            do {
                try await AppStore.showManageSubscriptions(in: windowScene)
            } catch {
                print("[ActiveSubscriptionSheet] showManageSubscriptions failed: \(error)")
            }
        }
        #endif
    }

    // MARK: - Computed State

    /// The subscription is from an admin-granted override (not Apple).
    private var isPremiumOverride: Bool {
        subscriptionManager.premiumOverrideActive &&
        !subscriptionManager.dbSubscriptionActive &&
        subscriptionManager.subscriptionState != .subscribed(productID: "", expirationDate: nil)
    }

    /// The subscription has been cancelled but is still in its billing period.
    private var isCancelled: Bool {
        currentUser?.subscriptionCancelled == true
    }

    private var headerTitle: String {
        if isPremiumOverride { return "מנוי מתנה" }
        if isCancelled { return "מנוי בוטל" }
        return "מנוי פעיל"
    }

    private var headerSubtitle: String {
        if isPremiumOverride { return "גישה לכל התכונות המתקדמות" }
        if isCancelled { return "המנוי ישאר פעיל עד סוף תקופת החיוב" }
        return "גישה לכל התכונות המתקדמות"
    }

    /// Plan display name — from StoreKit product or DB field.
    private var planDisplayName: String? {
        if isPremiumOverride { return "מתנה" }
        // From StoreKit product
        if case .subscribed(let productID, _) = subscriptionManager.subscriptionState {
            if productID == SubscriptionManager.ProductID.sitterMonthly ||
               productID == SubscriptionManager.ProductID.parentMonthly { return "חודשי" }
            if productID == SubscriptionManager.ProductID.sitterYearly ||
               productID == SubscriptionManager.ProductID.parentYearly { return "שנתי" }
            return productID
        }
        // Fallback to DB
        return currentUser?.subscriptionPlanName
    }

    /// Start date — from DB.
    private var effectiveStartDate: Date? {
        currentUser?.parsedSubscriptionStartDate
    }

    /// End/renewal date — from StoreKit or DB.
    private var effectiveEndDate: Date? {
        if isPremiumOverride {
            return currentUser?.parsedPremiumOverrideUntil
        }
        if case .subscribed(_, let expiration) = subscriptionManager.subscriptionState {
            return expiration
        }
        return currentUser?.parsedSubscriptionEndDate
    }
}

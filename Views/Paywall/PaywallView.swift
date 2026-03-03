// PaywallView.swift
// Findsiter
//
// Presents subscription options (Monthly / Yearly) using StoreKit 2.
// Uses a native, HIG-compliant design with semantic colors.

import SwiftUI
import StoreKit

struct PaywallView: View {

    @Environment(SubscriptionManager.self) private var manager
    @Environment(\.dismiss) private var dismiss
    @State private var selectedProduct: Product?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: FSSpacing.lg) {
                    // Header
                    VStack(spacing: FSSpacing.sm) {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(Color.fsTint)

                        Text(manager.activeRole == .parent ? "מצא בייביסיטר בקלות" : "שדרג את הפרופיל שלך")
                            .font(.fsLargeTitle)
                            .foregroundStyle(Color.fsLabel)
                            .multilineTextAlignment(.center)

                        Text(manager.activeRole == .parent
                             ? "גישה לכל הכלים למציאת הבייביסיטר המושלם."
                             : "קבל יותר חשיפה, התאמה מועדפת וכלים מתקדמים.")
                            .font(.fsBody)
                            .foregroundStyle(Color.fsSecondaryLabel)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, FSSpacing.xl)

                    // Feature list (role-aware)
                    VStack(alignment: .leading, spacing: FSSpacing.sm) {
                        if manager.activeRole == .parent {
                            FeatureRow(icon: "infinity", text: "תיאומים ללא הגבלה עם בייביסיטרים")
                            FeatureRow(icon: "person.badge.plus", text: "קבלת התראות על בייביסיטר חדש שנרשם באזור")
                            FeatureRow(icon: "bell.badge.fill", text: "התראות על בייביסיטר שזמין באזורכם")
                            FeatureRow(icon: "megaphone.fill", text: "פרסום חיפוש בייביסיטר — התראה לבייביסיטרים בסביבה")
                        } else {
                            FeatureRow(icon: "infinity", text: "תיאומים ללא הגבלה עם הורים")
                            FeatureRow(icon: "bell.badge.fill", text: "התראות על הורים מחפשים באזור")
                            FeatureRow(icon: "bolt.fill", text: "פרסום זמינות מיידית להורים בסביבה")
                            FeatureRow(icon: "heart.text.square", text: "צפייה במי שמר אותך במועדפים")
                            FeatureRow(icon: "chart.bar.fill", text: "נתוני הכנסות מפורטים ויצוא PDF")
                        }
                    }
                    .padding(.horizontal, FSSpacing.md)

                    // Product cards
                    if manager.isLoading && manager.products.isEmpty {
                        ProgressView()
                            .padding()
                    } else {
                        VStack(spacing: FSSpacing.sm) {
                            ForEach(manager.products, id: \.id) { product in
                                ProductCard(
                                    product: product,
                                    isSelected: selectedProduct?.id == product.id
                                ) {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        selectedProduct = product
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, FSSpacing.md)
                    }

                    // Error
                    if let error = manager.errorMessage {
                        Text(error)
                            .font(.fsFootnote)
                            .foregroundStyle(Color.fsDestructive)
                            .multilineTextAlignment(.center)
                    }

                    // Subscribe button
                    Button {
                        guard let product = selectedProduct else { return }
                        Task {
                            let success = await manager.purchase(product)
                            if success { dismiss() }
                        }
                    } label: {
                        Group {
                            if manager.isLoading {
                                ProgressView()
                            } else {
                                Text("הירשם למנוי")
                            }
                        }
                        .font(.fsHeadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.actionButtonVPadding)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(selectedProduct == nil || manager.isLoading)
                    .padding(.horizontal, FSSpacing.md)

                    // Restore purchases
                    Button {
                        Task { await manager.restorePurchases() }
                    } label: {
                        Text("שחזר רכישות")
                            .font(.fsFootnote)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }

                    // Legal
                    Text("התשלום יחויב לחשבון Apple ID שלך. המנוי מתחדש אוטומטית אלא אם כן תבוטל לפחות 24 שעות לפני סיום התקופה הנוכחית.")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, FSSpacing.lg)
                        .padding(.bottom, FSSpacing.lg)
                }
            }
            .background(Color.fsBackground)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                // Pre-select yearly if available (best value).
                if selectedProduct == nil {
                    selectedProduct = manager.products.last
                }
            }
        }
    }
}

// MARK: - Feature Row

struct FeatureRow: View {
    let icon: String
    let text: String

    var body: some View {
        Label {
            Text(text)
                .font(.fsBody)
                .foregroundStyle(Color.fsLabel)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(Color.fsTint)
                .frame(width: 24)
        }
    }
}

// MARK: - Product Card

struct ProductCard: View {
    let product: Product
    let isSelected: Bool
    let onSelect: () -> Void

    private var isYearly: Bool {
        product.id == SubscriptionManager.ProductID.sitterYearly ||
        product.id == SubscriptionManager.ProductID.parentYearly
    }

    var body: some View {
        Button(action: onSelect) {
            HStack {
                VStack(alignment: .leading, spacing: FSSpacing.xxs) {
                    HStack(spacing: FSSpacing.xs) {
                        Text(product.displayName)
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsLabel)

                        if isYearly {
                            Text("הכי משתלם")
                                .font(.fsCaption)
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, FSSpacing.xs)
                                .padding(.vertical, FSSpacing.xxxs)
                                .background(Color.fsTint, in: Capsule())
                        }
                    }

                    Text(product.localizedPeriodPrice)
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.fsTint : Color.fsTertiaryLabel)
            }
            .padding(FSSpacing.md)
            .background(
                RoundedRectangle(cornerRadius: FSRadius.md)
                    .fill(Color.fsSecondaryBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: FSRadius.md)
                    .strokeBorder(isSelected ? Color.fsTint : Color.fsSeparator, lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    let manager = SubscriptionManager.shared
    let _ = manager.setDebugState(.notSubscribed, products: [])

    Text("Parent View")
        .sheet(isPresented: .constant(true)) {
            PaywallView()
                .environment(manager)
        }
}

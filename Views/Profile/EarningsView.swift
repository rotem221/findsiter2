// EarningsView.swift
// Findsiter
//
// Income dashboard for sitters — shows total earnings,
// monthly breakdown, and PDF/CSV export.
// Gated behind premium subscription.

import SwiftUI

struct EarningsView: View {

    @Environment(SubscriptionManager.self) private var subscriptionManager
    @State private var viewModel = EarningsViewModel()
    @State private var showPaywall = false
    @State private var showShareSheet = false
    @State private var exportURL: URL?

    let sitterID: String

    var body: some View {
        Group {
            if subscriptionManager.isEntitled {
                earningsContent
            } else {
                PremiumLockedOverlay(
                    featureName: "נתוני הכנסות מפורטים",
                    icon: "chart.bar.fill"
                ) { showPaywall = true }
                .frame(maxHeight: .infinity)
            }
        }
        .navigationTitle("הכנסות")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .sheet(isPresented: $showShareSheet) {
            if let url = exportURL {
                ShareSheet(activityItems: [url])
            }
        }
    }

    // MARK: - Content

    private var earningsContent: some View {
        ScrollView {
            VStack(spacing: FSSpacing.lg) {
                // Summary cards
                HStack(spacing: FSSpacing.md) {
                    StatsCard(
                        title: "סה״כ",
                        value: "₪\(Int(viewModel.totalAllTime))",
                        icon: "sheqelsign.circle.fill",
                        color: .fsSuccess
                    )
                    StatsCard(
                        title: "החודש",
                        value: "₪\(Int(viewModel.thisMonthEarning))",
                        icon: "calendar.circle.fill",
                        color: .fsTint
                    )
                }
                .padding(.horizontal, FSSpacing.md)

                // Monthly breakdown
                if !viewModel.monthlyEarnings.isEmpty {
                    VStack(alignment: .leading, spacing: FSSpacing.sm) {
                        Text("פירוט חודשי")
                            .font(.fsTitle)
                            .foregroundStyle(Color.fsLabel)
                            .padding(.horizontal, FSSpacing.md)

                        LazyVStack(spacing: FSSpacing.xs) {
                            ForEach(viewModel.monthlyEarnings) { month in
                                HStack {
                                    VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                                        Text(month.month)
                                            .font(.fsHeadline)
                                            .foregroundStyle(Color.fsLabel)
                                        Text("\(month.bookingCount) תיאומים")
                                            .font(.fsCaption)
                                            .foregroundStyle(Color.fsSecondaryLabel)
                                    }
                                    Spacer()
                                    Text("₪\(Int(month.total))")
                                        .font(.fsTitle)
                                        .foregroundStyle(Color.fsLabel)
                                }
                                .padding(FSSpacing.md)
                                .background(Color.fsSecondaryBackground)
                                .cornerRadius(FSRadius.md)
                            }
                        }
                        .padding(.horizontal, FSSpacing.md)
                    }
                } else if !viewModel.isLoading {
                    VStack(spacing: FSSpacing.sm) {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 40))
                            .foregroundStyle(Color.fsTertiaryLabel)
                        Text("עדיין אין נתוני הכנסות")
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, FSSpacing.xl)
                }

                // Export buttons
                if !viewModel.completedBookings.isEmpty {
                    VStack(spacing: FSSpacing.sm) {
                        Text("ייצוא נתונים")
                            .font(.fsTitle)
                            .foregroundStyle(Color.fsLabel)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: FSSpacing.md) {
                            Button {
                                exportURL = viewModel.exportPDF()
                                if exportURL != nil { showShareSheet = true }
                            } label: {
                                Label("ייצוא PDF", systemImage: "doc.text.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)

                            Button {
                                exportURL = viewModel.exportCSV()
                                if exportURL != nil { showShareSheet = true }
                            } label: {
                                Label("ייצוא CSV", systemImage: "tablecells.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.horizontal, FSSpacing.md)
                }
            }
            .padding(.vertical, FSSpacing.lg)
        }
        .background(Color.fsGroupedBackground)
        .overlay {
            if viewModel.isLoading {
                ProgressView()
            }
        }
        .task {
            await viewModel.loadEarnings(sitterID: sitterID)
        }
    }
}

#Preview {
    let sub = SubscriptionManager.shared
    let _ = sub.setDebugState(.subscribed(productID: "test", expirationDate: nil))

    NavigationStack {
        EarningsView(sitterID: "test")
            .environment(sub)
    }
}

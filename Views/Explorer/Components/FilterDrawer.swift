// FilterDrawer.swift
// Findsiter
//
// A bottom-sheet drawer that allows parents to filter babysitters
// by distance, price range, experience, and minimum rating.
// Follows the IL MAKIAGE UpdateDetailSheet pattern:
// NavigationStack → ScrollView → VStack(spacing:20) → sectionCard blocks.

import SwiftUI

struct FilterDrawer: View {
    @Bindable var viewModel: ExplorerViewModel
    @Environment(\.dismiss) private var dismiss

    private let experienceLevels = ["<1", "1-2", "3-5", "5+"]
    private let experienceLabels = ["פחות משנה", "1–2 שנים", "3–5 שנים", "5+ שנים"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // MARK: - Distance Section
                    sectionCard {
                        VStack(alignment: .leading, spacing: FSSpacing.sm) {
                            Label("מרחק ממיקומי", systemImage: "location.circle")
                                .font(.headline)
                                .foregroundStyle(Color.fsSecondaryLabel)

                            HStack(spacing: FSSpacing.xs) {
                                ForEach(ExplorerViewModel.distanceOptions, id: \.self) { km in
                                    let isSelected = viewModel.filterDistance == km
                                    Button {
                                        HapticManager.shared.selection()
                                        withAnimation(.spring(duration: 0.25)) {
                                            viewModel.filterDistance = isSelected ? nil : km
                                        }
                                    } label: {
                                        Text("\(Int(km)) ק״מ")
                                            .font(.system(size: 14, weight: .medium))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .frame(maxWidth: .infinity)
                                            .background(
                                                isSelected ? Color.fsTint : Color.fsTertiaryFill,
                                                in: RoundedRectangle(cornerRadius: 10)
                                            )
                                            .foregroundStyle(isSelected ? .white : Color.fsLabel)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if viewModel.userLocation == nil {
                                Label("יש לאשר גישה למיקום כדי לסנן לפי מרחק", systemImage: "location.slash")
                                    .font(.fsCaption)
                                    .foregroundStyle(Color.fsSecondaryLabel)
                            }
                        }
                    }

                    // MARK: - Price Section
                    sectionCard {
                        VStack(alignment: .leading, spacing: FSSpacing.sm) {
                            Label("מחיר לשעה", systemImage: "sheqelsign.circle")
                                .font(.headline)
                                .foregroundStyle(Color.fsSecondaryLabel)

                            HStack {
                                Text("₪\(Int(viewModel.filterMinPrice))")
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.fsTint)
                                Spacer()
                                Text("₪\(Int(viewModel.filterMaxPrice))")
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.fsTint)
                            }

                            Slider(value: $viewModel.filterMaxPrice, in: 0...200, step: 5)
                                .tint(Color.fsTint)

                            HStack {
                                Text("₪0")
                                Spacer()
                                Text("₪200+")
                            }
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsTertiaryLabel)
                        }
                    }

                    // MARK: - Experience Section
                    sectionCard {
                        VStack(alignment: .leading, spacing: FSSpacing.sm) {
                            Label("ניסיון (בשנים)", systemImage: "briefcase")
                                .font(.headline)
                                .foregroundStyle(Color.fsSecondaryLabel)

                            HStack(spacing: FSSpacing.xs) {
                                ForEach(Array(zip(experienceLevels, experienceLabels)), id: \.0) { level, label in
                                    let isSelected = viewModel.filterExperience == level
                                    Button {
                                        HapticManager.shared.selection()
                                        withAnimation(.spring(duration: 0.25)) {
                                            viewModel.filterExperience = isSelected ? nil : level
                                        }
                                    } label: {
                                        VStack(spacing: 2) {
                                            Text(level)
                                                .font(.system(size: 15, weight: .semibold))
                                            Text(label)
                                                .font(.system(size: 10))
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                        .frame(maxWidth: .infinity)
                                        .background(
                                            isSelected ? Color.fsTint : Color.fsTertiaryFill,
                                            in: RoundedRectangle(cornerRadius: 10)
                                        )
                                        .foregroundStyle(isSelected ? .white : Color.fsLabel)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // MARK: - Rating Section
                    sectionCard {
                        VStack(alignment: .leading, spacing: FSSpacing.sm) {
                            Label("דירוג מינימלי", systemImage: "star.circle")
                                .font(.headline)
                                .foregroundStyle(Color.fsSecondaryLabel)

                            HStack {
                                HStack(spacing: 3) {
                                    ForEach(1...5, id: \.self) { star in
                                        Image(systemName: Double(star) <= viewModel.filterMinRating ? "star.fill" : "star")
                                            .font(.system(size: 16))
                                            .foregroundStyle(Double(star) <= viewModel.filterMinRating ? .orange : Color.fsTertiaryLabel)
                                    }
                                }
                                Spacer()
                                if viewModel.filterMinRating > 0 {
                                    Text("\(String(format: "%.1f", viewModel.filterMinRating))+")
                                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                                        .foregroundStyle(Color.fsTint)
                                } else {
                                    Text("הכל")
                                        .font(.system(size: 14))
                                        .foregroundStyle(Color.fsSecondaryLabel)
                                }
                            }

                            Slider(value: $viewModel.filterMinRating, in: 0...5, step: 0.5)
                                .tint(.orange)
                        }
                    }

                    Spacer()
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("סינון")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("איפוס") {
                        HapticManager.shared.impact(.light)
                        withAnimation { viewModel.resetFilters() }
                    }
                    .foregroundStyle(Color.fsTint)
                    .disabled(!viewModel.hasActiveFilters)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("סגור") {
                        dismiss()
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    HapticManager.shared.impact(.medium)
                    dismiss()
                } label: {
                    Text(resultCountLabel)
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.fsTint, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, FSSpacing.lg)
                .padding(.vertical, FSSpacing.sm)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    /// Card wrapper matching IL MAKIAGE update detail sheet style
    private func sectionCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var resultCountLabel: String {
        let count = viewModel.filteredSitters.count
        return "הצג \(count) תוצאות"
    }
}

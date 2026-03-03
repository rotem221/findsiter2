// OnboardingComponents.swift
// Findsiter
//
// Reusable UI components for the onboarding stepper views.

import SwiftUI

// MARK: - Onboarding Text Field

struct OnboardingTextField: View {
    let icon: String
    let title: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var autocapitalization: Bool = true
    var disabled: Bool = false
    /// When true, the field background is tinted red to indicate a validation error.
    var hasError: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: FSSpacing.xs) {
            HStack {
                Label(title, systemImage: icon)
                
                if disabled {
                    Spacer()
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }
            }
            .font(.fsSubheadline)
            .foregroundStyle(Color.fsSecondaryLabel)

            TextField(title, text: $text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(autocapitalization ? .words : .never)
                .font(.fsBody)
                .foregroundStyle(Color.fsLabel)
                .padding(.horizontal, FSSpacing.md)
                .padding(.vertical, FSSpacing.sm)
                .background(hasError ? Color.fsDestructive.opacity(0.2) : Color.fsSecondaryBackground)
                .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                .disabled(disabled)
                .opacity(disabled ? 0.7 : 1)
        }
        .padding(.horizontal, FSSpacing.lg)
    }
}

// MARK: - City Picker

struct CityPickerView: View {
    @Binding var selectedCity: String
    @State private var searchText = ""
    @State private var isExpanded = false

    /// Sorted Hebrew city names for the picker.
    private let cities: [(slug: String, hebrew: String)] = {
        CityGeocoder.slugToHebrew.map { ($0.key, $0.value) }
            .sorted { $0.1 < $1.1 }
    }()

    private var filteredCities: [(slug: String, hebrew: String)] {
        if searchText.isEmpty { return cities }
        return cities.filter { $0.hebrew.contains(searchText) || $0.slug.contains(searchText.lowercased()) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Search / display field
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack {
                    Text(selectedCity.isEmpty ? "בחר עיר" : CityGeocoder.hebrewName(for: selectedCity))
                        .font(.fsBody)
                        .foregroundStyle(selectedCity.isEmpty ? Color.fsTertiaryLabel : Color.fsLabel)
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.fsSecondaryLabel)
                }
                .padding(.horizontal, FSSpacing.md)
                .padding(.vertical, FSSpacing.sm)
                .background(Color.fsSecondaryBackground)
                .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: 0) {
                    // Search
                    HStack(spacing: FSSpacing.xs) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Color.fsTertiaryLabel)
                        TextField("חפש עיר...", text: $searchText)
                            .font(.fsBody)
                            .textInputAutocapitalization(.never)
                    }
                    .padding(.horizontal, FSSpacing.sm)
                    .padding(.vertical, FSSpacing.xs)

                    Divider()

                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(filteredCities, id: \.slug) { city in
                                Button {
                                    selectedCity = city.slug
                                    isExpanded = false
                                    searchText = ""
                                } label: {
                                    HStack {
                                        Text(city.hebrew)
                                            .font(.fsBody)
                                            .foregroundStyle(selectedCity == city.slug ? Color.fsTint : Color.fsLabel)
                                        Spacer()
                                        if selectedCity == city.slug {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(Color.fsTint)
                                        }
                                    }
                                    .padding(.horizontal, FSSpacing.md)
                                    .padding(.vertical, FSSpacing.xs)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 200)
                }
                .background(Color.fsSecondaryBackground)
                .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                .fsShadow(.card)
                .padding(.top, FSSpacing.xxs)
            }
        }
    }
}

// MARK: - Kid Form Card

struct KidFormCard: View {
    @Binding var kid: KidFormData
    let index: Int
    let onRemove: () -> Void
    let showRemove: Bool
    /// When true, the card background is tinted red to indicate a validation error.
    var hasError: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            // Header
            HStack {
                Label("ילד/ה \(index + 1)", systemImage: "figure.child")
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)
                Spacer()
                if showRemove {
                    Button(action: onRemove) {
                        Image(systemName: "trash")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.fsDestructive)
                    }
                }
            }

            // Name
            TextField("שם הילד/ה", text: $kid.name)
                .font(.fsBody)
                .padding(.horizontal, FSSpacing.md)
                .padding(.vertical, FSSpacing.xs)
                .background(hasError ? Color.fsDestructive.opacity(0.2) : Color.fsSecondaryBackground)
                .clipShape(RoundedRectangle(cornerRadius: FSRadius.sm))

            // Birthdate → Age
            HStack {
                Text("תאריך לידה:")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)

                DatePicker(
                    "",
                    selection: Binding(
                        get: { kid.birthdate ?? Date() },
                        set: {
                            kid.birthdate = $0
                            kid.updateAgeFromBirthdate()
                        }
                    ),
                    in: ...Date(),
                    displayedComponents: .date
                )
                .datePickerStyle(.compact)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "he"))

                if !kid.age.isEmpty {
                    Text("(\(kid.age))")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
            }

            // Gender
            Picker("מין", selection: $kid.gender) {
                Text("בחר/י").tag(String?.none)
                Text("זכר").tag(String?("male"))
                Text("נקבה").tag(String?("female"))
                Text("מעדיפ/ה לא לציין").tag(String?("prefer_not_to_say"))
            }
            .pickerStyle(.segmented)

            // Allergies
            TextField("אלרגיות (אופציונלי)", text: $kid.allergies)
                .font(.fsBody)
                .padding(.horizontal, FSSpacing.md)
                .padding(.vertical, FSSpacing.xs)
                .background(Color.fsSecondaryBackground)
                .clipShape(RoundedRectangle(cornerRadius: FSRadius.sm))
                .padding(.bottom, FSSpacing.xs)

        }
        .padding(FSSpacing.md)
        .background(hasError ? Color.fsDestructive.opacity(0.15) : Color.fsSecondaryBackground)
        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
        .padding(.horizontal, FSSpacing.lg)
    }
}


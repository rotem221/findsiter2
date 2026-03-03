// NearbyAvailableSittersView.swift
// Findsiter
//
// Sheet showing sitters who are currently broadcasting "instant availability"
// near the parent. Uses InstantAvailabilityRepository to load data.
// Tapping a sitter opens SitterDetailSheet.

import SwiftUI

struct NearbyAvailableSittersView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var availableSitters: [InstantAvailability] = []
    @State private var isLoading = true
    @State private var selectedSitter: AppUser?

    private let repository: InstantAvailabilityRepositoryProtocol = InstantAvailabilityRepository()
    private let sitterRepository = SitterRepository()

    private var currentUser: AppUser? {
        if case .signedIn(let user) = authViewModel.state { return user }
        return nil
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if availableSitters.isEmpty {
                    emptyState
                } else {
                    sittersList
                }
            }
            .background(Color.fsGroupedBackground)
            .navigationTitle("בייביסיטרים זמינים")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") { dismiss() }
                }
            }
            .task {
                await loadAvailableSitters()
            }
            .sheet(item: $selectedSitter) { sitter in
                SitterDetailSheet(sitter: sitter)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: FSSpacing.md) {
            Image(systemName: "bolt.slash")
                .font(.system(size: 48))
                .foregroundStyle(Color.fsTertiaryLabel)

            Text("אין בייביסיטרים זמינים כעת")
                .font(.fsTitle)
                .foregroundStyle(Color.fsLabel)

            Text("כשבייביסיטר יפרסם זמינות באזורך, הוא יופיע כאן")
                .font(.fsSubheadline)
                .foregroundStyle(Color.fsSecondaryLabel)
                .multilineTextAlignment(.center)
                .padding(.horizontal, FSSpacing.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Sitters List

    private var sittersList: some View {
        List {
            ForEach(availableSitters) { sitter in
                sitterRow(sitter)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        Task {
                            if let fullSitter = try? await sitterRepository.fetchSitter(id: sitter.sitterID) {
                                selectedSitter = fullSitter
                            }
                        }
                    }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        #endif
        .refreshable {
            await loadAvailableSitters()
        }
    }

    // MARK: - Sitter Row

    private func sitterRow(_ availability: InstantAvailability) -> some View {
        HStack(spacing: FSSpacing.sm) {
            // Avatar
            ZStack {
                Circle()
                    .fill(Color.fsTertiaryFill)
                    .frame(width: 48, height: 48)

                if let url = availability.sitterImageURL {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        default:
                            AvatarPlaceholder(size: 48)
                        }
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(Circle())
                } else {
                    AvatarPlaceholder(size: 48)
                }
            }

            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                // Name + rating
                HStack(spacing: FSSpacing.xs) {
                    Text(availability.sitterName ?? "בייביסיטר")
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsLabel)

                    if let rating = availability.sitterRating, rating > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.fsWarning)
                            Text(String(format: "%.1f", rating))
                                .font(.fsCaption)
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                    }
                }

                // City + remaining time
                HStack(spacing: FSSpacing.xs) {
                    if let city = availability.city, !city.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 10))
                            Text(CityGeocoder.hebrewName(for: city))
                                .font(.fsCaption)
                        }
                        .foregroundStyle(Color.fsTertiaryLabel)
                    }

                    if let minutes = availability.remainingMinutes {
                        HStack(spacing: 3) {
                            Image(systemName: "clock")
                                .font(.system(size: 10))
                            Text("עוד \(minutes) דק׳")
                                .font(.fsCaption)
                        }
                        .foregroundStyle(Color.fsSuccess)
                    }
                }

                // Message
                if let message = availability.message, !message.isEmpty {
                    Text(message)
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .lineLimit(1)
                }
            }

            Spacer()

            Image(systemName: "chevron.left")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.fsTertiaryLabel)
        }
        .padding(.vertical, FSSpacing.xxs)
    }

    // MARK: - Load Data

    private func loadAvailableSitters() async {
        isLoading = true

        do {
            // Pass nil — show all active broadcasts regardless of city
            availableSitters = try await repository.fetchActive(city: nil)
        } catch {
            print("[NearbyAvailableSitters] Failed to load: \(error)")
        }

        isLoading = false
    }
}

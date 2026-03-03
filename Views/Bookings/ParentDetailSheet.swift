// ParentDetailSheet.swift
// Findsiter
//
// Read-only profile sheet for viewing a parent's details
// from the booking context. Shows name, photo, city, kids,
// and reviews they gave. Follows the SitterDetailSheet pattern.

import SwiftUI

struct ParentDetailSheet: View {
    let parent: AppUser

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var kids: [Kid] = []
    @State private var reviews: [Review] = []
    @State private var showProfileImage = false
    @State private var isOpeningChat = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: FSSpacing.lg) {
                // MARK: - Top bar
                HStack {
                    Spacer()
                    Menu {
                        Button {
                            openChat()
                        } label: {
                            Label("שליחת הודעה", systemImage: "message.fill")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title2)
                            .foregroundStyle(Color.fsTint)
                    }
                }
                .padding(.horizontal, 4)

                // MARK: - Avatar
                ZStack(alignment: .bottom) {
                    ZStack {
                        Circle()
                            .fill(Color.fsTertiaryFill)
                            .frame(width: 120, height: 120)
                        if let url = parent.profileImageURL {
                            AsyncImage(url: url) { image in
                                image
                                    .resizable()
                                    .scaledToFill()
                            } placeholder: {
                                AvatarPlaceholder(size: 114)
                            }
                            .frame(width: 114, height: 114)
                            .clipShape(Circle())
                        } else {
                            AvatarPlaceholder(size: 114)
                        }
                    }
                    if let rating = parent.rating, rating > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                            Text(String(format: "%.1f", rating))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.fsLabel)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Color.fsSeparator, lineWidth: 0.5)
                        )
                        .shadow(color: .black.opacity(0.1), radius: 3, x: 0, y: 2)
                        .offset(y: 10)
                    }
                }
                .padding(.bottom, (parent.rating ?? 0) > 0 ? 6 : 0)
                .onTapGesture {
                    if parent.profileImageURL != nil {
                        showProfileImage = true
                    }
                }

                // MARK: - Name
                Text(parent.name)
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)

                // MARK: - Stats row
                HStack(spacing: FSSpacing.xl) {
                    if let city = parent.city, !city.isEmpty {
                        StatView(value: city, label: "עיר", icon: "mappin")
                    }
                    if !kids.isEmpty {
                        StatView(value: "\(kids.count)", label: "ילדים", icon: "figure.2.and.child.holdinghands")
                    }
                    if let count = parent.reviewCount, count > 0 {
                        StatView(value: "\(count)", label: "ביקורות", icon: "star.bubble")
                    }
                }

                // MARK: - Kids Section
                if !kids.isEmpty {
                    VStack(alignment: .leading, spacing: FSSpacing.xs) {
                        Text("ילדים")
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsLabel)

                        ForEach(kids) { kid in
                            HStack(spacing: FSSpacing.sm) {
                                Image(systemName: kid.gender == "male" ? "figure.stand" : kid.gender == "female" ? "figure.stand.dress" : "figure.stand")
                                    .font(.system(size: 16))
                                    .foregroundStyle(Color.fsTint)
                                    .frame(width: 24)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(kid.displayName)
                                        .font(.fsBody)
                                        .foregroundStyle(Color.fsLabel)

                                    if let allergies = kid.allergies, !allergies.isEmpty {
                                        HStack(spacing: 4) {
                                            Image(systemName: "exclamationmark.triangle.fill")
                                                .font(.system(size: 10))
                                                .foregroundStyle(.orange)
                                            Text(allergies)
                                                .font(.fsCaption)
                                                .foregroundStyle(Color.fsSecondaryLabel)
                                        }
                                    }
                                }

                                Spacer()
                            }
                            .padding(FSSpacing.sm)
                            .background(Color.fsTertiaryFill, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // MARK: - Reviews Section
                if !reviews.isEmpty {
                    VStack(alignment: .leading, spacing: FSSpacing.sm) {
                        Text("ביקורות שנתנו")
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsLabel)

                        ForEach(reviews) { review in
                            VStack(alignment: .leading, spacing: FSSpacing.xxs) {
                                HStack {
                                    HStack(spacing: 2) {
                                        ForEach(1...5, id: \.self) { star in
                                            Image(systemName: star <= review.rating ? "star.fill" : "star")
                                                .font(.system(size: 11))
                                                .foregroundStyle(star <= review.rating ? .orange : Color.fsTertiaryLabel)
                                        }
                                    }
                                    Spacer()
                                    if let date = review.formattedDate {
                                        Text(date)
                                            .font(.fsCaption)
                                            .foregroundStyle(Color.fsTertiaryLabel)
                                    }
                                }

                                if let sitterName = review.sitterName {
                                    Text("על \(sitterName)")
                                        .font(.fsCaption)
                                        .foregroundStyle(Color.fsSecondaryLabel)
                                }

                                if let comment = review.comment, !comment.isEmpty {
                                    Text(comment)
                                        .font(.fsBody)
                                        .foregroundStyle(Color.fsLabel)
                                }
                            }
                            .padding(FSSpacing.sm)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.fsTertiaryFill, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(FSSpacing.lg)
        }
        .background(Color.clear)
        .environment(\.layoutDirection, .rightToLeft)
        .task {
            await loadData()
        }
        .fullScreenCover(isPresented: $showProfileImage) {
            if let url = parent.profileImageURL {
                ProfileImageViewer(imageURL: url)
            }
        }
    }

    // MARK: - Data Loading

    @MainActor
    private func loadData() async {
        // Fetch kids
        do {
            let client = SupabaseClientFactory.shared
            kids = try await client
                .from("kids")
                .select()
                .eq("parent_id", value: parent.id)
                .execute()
                .value
        } catch {
            print("[ParentDetailSheet] Error fetching kids: \(error)")
        }

        // Fetch reviews this parent has written
        do {
            let reviewRepo = ReviewRepository()
            reviews = try await reviewRepo.fetchReviewsByParent(parentID: parent.id)
        } catch {
            print("[ParentDetailSheet] Error fetching reviews: \(error)")
        }
    }

    // MARK: - Chat

    private func openChat() {
        guard case .signedIn(let currentUser) = authViewModel.state else { return }
        isOpeningChat = true
        Task {
            do {
                let repo = ChatRepository()
                let chat = try await repo.getOrCreateChat(parentID: parent.id, sitterID: currentUser.id)
                await MainActor.run {
                    authViewModel.activeChatID = chat.id
                    dismiss()
                }
            } catch {
                print("[ParentDetailSheet] Error opening chat: \(error)")
            }
            await MainActor.run { isOpeningChat = false }
        }
    }
}

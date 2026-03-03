// RatingPopupView.swift
// Findsiter
//
// A popup overlay for parents to rate a babysitter after a completed booking.
// Apple-style design with interactive star rating, optional comment, and submit.

import SwiftUI

struct RatingPopupView: View {

    let booking: Booking
    let onSubmit: (Int, String?) async -> Void
    let onDismiss: () -> Void

    @State private var selectedRating: Int = 0
    @State private var comment: String = ""
    @State private var isSubmitting = false
    @State private var showThankYou = false
    @FocusState private var isCommentFocused: Bool

    // Haptic feedback
    private let impactLight = UIImpactFeedbackGenerator(style: .light)
    private let notificationFeedback = UINotificationFeedbackGenerator()

    private var sitterName: String {
        booking.sitterName ?? "הבייביסיטר"
    }

    var body: some View {
        ZStack {
            // Dimmed background
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {
                    if !isSubmitting {
                        onDismiss()
                    }
                }

            // Popup card
            if showThankYou {
                thankYouCard
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            } else {
                ratingCard
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: showThankYou)
    }

    // MARK: - Rating Card

    private var ratingCard: some View {
        VStack(spacing: FSSpacing.lg) {
            // Header
            VStack(spacing: FSSpacing.sm) {
                // Sitter avatar
                ZStack {
                    Circle()
                        .fill(Color.fsTertiaryFill)
                        .frame(width: 64, height: 64)

                    if let url = booking.sitterImageURL {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().scaledToFill()
                            default:
                                Image(systemName: "person.badge.shield.checkmark")
                                    .font(.system(size: 24))
                                    .foregroundStyle(Color.fsSecondaryLabel)
                            }
                        }
                        .frame(width: 64, height: 64)
                        .clipShape(Circle())
                    } else {
                        Image(systemName: "person.badge.shield.checkmark")
                            .font(.system(size: 24))
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                }

                Text("איך היה עם \(sitterName)?")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.fsLabel)
                    .multilineTextAlignment(.center)

                Text("הדירוג שלך עוזר להורים אחרים")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
            }

            // Stars
            starsRow
                .padding(.vertical, FSSpacing.xs)

            // Comment field
            VStack(alignment: .leading, spacing: FSSpacing.xxs) {
                Text("תגובה (אופציונלי)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.fsTertiaryLabel)

                TextField("ספר על החוויה...", text: $comment, axis: .vertical)
                    .font(.fsBody)
                    .lineLimit(3...5)
                    .focused($isCommentFocused)
                    .padding(FSSpacing.sm)
                    .background(Color.fsTertiaryFill, in: RoundedRectangle(cornerRadius: FSRadius.sm))
            }

            // Action buttons
            VStack(spacing: FSSpacing.xs) {
                Button {
                    Task { await submitRating() }
                } label: {
                    Group {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text("שלח דירוג")
                                .font(.system(size: 17, weight: .semibold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(selectedRating == 0 || isSubmitting)

                Button {
                    onDismiss()
                } label: {
                    Text("אולי אחר כך")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.fsSecondaryLabel)
                }
                .disabled(isSubmitting)
            }
        }
        .padding(FSSpacing.lg)
        .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: FSRadius.xl))
        .fsShadow(.elevated)
        .padding(.horizontal, FSSpacing.xl)
    }

    // MARK: - Stars Row

    private var starsRow: some View {
        HStack(spacing: FSSpacing.sm) {
            ForEach(1...5, id: \.self) { star in
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) {
                        selectedRating = star
                    }
                    impactLight.impactOccurred()
                } label: {
                    Image(systemName: star <= selectedRating ? "star.fill" : "star")
                        .font(.system(size: 36))
                        .foregroundStyle(
                            star <= selectedRating ? Color.fsWarning : Color.fsTertiaryFill
                        )
                        .scaleEffect(star <= selectedRating ? 1.1 : 1.0)
                        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: selectedRating)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(star) כוכבים")
            }
        }
    }

    // MARK: - Thank You Card

    private var thankYouCard: some View {
        VStack(spacing: FSSpacing.lg) {
            Image(systemName: "heart.fill")
                .font(.system(size: 48))
                .foregroundStyle(Color.fsTint)
                .symbolEffect(.bounce, value: showThankYou)

            VStack(spacing: FSSpacing.xs) {
                Text("תודה על הדירוג!")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Color.fsLabel)

                Text("הדירוג שלך עוזר לשפר את השירות")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(FSSpacing.xl)
        .background(Color.fsBackground, in: RoundedRectangle(cornerRadius: FSRadius.xl))
        .fsShadow(.elevated)
        .padding(.horizontal, FSSpacing.xl)
        .onAppear {
            // Auto-dismiss after 1.5 seconds
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                onDismiss()
            }
        }
    }

    // MARK: - Submit

    private func submitRating() async {
        guard selectedRating > 0 else { return }
        isCommentFocused = false
        isSubmitting = true

        await onSubmit(selectedRating, comment.isEmpty ? nil : comment.trimmingCharacters(in: .whitespacesAndNewlines))

        isSubmitting = false
        notificationFeedback.notificationOccurred(.success)

        withAnimation {
            showThankYou = true
        }
    }
}

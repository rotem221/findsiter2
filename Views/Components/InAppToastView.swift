// InAppToastView.swift
// Findsiter
//
// Apple-style in-app notification banner that slides in from the top.
// Mimics the native iOS notification banner with profile image,
// floating type icon, title, and message.

import SwiftUI

struct InAppToastOverlay: View {

    @Environment(ToastManager.self) private var toastManager

    var body: some View {
        VStack {
            if let toast = toastManager.currentToast {
                InAppToastView(toast: toast)
                    .padding(.horizontal, FSSpacing.md)
                    .transition(
                        .move(edge: .top)
                        .combined(with: .opacity)
                    )
                    .onTapGesture {
                        toastManager.handleTap(toast)
                    }
                    .gesture(
                        DragGesture(minimumDistance: 10)
                            .onEnded { value in
                                if value.translation.height < -20 {
                                    toastManager.dismiss()
                                }
                            }
                    )
                    .id(toast.id)
            }
            Spacer()
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: toastManager.currentToast?.id)
        .allowsHitTesting(toastManager.currentToast != nil)
    }
}

// MARK: - Toast Banner View

struct InAppToastView: View {

    let toast: InAppToast

    var body: some View {
        HStack(spacing: FSSpacing.sm) {
            // Avatar with floating type icon
            ZStack(alignment: .bottomTrailing) {
                // Profile image
                if let url = toast.profileImageURL {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            placeholderAvatar
                        }
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())
                } else {
                    placeholderAvatar
                }

                // Floating type icon
                Circle()
                    .fill(toast.type.iconColor)
                    .frame(width: 18, height: 18)
                    .overlay(
                        Image(systemName: toast.type.iconName)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                    )
                    .overlay(
                        Circle()
                            .stroke(Color(.systemBackground), lineWidth: 2)
                    )
                    .offset(x: 3, y: 3)
            }

            // Text content
            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                Text(toast.title)
                    .font(.fsSubheadline.weight(.semibold))
                    .foregroundStyle(Color.fsLabel)
                    .lineLimit(1)

                Text(toast.message)
                    .font(.fsCaption)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            // Timestamp
            Text("עכשיו")
                .font(.system(size: 11))
                .foregroundStyle(Color.fsTertiaryLabel)
        }
        .padding(FSSpacing.sm)
        .background(
            RoundedRectangle(cornerRadius: FSRadius.lg)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.12), radius: 16, x: 0, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: FSRadius.lg)
                .stroke(Color.fsSeparator.opacity(0.3), lineWidth: 0.5)
        )
    }

    private var placeholderAvatar: some View {
        AvatarPlaceholder(size: 40)
    }
}

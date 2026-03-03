// AvatarPlaceholder.swift
// Findsiter
//
// Reusable mascot-based placeholder for when no profile image is available.
// Shows the GhostMascot asset inside a filled circle, scaled to fit any size.

import SwiftUI

struct AvatarPlaceholder: View {

    let size: CGFloat

    var body: some View {
        Circle()
            .fill(Color.fsTertiaryFill)
            .frame(width: size, height: size)
            .overlay {
                Image("GhostMascot")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 0.7, height: size * 0.7)
                    .clipShape(Circle())
            }
    }
}

#Preview {
    VStack(spacing: 20) {
        AvatarPlaceholder(size: 120)
        AvatarPlaceholder(size: 72)
        AvatarPlaceholder(size: 48)
        AvatarPlaceholder(size: 28)
    }
}

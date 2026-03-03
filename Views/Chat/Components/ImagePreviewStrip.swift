// ImagePreviewStrip.swift
// Findsiter
//
// Horizontal strip above the input bar showing selected images
// before sending. Each thumbnail has an "X" remove button.

import SwiftUI

struct ImagePreviewStrip: View {
    @Binding var images: [UIImage]
    /// How many more images the user can send (global quota remaining).
    var remainingQuota: Int = ChatMediaUploader.maxImagesPerUser

    /// Effective max per batch: min of 5 and remaining quota.
    private var effectiveMax: Int {
        min(5, remainingQuota)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: FSSpacing.xs) {
                    ForEach(images.indices, id: \.self) { index in
                        ZStack(alignment: .topTrailing) {
                            Image(uiImage: images[index])
                                .resizable()
                                .scaledToFill()
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: FSRadius.sm))

                            // Remove button
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    if index < images.count {
                                        images.remove(at: index)
                                    }
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(.white)
                                    .background(Circle().fill(Color.black.opacity(0.5)))
                            }
                            .offset(x: 4, y: -4)
                        }
                    }

                    // Counter
                    if !images.isEmpty {
                        Text("\(images.count)/\(effectiveMax)")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsSecondaryLabel)
                            .padding(.horizontal, FSSpacing.xs)
                    }
                }
                .padding(.horizontal, FSSpacing.md)
                .padding(.vertical, FSSpacing.xs)
            }

            Divider()
        }
    }
}

// FullScreenImageViewer.swift
// Findsiter
//
// Full-screen image viewer with swipe between images,
// pinch-to-zoom, and drag-to-dismiss.

import SwiftUI

struct FullScreenImageViewer: View {
    let imageURLs: [URL]
    @Binding var selectedIndex: Int
    @Environment(\.dismiss) private var dismiss

    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0

    var body: some View {
        ZStack {
            // Dark background
            Color.black.ignoresSafeArea()

            // Paging image viewer
            TabView(selection: $selectedIndex) {
                ForEach(imageURLs.indices, id: \.self) { index in
                    zoomableImage(url: imageURLs[index])
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: imageURLs.count > 1 ? .automatic : .never))

            // Close button
            VStack {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .foregroundStyle(.white.opacity(0.8))
                            .padding()
                    }
                }
                Spacer()

                // Page counter
                if imageURLs.count > 1 {
                    Text("\(selectedIndex + 1) / \(imageURLs.count)")
                        .font(.fsCaption)
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.bottom, FSSpacing.lg)
                }
            }
        }
        .statusBarHidden(true)
    }

    private func zoomableImage(url: URL) -> some View {
        CachedAsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                scale = lastScale * value
                            }
                            .onEnded { value in
                                lastScale = scale
                                // Snap back if too small
                                if scale < 1.0 {
                                    withAnimation(.spring(response: 0.3)) {
                                        scale = 1.0
                                        lastScale = 1.0
                                    }
                                }
                                // Cap maximum zoom
                                if scale > 4.0 {
                                    withAnimation(.spring(response: 0.3)) {
                                        scale = 4.0
                                        lastScale = 4.0
                                    }
                                }
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.3)) {
                            if scale > 1.0 {
                                scale = 1.0
                                lastScale = 1.0
                            } else {
                                scale = 2.5
                                lastScale = 2.5
                            }
                        }
                    }
            case .failure:
                VStack(spacing: FSSpacing.sm) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.largeTitle)
                        .foregroundStyle(.white.opacity(0.5))
                    Text("לא ניתן לטעון את התמונה")
                        .font(.fsCaption)
                        .foregroundStyle(.white.opacity(0.5))
                }
            default:
                ProgressView()
                    .tint(.white)
            }
        }
    }
}

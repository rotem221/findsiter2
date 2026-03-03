// ProfileImageViewer.swift
// Findsiter
//
// Full-screen profile image viewer with pinch-to-zoom,
// pan after zoom, double-tap zoom toggle, drag-to-dismiss,
// and close button.

import SwiftUI

struct ProfileImageViewer: View {
    let imageURL: URL
    @Environment(\.dismiss) private var dismiss

    // Zoom
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0

    // Pan (offset when zoomed)
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    // Drag-to-dismiss
    @State private var dragOffset: CGSize = .zero
    @State private var backgroundOpacity: Double = 1.0

    private var isZoomed: Bool { scale > 1.05 }

    var body: some View {
        ZStack {
            // Dark background with opacity tied to drag distance
            Color.black
                .opacity(backgroundOpacity)
                .ignoresSafeArea()
                .onTapGesture {
                    dismiss()
                }

            // Zoomable + draggable image
            zoomableImage
                .offset(x: isZoomed ? offset.width : 0,
                        y: isZoomed ? offset.height : dragOffset.height)
                .gesture(isZoomed ? panGesture : nil)
                .gesture(!isZoomed ? dismissDragGesture : nil)

            // Close button (top-trailing, Apple-style)
            VStack {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .white.opacity(0.3))
                    }
                    .padding(FSSpacing.md)
                }
                Spacer()
            }
        }
        .statusBarHidden(true)
    }

    // MARK: - Zoomable Image

    private var zoomableImage: some View {
        AsyncImage(url: imageURL) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .gesture(magnificationGesture)
                    .onTapGesture(count: 2) { location in
                        withAnimation(.spring(response: 0.3)) {
                            if scale > 1.0 {
                                scale = 1.0
                                lastScale = 1.0
                                offset = .zero
                                lastOffset = .zero
                            } else {
                                scale = 2.5
                                lastScale = 2.5
                            }
                        }
                    }

            case .failure:
                VStack(spacing: FSSpacing.sm) {
                    Image(systemName: "person.crop.circle.badge.exclamationmark")
                        .font(.system(size: 60))
                        .foregroundStyle(.white.opacity(0.4))
                    Text("לא ניתן לטעון את התמונה")
                        .font(.fsCaption)
                        .foregroundStyle(.white.opacity(0.5))
                }

            default:
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
        }
    }

    // MARK: - Gestures

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = lastScale * value
            }
            .onEnded { _ in
                lastScale = scale
                if scale < 1.0 {
                    withAnimation(.spring(response: 0.3)) {
                        scale = 1.0
                        lastScale = 1.0
                        offset = .zero
                        lastOffset = .zero
                    }
                }
                if scale > 5.0 {
                    withAnimation(.spring(response: 0.3)) {
                        scale = 5.0
                        lastScale = 5.0
                    }
                }
            }
    }

    /// Pan gesture for moving around when zoomed in
    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 5)
            .onChanged { value in
                offset = CGSize(
                    width: lastOffset.width + value.translation.width,
                    height: lastOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                lastOffset = offset
            }
    }

    /// Drag-to-dismiss gesture (only when not zoomed)
    private var dismissDragGesture: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                dragOffset = value.translation
                let distance = abs(value.translation.height)
                backgroundOpacity = max(0.3, 1.0 - (distance / 400))
            }
            .onEnded { value in
                let threshold: CGFloat = 120
                if abs(value.translation.height) > threshold || abs(value.predictedEndTranslation.height) > 300 {
                    withAnimation(.easeOut(duration: 0.2)) {
                        dragOffset = CGSize(width: 0, height: value.translation.height > 0 ? 600 : -600)
                        backgroundOpacity = 0
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        dismiss()
                    }
                } else {
                    withAnimation(.spring(response: 0.3)) {
                        dragOffset = .zero
                        backgroundOpacity = 1.0
                    }
                }
            }
    }
}

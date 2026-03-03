// ImageMessageBubble.swift
// Findsiter
//
// Bubble view for image messages in the chat conversation.
// Parses the fileURI JSON array and displays thumbnails in a grid.
// Tap to open full-screen viewer.
// Uses URLSession-based caching for reliable image loading.

import SwiftUI

struct ImageMessageBubble: View {
    let message: Message
    let isMine: Bool
    let onImageTap: ([URL], Int) -> Void

    private var urls: [URL] { message.imageURLs }

    private var bubbleColor: Color {
        isMine ? Color.fsTint : Color(.systemGray5)
    }

    var body: some View {
        VStack(alignment: isMine ? .leading : .trailing, spacing: FSSpacing.xxs) {
            if urls.isEmpty {
                // fileURI exists but couldn't be parsed into valid URLs
                brokenImagePlaceholder
            } else if urls.count == 1 {
                singleImage(urls[0], index: 0)
            } else {
                imageGrid
            }

            // Text below images (if any)
            if let text = message.text, !text.isEmpty {
                Text(text)
                    .font(.fsBody)
                    .foregroundStyle(isMine ? .white : Color.fsLabel)
                    .padding(.horizontal, FSSpacing.sm)
                    .padding(.bottom, FSSpacing.xxs)
            }
        }
        .background(bubbleColor, in: BubbleShape(isMine: isMine))
    }

    // MARK: - Single Image

    private func singleImage(_ url: URL, index: Int) -> some View {
        CachedAsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: 240, maxHeight: 240)
                    .clipped()
            case .failure:
                failedImageView(url: url)
            default:
                ProgressView()
                    .frame(width: 200, height: 150)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
        .padding(FSSpacing.xxs)
        .onTapGesture {
            onImageTap(urls, index)
        }
    }

    // MARK: - Image Grid

    private var imageGrid: some View {
        let columns = [
            GridItem(.flexible(), spacing: FSSpacing.xxs),
            GridItem(.flexible(), spacing: FSSpacing.xxs)
        ]

        return LazyVGrid(columns: columns, spacing: FSSpacing.xxs) {
            ForEach(urls.indices, id: \.self) { index in
                CachedAsyncImage(url: urls[index]) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(minWidth: 0, maxWidth: .infinity)
                            .frame(height: 110)
                            .clipped()
                    case .failure:
                        failedImageView(url: urls[index])
                    default:
                        ProgressView()
                            .frame(height: 110)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: FSRadius.sm))
                .onTapGesture {
                    onImageTap(urls, index)
                }
            }
        }
        .padding(FSSpacing.xxs)
    }

    // MARK: - Placeholders

    private func failedImageView(url: URL) -> some View {
        RoundedRectangle(cornerRadius: FSRadius.sm)
            .fill(Color.fsTertiaryFill)
            .frame(height: 110)
            .overlay(
                VStack(spacing: 4) {
                    Image(systemName: "photo")
                        .foregroundStyle(Color.fsTertiaryLabel)
                    Text("לא ניתן לטעון")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
            )
            .onAppear {
                print("[ImageBubble] Failed to load image: \(url.absoluteString)")
            }
    }

    private var brokenImagePlaceholder: some View {
        RoundedRectangle(cornerRadius: FSRadius.sm)
            .fill(Color.fsTertiaryFill)
            .frame(width: 200, height: 110)
            .overlay(
                VStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Color.fsWarning)
                    Text("תמונה לא זמינה")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
            )
            .padding(FSSpacing.xxs)
            .onAppear {
                print("[ImageBubble] No valid URLs from fileURI: \(message.fileURI ?? "nil")")
            }
    }
}

// MARK: - Cached Async Image

/// A wrapper around AsyncImage that uses URLSession with proper caching.
/// SwiftUI's built-in AsyncImage has known issues with inconsistent caching
/// and sometimes fails to load images that load fine in a browser.
/// This version downloads via URLSession (which respects URLCache) and
/// displays the result — more reliable for Supabase Storage URLs.
struct CachedAsyncImage<Content: View>: View {
    let url: URL
    @ViewBuilder let content: (AsyncImagePhase) -> Content

    @State private var phase: AsyncImagePhase = .empty

    var body: some View {
        content(phase)
            .task(id: url) {
                await loadImage()
            }
    }

    private func loadImage() async {
        // Check URLCache first
        let request = URLRequest(url: url)
        if let cached = URLCache.shared.cachedResponse(for: request),
           let uiImage = UIImage(data: cached.data) {
            phase = .success(Image(uiImage: uiImage))
            return
        }

        // Download
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let uiImage = UIImage(data: data) else {
                print("[CachedAsyncImage] Data is not a valid image for: \(url)")
                phase = .failure(URLError(.cannotDecodeContentData))
                return
            }

            // Cache the response
            let cachedResponse = CachedURLResponse(response: response, data: data)
            URLCache.shared.storeCachedResponse(cachedResponse, for: request)

            phase = .success(Image(uiImage: uiImage))
        } catch {
            print("[CachedAsyncImage] Error loading \(url): \(error.localizedDescription)")
            phase = .failure(error)
        }
    }
}

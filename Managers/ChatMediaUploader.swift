// ChatMediaUploader.swift
// Findsiter
//
// Stateless utility for uploading chat media (voice recordings, images)
// to Supabase Storage. Handles image compression and public URL retrieval.
//
// Storage structure (matches web app):
//   chat-media/{sender_id}/{chat_id}/{timestamp}.jpg
//   chat-media/{sender_id}/{chat_id}/{timestamp}.m4a
//
// Limits:
//   • Only image files (JPEG after compression)
//   • Max 20 MB per image (after compression)
//   • Max 50 images per user across all chats

import UIKit
import Supabase

enum ChatMediaUploader {

    /// Bucket name — must match the web app.
    private static let bucket = "chat-media"

    /// Maximum file size per image: 20 MB.
    static let maxImageSizeBytes = 20 * 1024 * 1024

    /// Maximum total images a user may upload across all chats.
    static let maxImagesPerUser = 50

    // MARK: - Voice Upload

    /// Upload a voice recording file to `chat-media/{senderID}/{chatID}/{timestamp}.m4a`.
    /// - Returns: The public URL string for the uploaded audio file.
    static func uploadVoice(fileURL: URL, chatID: String, senderID: String) async throws -> String {
        let audioData = try Data(contentsOf: fileURL)
        return try await uploadVoiceData(audioData, chatID: chatID, senderID: senderID)
    }

    /// Upload pre-read voice data.
    /// Path: `{senderID}/{chatID}/{timestamp}.m4a`
    /// - Returns: The public URL string for the uploaded audio file.
    static func uploadVoiceData(_ audioData: Data, chatID: String, senderID: String) async throws -> String {
        let timestamp = Int(Date().timeIntervalSince1970 * 1000)
        let path = "\(senderID)/\(chatID)/\(timestamp).m4a"
        let options = FileOptions(contentType: "audio/mp4")

        _ = try await SupabaseClientFactory.shared.storage
            .from(bucket)
            .upload(path, data: audioData, options: options)

        let publicURL = try SupabaseClientFactory.shared.storage
            .from(bucket)
            .getPublicURL(path: path)
        return publicURL.absoluteString
    }

    // MARK: - Image Upload

    /// Compress and upload a single image to `chat-media/{senderID}/{chatID}/{timestamp}.jpg`.
    /// Validates:
    ///  - File is a valid image (compressed to JPEG)
    ///  - Compressed size ≤ 20 MB
    /// - Returns: The public URL string (plain, not JSON-wrapped).
    static func uploadImage(_ image: UIImage, chatID: String, senderID: String) async throws -> String {
        guard let jpegData = compressImage(image) else {
            throw ChatMediaError.compressionFailed
        }

        // Enforce 20 MB limit (after compression)
        if jpegData.count > maxImageSizeBytes {
            throw ChatMediaError.fileSizeExceeded
        }

        let timestamp = Int(Date().timeIntervalSince1970 * 1000)
        let path = "\(senderID)/\(chatID)/\(timestamp).jpg"
        let options = FileOptions(contentType: "image/jpeg")

        _ = try await SupabaseClientFactory.shared.storage
            .from(bucket)
            .upload(path, data: jpegData, options: options)

        let publicURL = try SupabaseClientFactory.shared.storage
            .from(bucket)
            .getPublicURL(path: path)
        return publicURL.absoluteString
    }

    // MARK: - Quota

    /// Count how many image messages the user has sent across all chats.
    /// Uses the `messages` table (`file_type` IN ('image', 'images')).
    static func countUserImages(senderID: String) async throws -> Int {
        let response = try await SupabaseClientFactory.shared
            .from("messages")
            .select("id", head: true, count: .exact)
            .eq("sender_id", value: senderID)
            .or("file_type.eq.image,file_type.eq.images")
            .eq("is_deleted", value: false)
            .execute()

        return response.count ?? 0
    }

    // MARK: - Image Compression

    /// Resize the image so its longest edge is at most `maxDimension` pixels,
    /// then compress to JPEG at the given quality.
    static func compressImage(_ image: UIImage, maxDimension: CGFloat = 1200, quality: CGFloat = 0.7) -> Data? {
        let longestEdge = max(image.size.width, image.size.height)
        let scale = min(maxDimension / longestEdge, 1.0)
        let newSize = CGSize(
            width: image.size.width * scale,
            height: image.size.height * scale
        )

        let renderer = UIGraphicsImageRenderer(size: newSize)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }

        return resized.jpegData(compressionQuality: quality)
    }
}

// MARK: - Errors

enum ChatMediaError: LocalizedError {
    case compressionFailed
    case encodingFailed
    case fileSizeExceeded
    case imageQuotaExceeded

    var errorDescription: String? {
        switch self {
        case .compressionFailed:
            return "כיווץ התמונה נכשל."
        case .encodingFailed:
            return "קידוד כתובות התמונות נכשל."
        case .fileSizeExceeded:
            return "גודל התמונה חורג מ-20MB. נסה לשלוח תמונה קטנה יותר."
        case .imageQuotaExceeded:
            return "הגעת למגבלת 50 התמונות. לא ניתן לשלוח תמונות נוספות."
        }
    }
}

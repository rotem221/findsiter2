// IDVerificationManager.swift
// Findsiter
//
// Handles identity verification for sitters using Gemini AI.
// Flow: 1) Capture ID document → 2) Validate document via Gemini → 3) Capture selfie → 4) Face match via Gemini → 5) Update DB.

import UIKit
import Foundation
import Supabase

@Observable
@MainActor
final class IDVerificationManager {

    // MARK: - State

    enum VerificationStep: Equatable {
        case documentCapture
        case documentProcessing
        case selfieCapture
        case selfieProcessing
        case success
        case failed(String)
    }

    enum DocumentType: String, CaseIterable, Identifiable {
        case idCard = "id_card"
        case driverLicense = "driver_license"
        case passport = "passport"

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .idCard: return "תעודת זהות"
            case .driverLicense: return "רישיון נהיגה"
            case .passport: return "דרכון"
            }
        }

        var icon: String {
            switch self {
            case .idCard: return "creditcard"
            case .driverLicense: return "car"
            case .passport: return "globe"
            }
        }
    }

    var currentStep: VerificationStep = .documentCapture
    var selectedDocumentType: DocumentType = .idCard
    var documentImage: UIImage?
    var selfieImage: UIImage?
    var isProcessing = false
    var errorMessage: String?
    var birthDateMismatch: String?
    var nameMismatch: String?

    // MARK: - Gemini API

    private let geminiAPIKeys: [String] = {
        var keys: [String] = []
        if let primary = Bundle.main.infoDictionary?["GEMINI_API_KEY"] as? String,
           !primary.isEmpty, !primary.hasPrefix("$(") {
            keys.append(primary)
        }
        if let backup = Bundle.main.infoDictionary?["GEMINI_BACKUP_API_KEY"] as? String,
           !backup.isEmpty, !backup.hasPrefix("$(") {
            keys.append(backup)
        }
        // Fallback: embedded keys when xcconfig values don't resolve
        if keys.isEmpty {
            keys.append("AIzaSyAeaFb-2QYSq1_vpHC4FmGFJfNXiLkQHM8")
            keys.append("AIzaSyA2kiqpAeYtr2b0QXh7mjrM7l2gqld-xBA")
        }
        return keys
    }()
    private let geminiEndpoint = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent"
    private let maxRetries = 2

    // MARK: - Document Verification

    /// Validates the captured ID document using Gemini Vision.
    /// Checks: Is it a real document? Is it the correct type? Is the text legible? Does it have a photo?
    /// If `onboardingBirthDate` is provided, compares it with the birth date extracted from the document.
    /// If `onboardingFirstName`/`onboardingLastName` are provided, compares them with the extracted name (ignoring middle names).
    func verifyDocument(
        onboardingBirthDate: Date? = nil,
        onboardingFirstName: String? = nil,
        onboardingLastName: String? = nil
    ) async -> DocumentVerificationResult {
        guard let image = documentImage else {
            return .init(isValid: false, reason: "לא נבחרה תמונה של מסמך.", extractedName: nil, extractedBirthDate: nil, hasPhoto: false)
        }

        isProcessing = true
        currentStep = .documentProcessing
        errorMessage = nil

        defer { isProcessing = false }

        guard let base64Image = imageToBase64(image) else {
            currentStep = .failed("שגיאה בעיבוד התמונה.")
            return .init(isValid: false, reason: "שגיאה בעיבוד התמונה.", extractedName: nil, extractedBirthDate: nil, hasPhoto: false)
        }

        let prompt = """
        You are an identity document verification system. Analyze this image carefully.

        Automatically detect what type of document this is and verify it.
        Accepted document types: ID card (תעודת זהות), driver's license (רישיון נהיגה), passport (דרכון), or any other official government-issued identity document with a photo.

        Please verify:
        1. Is this a real, legitimate identity document (not a photocopy, screenshot, or clearly fake document)?
        2. What type of document is it? (id_card, driver_license, passport, or other)
        3. Is the text on the document legible enough to read the name?
        4. Does the document contain a photo of a person?
        5. Does the document appear to be valid and not expired (if expiry date is visible)?
        6. Extract the date of birth from the document if visible.

        Respond ONLY in valid JSON format with these exact keys:
        {
            "is_valid": true,
            "detected_type": "driver_license",
            "has_photo": true,
            "is_legible": true,
            "extracted_name": "ישראל ישראלי",
            "extracted_birth_date": "1990-01-15",
            "reason": "המסמך תקין"
        }

        Rules:
        - is_valid, has_photo, is_legible must be boolean true or false
        - detected_type must be one of: "id_card", "driver_license", "passport", "other"
        - extracted_name should be the full name from the document, or null if unreadable
        - extracted_birth_date should be the date of birth in "yyyy-MM-dd" format, or null if not visible/unreadable
        - reason must be a brief explanation in Hebrew
        - Be strict about validation. If the image is not clearly a valid identity document, mark is_valid as false.
        """

        do {
            let responseJSON = try await callGeminiVision(prompt: prompt, base64Image: base64Image)
            let result = parseDocumentResponse(responseJSON)

            if result.isValid {
                // Compare names if onboarding first/last name were provided
                nameMismatch = nil
                if let firstName = onboardingFirstName,
                   let lastName = onboardingLastName,
                   !firstName.isEmpty, !lastName.isEmpty {
                    if let extractedName = result.extractedName, !extractedName.isEmpty {
                        if !namesMatch(firstName: firstName, lastName: lastName, documentFullName: extractedName) {
                            nameMismatch = "השם במסמך (\(extractedName)) אינו תואם לשם שהוזן בפרטים האישיים (\(firstName) \(lastName)). יש לחזור ולתקן את השם או לסרוק מסמך מתאים."
                            currentStep = .failed(nameMismatch!)
                            return result
                        }
                    }
                }

                // Compare birth dates if onboarding birthdate was provided
                birthDateMismatch = nil
                if let onboardingDate = onboardingBirthDate {
                    if let extractedDateStr = result.extractedBirthDate {
                        let parseFmt = DateFormatter()
                        parseFmt.dateFormat = "yyyy-MM-dd"
                        if let extractedDate = parseFmt.date(from: extractedDateStr) {
                            let cal = Calendar.current
                            let onboardingC = cal.dateComponents([.year, .month, .day], from: onboardingDate)
                            let extractedC = cal.dateComponents([.year, .month, .day], from: extractedDate)
                            if onboardingC.year != extractedC.year ||
                               onboardingC.month != extractedC.month ||
                               onboardingC.day != extractedC.day {
                                // Format both dates for a clear Hebrew message
                                let displayFmt = DateFormatter()
                                displayFmt.dateFormat = "dd/MM/yyyy"
                                let docDateStr = displayFmt.string(from: extractedDate)
                                let profileDateStr = displayFmt.string(from: onboardingDate)
                                birthDateMismatch = "תאריך הלידה במסמך (\(docDateStr)) אינו תואם לתאריך שהוזן בפרטים האישיים (\(profileDateStr)). יש לחזור ולתקן את תאריך הלידה או לסרוק מסמך מתאים."
                                currentStep = .failed(birthDateMismatch!)
                                return result
                            }
                        }
                    }
                }
                currentStep = .selfieCapture
            } else {
                currentStep = .failed(result.reason ?? "המסמך לא עבר אימות.")
            }

            return result
        } catch {
            let msg = "שגיאה באימות המסמך: \(error.localizedDescription)"
            currentStep = .failed(msg)
            return .init(isValid: false, reason: msg, extractedName: nil, extractedBirthDate: nil, hasPhoto: false)
        }
    }

    // MARK: - Face Matching

    /// Compares the selfie with the photo on the ID document using Gemini Vision.
    func verifyFaceMatch() async -> FaceMatchResult {
        guard let docImage = documentImage, let selfie = selfieImage else {
            return .init(isMatch: false, confidence: 0, reason: "חסרות תמונות לאימות.")
        }

        isProcessing = true
        currentStep = .selfieProcessing
        errorMessage = nil

        defer { isProcessing = false }

        guard let docBase64 = imageToBase64(docImage),
              let selfieBase64 = imageToBase64(selfie) else {
            currentStep = .failed("שגיאה בעיבוד התמונות.")
            return .init(isMatch: false, confidence: 0, reason: "שגיאה בעיבוד התמונות.")
        }

        let prompt = """
        You are a strict facial recognition verification system for identity fraud prevention. You are given two images:

        Image 1: An identity document that contains a small photo of a person.
        Image 2: A selfie photo of a person claiming to be the same individual.

        Your task is to determine with HIGH CERTAINTY if the person in the selfie (Image 2) is the SAME person as the photo on the identity document (Image 1). This is a security-critical check — false positives (approving different people) are MUCH WORSE than false negatives (rejecting the same person).

        STEP-BY-STEP COMPARISON — Analyze these permanent skeletal/structural features one by one:
        1. FACE SHAPE: Overall bone structure — oval, round, square, oblong, heart-shaped, diamond. Compare width-to-height ratio.
        2. EYES: Shape (round, almond, hooded, monolid), spacing (close-set vs. wide-set), size relative to face, brow ridge.
        3. NOSE: Bridge width and height, tip shape (bulbous, pointed, upturned, flat), nostril width and shape. The nose is the MOST reliable feature.
        4. JAW & CHIN: Jawline angle (sharp, rounded, wide, narrow), chin shape (pointed, squared, cleft, receding).
        5. FOREHEAD: Height (high, low), width, shape (flat, curved, protruding).
        6. CHEEKBONES: Prominence, position (high, low), width.
        7. MOUTH: Lip thickness (thin, medium, full), mouth width relative to nose, philtrum shape.
        8. EARS: Size, shape, lobe attachment (if visible in both images).
        9. FACIAL PROPORTIONS: Eye-to-nose distance, nose-to-chin distance, face symmetry patterns.

        TOLERABLE differences (same person may still differ):
        - Facial hair (beard, mustache, clean-shaven)
        - Hairstyle or hair color changes
        - Glasses vs. no glasses (but eye shape underneath should match)
        - Minor weight gain/loss
        - Aging up to ~10 years (wrinkles, skin texture)
        - Lighting, angle, and photo quality differences
        - Makeup or cosmetic changes

        RED FLAGS — STRONG indicators of DIFFERENT people:
        - Different face shape (e.g., round vs. elongated, wide vs. narrow)
        - Different eye spacing or distinctly different eye shape
        - Different nose structure (this is the hardest feature to fake)
        - Different jawline or chin shape
        - Different gender
        - Different ethnic features
        - Significantly different facial proportions
        - TWO or more structural differences = almost certainly different people

        CRITICAL RULES:
        - DEFAULT TO REJECTION when uncertain. It is better to reject a real person (they can retry) than to approve a fraudster.
        - You MUST compare the ACTUAL PHOTO on the document, not any text or other elements.
        - If the document photo is too small or blurry to compare reliably, set confidence below 0.5.
        - If you find 2+ structural differences in permanent features (bone structure, nose, eyes), it is NOT a match regardless of superficial similarities.
        - Superficial similarities (skin tone, hair color, similar age) do NOT confirm identity — focus on BONE STRUCTURE.
        - A confidence of 0.70 or above means you are quite sure it is the same person → is_match = true.
        - A confidence below 0.70 means insufficient certainty → is_match = false.
        - Score 0.0-0.3 for clearly different people, 0.3-0.6 for uncertain/possibly different, 0.6-0.7 for likely same but uncertain, 0.7-1.0 for confident match.

        Respond ONLY in valid JSON format:
        {
            "is_match": true/false,
            "confidence": 0.0-1.0,
            "facial_features_compared": "list the key features you compared and your findings for each",
            "reason": "brief explanation in Hebrew of specific features that matched or didn't match"
        }
        """

        do {
            let responseJSON = try await callGeminiVisionMultiImage(
                prompt: prompt,
                base64Image1: docBase64,
                base64Image2: selfieBase64
            )
            let result = parseFaceMatchResponse(responseJSON)

            if result.isMatch {
                currentStep = .success
            } else {
                currentStep = .failed(result.reason ?? "הפנים לא תואמות למסמך.")
            }

            return result
        } catch {
            let msg = "שגיאה באימות הפנים: \(error.localizedDescription)"
            currentStep = .failed(msg)
            return .init(isMatch: false, confidence: 0, reason: msg)
        }
    }

    // MARK: - Upload & Update DB

    /// Uploads the ID document image to Supabase Storage and marks the sitter as verified.
    func completeVerification(userID: String) async throws {
        // Upload document to storage
        if let docImage = documentImage {
            try await uploadDocument(image: docImage, userID: userID, type: "document")
        }
        // Upload selfie to storage
        if let selfie = selfieImage {
            try await uploadDocument(image: selfie, userID: userID, type: "selfie")
        }

        // Mark as verified in DB (no decoding needed — just execute the update)
        _ = try await SupabaseClientFactory.shared
            .from("sitters")
            .update(["id_verified": AnyJSON.bool(true)])
            .eq("id", value: userID)
            .execute()
    }

    /// Resets the manager to start a new verification attempt.
    func reset() {
        currentStep = .documentCapture
        documentImage = nil
        selfieImage = nil
        isProcessing = false
        errorMessage = nil
        birthDateMismatch = nil
        nameMismatch = nil
        selectedDocumentType = .idCard
    }

    // MARK: - Private: Name Matching

    /// Compares the onboarding first/last name with the name extracted from the document.
    /// Flexible matching: as long as both the first name and last name appear anywhere
    /// in the document name parts, the match succeeds. This handles:
    /// - Middle names (e.g. document "רותם אברהם דדון" matches first "רותם" + last "דדון")
    /// - Any order (Israeli IDs often show family name first)
    /// - Extra name parts on the document that the user didn't enter
    private func namesMatch(firstName: String, lastName: String, documentFullName: String) -> Bool {
        let normalize: (String) -> String = {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
              .folding(options: .diacriticInsensitive, locale: Locale(identifier: "he_IL"))
              .lowercased()
        }

        let docParts = documentFullName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .map { normalize($0) }

        guard !docParts.isEmpty else { return false }

        let inputFirst = normalize(firstName)
        let inputLast = normalize(lastName)

        // Flexible: both first and last name must appear somewhere in the document name parts
        let firstNameFound = docParts.contains(inputFirst)
        let lastNameFound = docParts.contains(inputLast)

        return firstNameFound && lastNameFound
    }

    // MARK: - Private: Gemini API

    private func callGeminiVision(prompt: String, base64Image: String) async throws -> String {
        let parts: [[String: Any]] = [
            ["text": prompt],
            [
                "inline_data": [
                    "mime_type": "image/jpeg",
                    "data": base64Image
                ]
            ]
        ]
        return try await callGemini(parts: parts)
    }

    private func callGeminiVisionMultiImage(prompt: String, base64Image1: String, base64Image2: String) async throws -> String {
        let parts: [[String: Any]] = [
            ["text": prompt],
            [
                "inline_data": [
                    "mime_type": "image/jpeg",
                    "data": base64Image1
                ]
            ],
            [
                "inline_data": [
                    "mime_type": "image/jpeg",
                    "data": base64Image2
                ]
            ]
        ]
        return try await callGemini(parts: parts)
    }

    /// Shared Gemini API call with retry logic and key fallback.
    /// Tries each API key in order; retries on 429 rate-limit errors.
    private func callGemini(parts: [[String: Any]]) async throws -> String {
        guard !geminiAPIKeys.isEmpty else {
            throw VerificationError.apiError("Gemini API key not configured.")
        }

        let url = URL(string: geminiEndpoint)!

        let body: [String: Any] = [
            "contents": [["parts": parts]],
            "generationConfig": [
                "temperature": 0.1,
                "maxOutputTokens": 1024,
                "responseMimeType": "application/json"
            ]
        ]

        let bodyData = try JSONSerialization.data(withJSONObject: body)
        var lastError: Error = VerificationError.apiError("Unknown error")

        for apiKey in geminiAPIKeys {
            for attempt in 0...maxRetries {
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.addValue("application/json", forHTTPHeaderField: "Content-Type")
                request.addValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
                request.httpBody = bodyData
                request.timeoutInterval = 60

                let (data, response) = try await URLSession.shared.data(for: request)
                let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

                if (200...299).contains(statusCode) {
                    return try extractGeminiText(from: data)
                }

                if statusCode == 429 && attempt < maxRetries {
                    // Rate limited — wait before retrying same key
                    let delay = Double(attempt + 1) * 2.0
                    try await Task.sleep(for: .seconds(delay))
                    continue
                }

                let errorBody = String(data: data, encoding: .utf8) ?? ""
                lastError = VerificationError.apiError("Gemini API status \(statusCode)")
                print("[IDVerification] Key ending …\(apiKey.suffix(4)) failed with \(statusCode): \(errorBody.prefix(100))")
                break // Try next key
            }
        }

        throw lastError
    }

    private func extractGeminiText(from data: Data) throws -> String {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let raw = String(data: data, encoding: .utf8) ?? "(binary)"
            print("[IDVerification] Failed to parse top-level JSON: \(raw.prefix(300))")
            throw VerificationError.parseError
        }

        // Check for API error
        if let error = json["error"] as? [String: Any],
           let message = error["message"] as? String {
            throw VerificationError.apiError(message)
        }

        guard let candidates = json["candidates"] as? [[String: Any]],
              let firstCandidate = candidates.first,
              let content = firstCandidate["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first?["text"] as? String else {
            print("[IDVerification] Unexpected Gemini response structure: \(json.keys)")
            throw VerificationError.parseError
        }
        return text
    }

    // MARK: - Private: Response Parsing

    private func cleanJSON(_ text: String) -> String {
        text
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Tries to parse a Bool from JSON value — handles both native Bool and string "true"/"false".
    private func parseBool(_ value: Any?) -> Bool {
        if let b = value as? Bool { return b }
        if let s = value as? String { return s.lowercased() == "true" }
        if let n = value as? NSNumber { return n.boolValue }
        return false
    }

    /// Tries to parse a Double from JSON value — handles both native Number and string numbers.
    private func parseDouble(_ value: Any?) -> Double {
        if let d = value as? Double { return d }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String, let d = Double(s) { return d }
        return 0
    }

    private func parseDocumentResponse(_ text: String) -> DocumentVerificationResult {
        let cleaned = cleanJSON(text)
        print("[IDVerification] Document response: \(cleaned.prefix(500))")

        guard let data = cleaned.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .init(isValid: false, reason: "שגיאה בעיבוד תוצאות האימות. תגובת השרת: \(cleaned.prefix(200))", extractedName: nil, extractedBirthDate: nil, hasPhoto: false)
        }

        let isValid = parseBool(json["is_valid"])
        let hasPhoto = parseBool(json["has_photo"])
        let isLegible = parseBool(json["is_legible"])
        let extractedName = json["extracted_name"] as? String
        let extractedBirthDate = json["extracted_birth_date"] as? String
        let detectedType = json["detected_type"] as? String
        let reason = json["reason"] as? String ?? "אימות נכשל."

        // Auto-update the selected document type based on AI detection
        if let detectedType, let matched = DocumentType(rawValue: detectedType) {
            selectedDocumentType = matched
        }

        let finalValid = isValid && hasPhoto && isLegible

        return .init(
            isValid: finalValid,
            reason: finalValid ? "המסמך אומת בהצלחה." : reason,
            extractedName: extractedName,
            extractedBirthDate: extractedBirthDate,
            hasPhoto: hasPhoto
        )
    }

    private func parseFaceMatchResponse(_ text: String) -> FaceMatchResult {
        let cleaned = cleanJSON(text)
        print("[IDVerification] Face match response: \(cleaned.prefix(500))")

        guard let data = cleaned.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .init(isMatch: false, confidence: 0, reason: "שגיאה בעיבוד תוצאות האימות. תגובת השרת: \(cleaned.prefix(200))")
        }

        let modelMatch = parseBool(json["is_match"])
        let confidence = parseDouble(json["confidence"])
        let reason = json["reason"] as? String ?? "אימות נכשל."

        // Enforce minimum confidence threshold — even if the model says is_match: true,
        // reject if confidence is below 0.70 to prevent false positives with different people.
        let isMatch = modelMatch && confidence >= 0.70

        return .init(isMatch: isMatch, confidence: confidence, reason: reason)
    }

    // MARK: - Private: Image Helpers

    private func imageToBase64(_ image: UIImage) -> String? {
        guard let compressed = ChatMediaUploader.compressImage(image, maxDimension: 1024, quality: 0.8) else {
            return nil
        }
        return compressed.base64EncodedString()
    }

    private func uploadDocument(image: UIImage, userID: String, type: String) async throws {
        guard let jpegData = ChatMediaUploader.compressImage(image, maxDimension: 1200, quality: 0.7) else {
            throw VerificationError.compressionFailed
        }

        let fileName = "verification/\(userID)/\(type)_\(UUID().uuidString).jpg"
        let options = FileOptions(contentType: "image/jpeg")

        // Try id-documents bucket, fallback to profile-images
        do {
            _ = try await SupabaseClientFactory.shared.storage
                .from("id-documents")
                .upload(fileName, data: jpegData, options: options)
        } catch {
            let fallbackPath = "id-documents/\(fileName)"
            _ = try await SupabaseClientFactory.shared.storage
                .from("profile-images")
                .upload(fallbackPath, data: jpegData, options: options)
        }
    }
}

// MARK: - Result Models

struct DocumentVerificationResult {
    let isValid: Bool
    let reason: String?
    let extractedName: String?
    let extractedBirthDate: String?
    let hasPhoto: Bool
}

struct FaceMatchResult {
    let isMatch: Bool
    let confidence: Double
    let reason: String?
}

// MARK: - Errors

enum VerificationError: LocalizedError {
    case apiError(String)
    case parseError
    case compressionFailed
    case noDocument
    case noSelfie

    var errorDescription: String? {
        switch self {
        case .apiError(let msg): return "שגיאת API: \(msg)"
        case .parseError: return "שגיאה בעיבוד תגובת השרת."
        case .compressionFailed: return "שגיאה בעיבוד התמונה."
        case .noDocument: return "לא נבחרה תמונה של מסמך."
        case .noSelfie: return "לא צולמה תמונת סלפי."
        }
    }
}

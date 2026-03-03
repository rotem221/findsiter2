// OnboardingViewModel.swift
// Findsiter
//
// Drives the multi-step onboarding flow for both parents and sitters.
// Collects form data across steps and submits to Supabase via AuthRepository.

import Foundation
import Observation
import UIKit
import Supabase

@Observable
@MainActor
final class OnboardingViewModel {

    // MARK: - State

    private(set) var isLoading = false
    var errorMessage: String?
    /// When set, the UI should highlight this field with a warning (e.g. red background).
    var invalidField: String?

    /// The role selected on the role-selection screen.
    var selectedRole: UserRole?

    /// Current step index in the stepper.
    var currentStep = 0

    /// The highest step the user has successfully reached (used to block swiping forward).
    var highestReachedStep = 0

    /// Whether submission completed successfully.
    private(set) var isComplete = false

    // MARK: - Shared Fields

    var firstName = ""
    var lastName = ""
    var email = ""
    var phone = ""
    var gender: String?   // "male", "female", "prefer_not_to_say"
    var city = ""
    var address = ""
    var latitude: Double?
    var longitude: Double?
    var termsAccepted = false

    // MARK: - Profile Image (shared)

    var profileImageURL: String?
    var selectedProfileImage: UIImage?

    // MARK: - Parent-Only Fields

    var kids: [KidFormData] = [KidFormData()]

    // MARK: - Sitter-Only Fields

    var birthdate: Date?
    var experience: String?   // "<1", "1-2", "3-5", "5+"
    var minPrice: Double = 40
    var maxPrice: Double = 80
    var selectedSkills: Set<String> = []
    var bio = ""
    var idVerified = false
    var aiGenerationCount = 0
    var isGeneratingBio = false

    // MARK: - Auth Context

    /// The Supabase auth user ID (passed from AuthViewModel.needsOnboarding).
    var authUserID: String = ""
    /// The user's email from auth (pre-filled).
    var authEmail: String?

    // MARK: - Dependencies

    private let repository: AuthRepositoryProtocol

    init(
        repository: AuthRepositoryProtocol = AuthRepository(),
        role: UserRole? = nil,
        authUserID: String = "",
        email: String? = nil
    ) {
        self.repository = repository
        self.selectedRole = role
        self.authUserID = authUserID
        self.authEmail = email
        if let email {
            self.email = email
        }
    }

    // MARK: - Configuration

    func configure(authUserID: String, email: String?) {
        self.authUserID = authUserID
        self.authEmail = email
        if let email {
            self.email = email
        }
    }

    func prepareOnboarding(role: UserRole) async {
        self.selectedRole = role
        self.isLoading = true
        self.errorMessage = nil
        self.invalidField = nil

        do {
            try await repository.ensureSkeletonProfile(
                authUserID: authUserID,
                email: email,
                role: role
            )
            self.isLoading = false
        } catch {
            self.errorMessage = error.localizedDescription
            self.isLoading = false
        }
    }

    func cancelOnboarding() async {
        guard let role = selectedRole else { return }
        self.isLoading = true

        do {
            try await repository.deleteSkeletonProfile(
                authUserID: authUserID,
                role: role
            )
            self.isLoading = false
        } catch {
            self.errorMessage = error.localizedDescription
            self.isLoading = false
        }

        resetFormFields()
    }

    /// Resets all onboarding form fields to their defaults.
    /// Called when the user navigates back to the role selection screen.
    func resetFormFields() {
        // Shared fields
        firstName = ""
        lastName = ""
        phone = ""
        gender = nil
        city = ""
        address = ""
        latitude = nil
        longitude = nil
        termsAccepted = false
        profileImageURL = nil
        selectedProfileImage = nil

        // Parent fields
        kids = [KidFormData()]

        // Sitter fields
        birthdate = nil
        experience = nil
        minPrice = 40
        maxPrice = 80
        selectedSkills = []
        bio = ""
        idVerified = false
        aiGenerationCount = 0
        isGeneratingBio = false

        // Navigation state
        currentStep = 0
        highestReachedStep = 0
        selectedRole = nil

        // Error state
        errorMessage = nil
        invalidField = nil
        isComplete = false
    }

    // MARK: - Step Counts

    var parentStepCount: Int { 4 }   // Personal, Location, Kids, Terms
    var sitterStepCount: Int { 5 }   // Personal, Location, Experience, Skills, Terms

    // MARK: - Validation

    func validateParentStep(_ step: Int) -> Bool {
        errorMessage = nil
        invalidField = nil
        switch step {
        case 0: return validatePersonalInfo()
        case 1: return validateLocation()
        case 2: return validateKids()
        case 3: return validateTerms()
        default: return true
        }
    }

    func validateSitterStep(_ step: Int) -> Bool {
        errorMessage = nil
        invalidField = nil
        switch step {
        case 0: return validateSitterPersonalInfo()
        case 1: return validateLocation()
        case 2: return validateExperience()
        case 3: return validateSkills()
        case 4: return validateTerms()
        default: return true
        }
    }

    /// Async version of step-0 validation that also checks for duplicate phone in DB.
    /// Call this instead of the sync version when advancing from step 0.
    func validatePersonalInfoAsync() async -> Bool {
        errorMessage = nil
        invalidField = nil
        let role = selectedRole
        // Run sync validation first
        if role == .sitter {
            guard validateSitterPersonalInfo() else { return false }
        } else {
            guard validatePersonalInfo() else { return false }
        }

        // Check for duplicate phone in both tables
        let cleanPhone = phone.trimmingCharacters(in: .whitespaces)
        guard !cleanPhone.isEmpty else { return true }

        do {
            let exists = try await repository.checkPhoneExists(
                phone: cleanPhone,
                excludeAuthUserID: authUserID.isEmpty ? nil : authUserID
            )
            if exists {
                errorMessage = "מספר הטלפון כבר קיים במערכת."
                invalidField = "phone"
                return false
            }
        } catch {
            // If the check fails (network error etc.), allow the user to continue.
            // The DB unique constraint (if any) will catch it on submit.
            print("[OnboardingViewModel] Phone duplicate check failed: \(error)")
        }

        return true
    }

    private func validatePersonalInfo() -> Bool {
        if firstName.trimmingCharacters(in: .whitespaces).isEmpty {
            errorMessage = "נא למלא שם פרטי."
            invalidField = "firstName"
            return false
        }
        if lastName.trimmingCharacters(in: .whitespaces).isEmpty {
            errorMessage = "נא למלא שם משפחה."
            invalidField = "lastName"
            return false
        }
        if email.trimmingCharacters(in: .whitespaces).isEmpty || !email.contains("@") {
            errorMessage = "נא למלא כתובת אימייל תקינה."
            invalidField = "email"
            return false
        }
        // Sanitize phone before validation (strips non-digits, limits to 10)
        sanitizePhone()
        if phone.trimmingCharacters(in: .whitespaces).count < 9 {
            errorMessage = "נא למלא מספר טלפון תקין."
            invalidField = "phone"
            return false
        }
        if gender == nil {
            errorMessage = "נא לבחור מין."
            invalidField = "gender"
            return false
        }
        return true
    }

    private func validateSitterPersonalInfo() -> Bool {
        guard validatePersonalInfo() else { return false }

        guard let bd = birthdate else {
            errorMessage = "נא למלא תאריך לידה."
            invalidField = "birthdate"
            return false
        }
        let age = Calendar.current.dateComponents([.year], from: bd, to: Date()).year ?? 0
        if age < 16 {
            errorMessage = "גיל מינימלי להרשמה הוא 16."
            invalidField = "birthdate"
            return false
        }
        return true
    }

    private func validateLocation() -> Bool {
        if city.isEmpty && address.isEmpty && latitude == nil {
            errorMessage = "נא לבחור כתובת."
            invalidField = "location"
            return false
        }
        return true
    }

    private func validateKids() -> Bool {
        let validKids = kids.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        if validKids.isEmpty {
            errorMessage = "נא להוסיף לפחות ילד אחד."
            invalidField = "kids"
            return false
        }
        for kid in validKids {
            if kid.gender == nil {
                errorMessage = "נא לבחור מין לכל הילדים."
                invalidField = "kids"
                return false
            }
        }
        return true
    }

    private func validateExperience() -> Bool {
        if experience == nil {
            errorMessage = "נא לבחור רמת ניסיון."
            invalidField = "experience"
            return false
        }
        if minPrice >= maxPrice {
            errorMessage = "המחיר המינימלי חייב להיות נמוך מהמקסימלי."
            invalidField = "experience"
            return false
        }
        return true
    }

    private func validateSkills() -> Bool {
        if selectedSkills.isEmpty {
            errorMessage = "נא לבחור לפחות כישור אחד."
            invalidField = "skills"
            return false
        }
        return true
    }

    private func validateTerms() -> Bool {
        if !termsAccepted {
            errorMessage = "נא לאשר את תנאי השימוש."
            invalidField = "terms"
            return false
        }
        return true
    }

    // MARK: - Submission

    func submitParentProfile() async -> AppUser? {
        guard validateTerms() else { return nil }
        isLoading = true
        errorMessage = nil

        // Upload profile image if selected
        if let image = selectedProfileImage {
            do {
                profileImageURL = try await uploadProfileImage(image, userID: authUserID)
            } catch {
                print("[OnboardingViewModel] Profile image upload failed: \(error)")
                // Continue without image — not a blocker
            }
        }

        let validKids = kids.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }

        let data = ParentOnboardingData(
            firstName: firstName.trimmingCharacters(in: .whitespaces),
            lastName: lastName.trimmingCharacters(in: .whitespaces),
            email: email.trimmingCharacters(in: .whitespaces),
            phone: phone.trimmingCharacters(in: .whitespaces),
            gender: gender,
            city: city.trimmingCharacters(in: .whitespaces),
            address: address.trimmingCharacters(in: .whitespaces),
            latitude: latitude,
            longitude: longitude,
            profileImageURL: profileImageURL,
            kids: validKids.map { kid in
                let trimmed = kid.allergies.trimmingCharacters(in: .whitespaces)
                return KidData(
                    name: kid.name,
                    age: kid.age,
                    gender: kid.gender,
                    allergies: trimmed.isEmpty ? nil : trimmed
                )
            }
        )

        do {
            let user = try await repository.createParentProfile(authUserID: authUserID, data: data)
            isComplete = true
            isLoading = false
            return user
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
            return nil
        }
    }

    func submitSitterProfile() async -> AppUser? {
        guard validateTerms() else { return nil }
        isLoading = true
        errorMessage = nil

        // Upload profile image if selected
        if let image = selectedProfileImage {
            do {
                profileImageURL = try await uploadProfileImage(image, userID: authUserID)
            } catch {
                print("[OnboardingViewModel] Profile image upload failed: \(error)")
                // Continue without image — not a blocker
            }
        }

        let birthdateString: String? = birthdate.map {
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyy-MM-dd"
            return fmt.string(from: $0)
        }

        let data = SitterOnboardingData(
            firstName: firstName.trimmingCharacters(in: .whitespaces),
            lastName: lastName.trimmingCharacters(in: .whitespaces),
            email: email.trimmingCharacters(in: .whitespaces),
            phone: phone.trimmingCharacters(in: .whitespaces),
            birthdate: birthdateString,
            gender: gender,
            city: city.trimmingCharacters(in: .whitespaces),
            address: address.trimmingCharacters(in: .whitespaces),
            latitude: latitude,
            longitude: longitude,
            experience: experience,
            minPrice: minPrice,
            maxPrice: maxPrice,
            skills: Array(selectedSkills),
            bio: bio.trimmingCharacters(in: .whitespaces),
            profileImageURL: profileImageURL,
            idVerified: idVerified
        )

        do {
            let user = try await repository.createSitterProfile(authUserID: authUserID, data: data)
            isComplete = true
            isLoading = false
            return user
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
            return nil
        }
    }

    // MARK: - Kid Management

    func addKid() {
        kids.append(KidFormData())
    }

    func removeKid(at index: Int) {
        guard kids.indices.contains(index) else { return }
        kids.remove(at: index)
        if kids.isEmpty { kids.append(KidFormData()) }
    }

    // MARK: - AI Bio Generation

    var canGenerateBio: Bool { aiGenerationCount < 3 }

    func generateBio() async {
        guard canGenerateBio else { return }
        isGeneratingBio = true
        errorMessage = nil

        let fullName = "\(firstName) \(lastName)".trimmingCharacters(in: .whitespaces)
        let age: Int? = birthdate.map { Calendar.current.dateComponents([.year], from: $0, to: Date()).year ?? 0 }
        let genderHebrew: String = switch gender {
            case "male": "זכר"
            case "female": "נקבה"
            default: ""
        }
        let cityStr = city.isEmpty ? "" : city
        let skillsList = selectedSkills.isEmpty ? "" : selectedSkills.joined(separator: ", ")

        var contextParts: [String] = []
        if !fullName.isEmpty { contextParts.append("שם: \(fullName)") }
        if let age { contextParts.append("גיל: \(age)") }
        if !genderHebrew.isEmpty { contextParts.append("מין: \(genderHebrew)") }
        if !cityStr.isEmpty { contextParts.append("עיר: \(cityStr)") }
        if !skillsList.isEmpty { contextParts.append("כישורים: \(skillsList)") }

        let experienceStr: String = switch experience {
            case "<1": "פחות משנה"
            case "1-2": "שנה עד שנתיים"
            case "3-5": "שלוש עד חמש שנים"
            case "5+": "מעל חמש שנים"
            default: ""
        }
        if !experienceStr.isEmpty { contextParts.append("ניסיון: \(experienceStr)") }

        let prompt = """
        אתה קופירייטר מנוסה שכותב ביוגרפיות אישיות קצרות וחמות לפרופילי בייביסיטר.
        הורים קוראים את הטקסט הזה כדי להחליט אם לבחור את הבייביסיטר — אז חשוב שירגיש אנושי, אמין ונעים.

        פרטי הבייביסיטר:
        \(contextParts.joined(separator: "\n"))

        הוראות כתיבה:
        1. כתוב בעברית טבעית ויומיומית, בגוף ראשון, \(gender == "male" ? "בלשון זכר" : gender == "female" ? "בלשון נקבה" : "בצורה ניטרלית")
        2. פתח במשפט קצר שמציג את עצמך — שם פרטי בלבד, גיל, ועיר (רק מה שזמין)
        3. ספר בקצרה למה אתה נהנה לעבוד עם ילדים — תן דוגמה קטנה או רגע אישי
        4. אם יש כישורים — שלב 2-3 מהם בטבעיות בתוך הסיפור, בלי לרשום רשימה
        5. אם יש ניסיון — ציין אותו במשפט אחד
        6. סיים במשפט חם וקצר שמזמין את ההורים ליצור קשר

        סגנון:
        - כתוב בדיוק כמו שאדם אמיתי בן 20-30 היה כותב על עצמו — לא רשמי מדי, לא ילדותי
        - משפטים קצרים וברורים, בלי מילים מנופחות
        - הימנע מקלישאות ריקות כמו "אני אוהב/ת ילדים" לבד — תן סיבה או דוגמה
        - אל תשתמש במילים גבוהות (לא "מחויבות בלתי מתפשרת", כן "חשוב לי")
        - אל תתחיל עם "שלום", "היי", או "!הי"
        - אל תשתמש בנקודתיים (:) בגוף הטקסט

        מגבלות חובה:
        - אורך: בין 200 ל-350 תווים בלבד. מנה את התווים לפני שאתה מחזיר
        - פסקה אחת רצפה ושלמה — ללא שורות ריקות
        - הטקסט חייב להסתיים במשפט שלם עם נקודה. אסור בהחלט לחתוך באמצע משפט
        - אל תוסיף כותרות, סוגריים, הערות, מירכאות, אימוג׳ים או תוספות
        - החזר אך ורק את טקסט הביוגרפיה עצמו, בלי שום דבר נוסף לפניו או אחריו
        """

        do {
            let result = try await callGeminiText(prompt: prompt)
            let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
            // Ensure the text ends with a complete sentence
            let finalBio = ensureCompleteSentence(trimmed, maxLength: 420)

            // Typewriter effect: reveal the bio character by character
            bio = ""
            aiGenerationCount += 1
            let characters = Array(finalBio)
            for (index, char) in characters.enumerated() {
                bio.append(char)
                // Variable speed: shorter delay for spaces/punctuation, longer for letters
                let baseDelay: UInt64 = char == " " ? 8_000_000 : 15_000_000 // ~8ms / ~15ms
                // Speed up towards the end to not feel too slow
                let speedMultiplier: Double = index > characters.count / 2 ? 0.6 : 1.0
                try? await Task.sleep(nanoseconds: UInt64(Double(baseDelay) * speedMultiplier))
            }
            isGeneratingBio = false
        } catch {
            errorMessage = "שגיאה ביצירת התיאור: \(error.localizedDescription)"
            isGeneratingBio = false
        }
    }

    private func callGeminiText(prompt: String) async throws -> String {
        let apiKeys = geminiAPIKeys
        guard !apiKeys.isEmpty else {
            throw NSError(domain: "OnboardingViewModel", code: -1, userInfo: [NSLocalizedDescriptionKey: "Gemini API key not configured."])
        }

        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent"
        let url = URL(string: endpoint)!

        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]],
            "generationConfig": [
                "temperature": 0.9,
                "topP": 0.95,
                "maxOutputTokens": 1024
            ]
        ]

        let bodyData = try JSONSerialization.data(withJSONObject: body)
        var lastError: Error = NSError(domain: "OnboardingViewModel", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unknown error"])

        for apiKey in apiKeys {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.addValue("application/json", forHTTPHeaderField: "Content-Type")
            request.addValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            request.httpBody = bodyData
            request.timeoutInterval = 30

            let (data, response) = try await URLSession.shared.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

            if (200...299).contains(statusCode) {
                guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let candidates = json["candidates"] as? [[String: Any]],
                      let content = candidates.first?["content"] as? [String: Any],
                      let parts = content["parts"] as? [[String: Any]],
                      let text = parts.first?["text"] as? String else {
                    throw NSError(domain: "OnboardingViewModel", code: -1, userInfo: [NSLocalizedDescriptionKey: "שגיאה בעיבוד תגובת השרת."])
                }
                return text
            }

            lastError = NSError(domain: "OnboardingViewModel", code: statusCode, userInfo: [NSLocalizedDescriptionKey: "Gemini API status \(statusCode)"])
        }

        throw lastError
    }

    private var geminiAPIKeys: [String] {
        var keys: [String] = []
        if let primary = Bundle.main.infoDictionary?["GEMINI_API_KEY"] as? String,
           !primary.isEmpty, !primary.hasPrefix("$(") {
            keys.append(primary)
        }
        if let backup = Bundle.main.infoDictionary?["GEMINI_BACKUP_API_KEY"] as? String,
           !backup.isEmpty, !backup.hasPrefix("$(") {
            keys.append(backup)
        }
        if keys.isEmpty {
            keys.append("AIzaSyAeaFb-2QYSq1_vpHC4FmGFJfNXiLkQHM8")
            keys.append("AIzaSyA2kiqpAeYtr2b0QXh7mjrM7l2gqld-xBA")
        }
        return keys
    }

    // MARK: - Profile Image Upload

    private func uploadProfileImage(_ image: UIImage, userID: String) async throws -> String {
        guard let jpegData = ChatMediaUploader.compressImage(image, maxDimension: 600, quality: 0.8) else {
            throw ChatMediaError.compressionFailed
        }

        let fileName = "profiles/\(userID)_\(UUID().uuidString).jpg"
        let options = FileOptions(contentType: "image/jpeg", upsert: true)

        _ = try await SupabaseClientFactory.shared.storage
            .from("profile-images")
            .upload(fileName, data: jpegData, options: options)

        let publicURL = try SupabaseClientFactory.shared.storage
            .from("profile-images")
            .getPublicURL(path: fileName)

        return publicURL.absoluteString
    }

    // MARK: - Helpers

    func sanitizePhone() {
        // Keep only digits
        let numeric = phone.filter { "0123456789".contains($0) }
        // Limit to 10 digits (common for Israeli mobile/landline)
        let sanitized = numeric.count > 10 ? String(numeric.prefix(10)) : numeric
        // Only reassign if actually changed — avoids SwiftUI re-render loop
        // that hides typed characters until the next keystroke.
        if phone != sanitized {
            phone = sanitized
        }
    }

    /// Ensures the text ends with a complete sentence.
    /// If the text is over maxLength, truncates to the last complete sentence that fits.
    /// If the text doesn't end with sentence-ending punctuation, adds a period.
    private func ensureCompleteSentence(_ text: String, maxLength: Int) -> String {
        let sentenceEnders: Set<Character> = [".", "!", "?"]

        // If already under limit and ends with punctuation, return as-is
        if text.count <= maxLength {
            if let lastChar = text.last, sentenceEnders.contains(lastChar) {
                return text
            }
            // Text doesn't end with punctuation — find last sentence ending
            if let lastSentenceEnd = text.lastIndex(where: { sentenceEnders.contains($0) }) {
                let result = String(text[...lastSentenceEnd])
                // Only use if we keep at least 70% of the text
                if result.count >= text.count * 7 / 10 {
                    return result
                }
            }
            // Fallback: add a period
            return text.trimmingCharacters(in: .whitespaces) + "."
        }

        // Text is over maxLength — truncate to last complete sentence
        let truncated = String(text.prefix(maxLength))
        if let lastSentenceEnd = truncated.lastIndex(where: { sentenceEnders.contains($0) }) {
            let result = String(truncated[...lastSentenceEnd])
            if result.count >= maxLength * 5 / 10 {
                return result
            }
        }

        // Fallback: cut at last space
        if let lastSpace = truncated.lastIndex(of: " ") {
            return String(truncated[...lastSpace]).trimmingCharacters(in: .whitespaces) + "."
        }

        return truncated + "."
    }
}

// MARK: - Kid Form Data

struct KidFormData: Identifiable {
    let id = UUID()
    var name = ""
    var age = ""
    var gender: String?
    var birthdate: Date?
    var allergies: String = ""

    /// Calculates age string from birthdate.
    mutating func updateAgeFromBirthdate() {
        guard let bd = birthdate else { return }
        let components = Calendar.current.dateComponents([.year, .month], from: bd, to: Date())
        let years = components.year ?? 0
        let months = components.month ?? 0
        if years == 0 {
            age = "\(months) חודשים"
        } else if months == 0 {
            age = "\(years)"
        } else {
            age = "\(years).\(months)"
        }
    }
}

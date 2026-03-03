// IDVerificationView.swift
// Findsiter
//
// Identity verification drawer/sheet for sitters.
// Flow: Explain → Document capture (camera with frame overlay / gallery) →
//       Preview & confirm → Gemini validates → Selfie capture → Face match → Done.
// Used from both sitter onboarding (terms step) and ProfileView.

import SwiftUI
import AVFoundation

struct IDVerificationView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var manager = IDVerificationManager()

    // Document capture
    @State private var showDocumentGallery = false
    @State private var showFrameCamera = false
    @State private var documentImages: [UIImage] = []
    @State private var showSourceOptions = false

    // Selfie
    @State private var showSelfieCamera = false
    @State private var selfieImages: [UIImage] = []

    /// Called on successful verification — passes `true`.
    var onVerified: (() -> Void)?
    /// If provided, the manager will upload docs + update DB for this user ID.
    var userID: String?
    /// Birth date from onboarding personal info step — used to compare with date on ID document.
    var onboardingBirthDate: Date?
    /// First name from onboarding — used to compare with name on ID document.
    var onboardingFirstName: String?
    /// Last name from onboarding — used to compare with name on ID document.
    var onboardingLastName: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.fsGroupedBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    verificationProgress

                    ScrollView {
                        VStack(spacing: FSSpacing.lg) {
                            switch manager.currentStep {
                            case .documentCapture:
                                if manager.documentImage != nil {
                                    documentPreviewStep
                                } else {
                                    documentCaptureStep
                                }
                            case .documentProcessing:
                                processingStep(
                                    title: "מאמת את המסמך...",
                                    subtitle: "בודק תקינות אמצעי הזיהוי"
                                )
                            case .selfieCapture:
                                selfieCaptureStep
                            case .selfieProcessing:
                                processingStep(
                                    title: "מאמת זהות...",
                                    subtitle: "משווה את הפנים למסמך"
                                )
                            case .success:
                                successStep
                            case .failed(let reason):
                                failedStep(reason: reason)
                            }
                        }
                        .padding(.horizontal, FSSpacing.lg)
                        .padding(.vertical, FSSpacing.xl)
                    }

                    bottomAction
                }
            }
            .navigationTitle("אימות זהות")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if manager.currentStep != .success {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                    }
                }
            }
            .sheet(isPresented: $showDocumentGallery) {
                PhotoPickerView(selectedImages: $documentImages, selectionLimit: 1)
            }
            .fullScreenCover(isPresented: $showFrameCamera) {
                DocumentFrameCameraView { image in
                    manager.documentImage = image
                }
            }
            .fullScreenCover(isPresented: $showSelfieCamera) {
                SelfieCaptureCameraView(capturedImage: $selfieImages)
                    .ignoresSafeArea()
            }
            .onChange(of: documentImages) { _, newValue in
                if let image = newValue.last {
                    manager.documentImage = image
                }
            }
            .onChange(of: selfieImages) { _, newValue in
                if let image = newValue.last {
                    manager.selfieImage = image
                }
            }
            .interactiveDismissDisabled(manager.isProcessing)
        }
    }

    // MARK: - Progress

    private var verificationProgress: some View {
        HStack(spacing: FSSpacing.xxs) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(progressColor(for: index))
                    .frame(height: 4)
                    .animation(.spring(response: 0.3), value: manager.currentStep)
            }
        }
        .padding(.horizontal, FSSpacing.lg)
        .padding(.vertical, FSSpacing.sm)
    }

    private func progressColor(for index: Int) -> Color {
        let stepIndex: Int
        switch manager.currentStep {
        case .documentCapture, .documentProcessing: stepIndex = 0
        case .selfieCapture, .selfieProcessing: stepIndex = 1
        case .success: stepIndex = 2
        case .failed:
            // For data mismatches (name/birthdate), failure happens at document step
            // For other failures, show all segments as failed (step 2)
            stepIndex = isDataMismatchFailure ? 0 : 2
        }

        if case .failed = manager.currentStep {
            return index <= stepIndex ? Color.fsDestructive : Color.fsTertiaryFill
        }
        return index <= stepIndex ? Color.fsTint : Color.fsTertiaryFill
    }

    // MARK: - Step 1: Document Capture (initial)

    private var documentCaptureStep: some View {
        VStack(spacing: FSSpacing.lg) {
            // Header
            VStack(spacing: FSSpacing.sm) {
                Image(systemName: "person.text.rectangle")
                    .font(.system(size: 52))
                    .foregroundStyle(Color.fsTint)
                    .symbolEffect(.pulse)

                Text("סרוק אמצעי זיהוי")
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)

                Text("צלם או העלה תמונה ברורה של אמצעי זיהוי תקף. המערכת תזהה אוטומטית את סוג המסמך.")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
            }

            // Accepted documents list
            VStack(alignment: .leading, spacing: FSSpacing.sm) {
                acceptedDocRow(icon: "creditcard", text: "תעודת זהות")
                acceptedDocRow(icon: "car", text: "רישיון נהיגה")
                acceptedDocRow(icon: "globe", text: "דרכון (עם תמונה)")
            }
            .padding(FSSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.fsTint.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))

            // Capture area with inline source buttons
            VStack(spacing: FSSpacing.md) {
                Image(systemName: "doc.viewfinder")
                    .font(.system(size: 40))
                    .foregroundStyle(Color.fsTint.opacity(0.5))

                Text("בחר כיצד להעלות את המסמך")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)

                // Inline camera / gallery buttons
                HStack(spacing: FSSpacing.md) {
                    Button {
                        showFrameCamera = true
                    } label: {
                        VStack(spacing: FSSpacing.xs) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 24))
                            Text("מצלמה")
                                .font(.fsSubheadline)
                        }
                        .foregroundStyle(Color.fsTint)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.md)
                        .background(Color.fsTint.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                        .overlay(
                            RoundedRectangle(cornerRadius: FSRadius.md)
                                .strokeBorder(Color.fsTint.opacity(0.2), lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        showDocumentGallery = true
                    } label: {
                        VStack(spacing: FSSpacing.xs) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 24))
                            Text("גלריה")
                                .font(.fsSubheadline)
                        }
                        .foregroundStyle(Color.fsTint)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.md)
                        .background(Color.fsTint.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                        .overlay(
                            RoundedRectangle(cornerRadius: FSRadius.md)
                                .strokeBorder(Color.fsTint.opacity(0.2), lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(FSSpacing.lg)
            .background(Color.fsTertiaryFill)
            .clipShape(RoundedRectangle(cornerRadius: FSRadius.lg))
            .overlay(
                RoundedRectangle(cornerRadius: FSRadius.lg)
                    .strokeBorder(Color.fsTint.opacity(0.15), style: StrokeStyle(lineWidth: 1.5, dash: [8]))
            )

            // Tips
            documentTips
        }
    }

    private func acceptedDocRow(icon: String, text: String) -> some View {
        HStack(spacing: FSSpacing.sm) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(Color.fsTint)
                .frame(width: 24)
            Text(text)
                .font(.fsBody)
                .foregroundStyle(Color.fsLabel)
        }
    }

    private var documentTips: some View {
        VStack(alignment: .leading, spacing: FSSpacing.xs) {
            tipRow(icon: "checkmark.circle.fill", text: "ודא שכל ארבע הפינות של המסמך נראות")
            tipRow(icon: "checkmark.circle.fill", text: "הקפד על תאורה טובה ללא בוהק")
            tipRow(icon: "checkmark.circle.fill", text: "ודא שהטקסט והתמונה ברורים")
        }
        .padding(FSSpacing.md)
        .background(Color.fsTint.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
    }

    private func tipRow(icon: String, text: String) -> some View {
        HStack(spacing: FSSpacing.xs) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(Color.fsTint)
            Text(text)
                .font(.fsCaption)
                .foregroundStyle(Color.fsSecondaryLabel)
        }
    }

    // MARK: - Document Preview (after capture, before verification)

    private var documentPreviewStep: some View {
        VStack(spacing: FSSpacing.lg) {
            VStack(spacing: FSSpacing.sm) {
                Image(systemName: "doc.viewfinder")
                    .font(.system(size: 44))
                    .foregroundStyle(Color.fsTint)

                Text("בדוק את התמונה")
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)

                Text("ודא שהמסמך ברור, שכל הפרטים קריאים ושתמונת הפנים נראית היטב.")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
            }

            if let image = manager.documentImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 260)
                    .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                    .overlay(
                        RoundedRectangle(cornerRadius: FSRadius.md)
                            .strokeBorder(Color.fsTint.opacity(0.4), lineWidth: 2)
                    )
                    .fsShadow(.card)
            }

            Button {
                manager.documentImage = nil
                documentImages = []
            } label: {
                Label("צלם שוב", systemImage: "arrow.counterclockwise")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsTint)
            }
        }
    }

    // MARK: - Processing

    private func processingStep(title: String, subtitle: String) -> some View {
        VStack(spacing: FSSpacing.xl) {
            Spacer(minLength: FSSpacing.xxl)

            ProgressView()
                .controlSize(.large)
                .tint(Color.fsTint)

            VStack(spacing: FSSpacing.sm) {
                Text(title)
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)

                Text(subtitle)
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
            }

            Spacer(minLength: FSSpacing.xxl)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Selfie Capture

    private var selfieCaptureStep: some View {
        VStack(spacing: FSSpacing.lg) {
            // Document verified badge
            HStack(spacing: FSSpacing.xs) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.fsSuccess)
                Text("המסמך אומת בהצלחה")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSuccess)
            }
            .padding(.horizontal, FSSpacing.md)
            .padding(.vertical, FSSpacing.xs)
            .background(Color.fsSuccess.opacity(0.1))
            .clipShape(Capsule())

            VStack(spacing: FSSpacing.sm) {
                Image(systemName: "faceid")
                    .font(.system(size: 52))
                    .foregroundStyle(Color.fsTint)
                    .symbolEffect(.pulse, isActive: manager.selfieImage == nil)

                Text("צלם סלפי")
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)

                Text("צלם תמונת סלפי ברורה. נשווה אותה לתמונה שבמסמך הזיהוי.")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
            }

            if let selfie = manager.selfieImage {
                VStack(spacing: FSSpacing.sm) {
                    Image(uiImage: selfie)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 200, height: 200)
                        .clipShape(Circle())
                        .overlay(
                            Circle().strokeBorder(Color.fsSuccess, lineWidth: 3)
                        )
                        .fsShadow(.card)

                    Button {
                        manager.selfieImage = nil
                        selfieImages = []
                    } label: {
                        Label("צלם שוב", systemImage: "arrow.counterclockwise")
                            .font(.fsSubheadline)
                            .foregroundStyle(Color.fsTint)
                    }
                }
            } else {
                Button {
                    showSelfieCamera = true
                } label: {
                    VStack(spacing: FSSpacing.md) {
                        ZStack {
                            Circle()
                                .fill(Color.fsTertiaryFill)
                                .frame(width: 160, height: 160)
                            Circle()
                                .strokeBorder(Color.fsTint.opacity(0.3), style: StrokeStyle(lineWidth: 2, dash: [8]))
                                .frame(width: 160, height: 160)
                            Image(systemName: "person.fill")
                                .font(.system(size: 56))
                                .foregroundStyle(Color.fsTint.opacity(0.4))
                        }
                        Text("לחץ לצילום סלפי")
                            .font(.fsHeadline)
                            .foregroundStyle(Color.fsTint)
                    }
                }
                .buttonStyle(.plain)
            }

            // Tips
            VStack(alignment: .leading, spacing: FSSpacing.xs) {
                tipRow(icon: "checkmark.circle.fill", text: "פנה את הפנים ישר למצלמה")
                tipRow(icon: "checkmark.circle.fill", text: "ודא תאורה טובה ואחידה")
                tipRow(icon: "checkmark.circle.fill", text: "הסר כובעים ומשקפי שמש")
            }
            .padding(FSSpacing.md)
            .background(Color.fsTint.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
        }
    }

    // MARK: - Success

    private var successStep: some View {
        VStack(spacing: FSSpacing.xl) {
            Spacer(minLength: FSSpacing.xl)

            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 72))
                .foregroundStyle(Color.fsSuccess)
                .symbolEffect(.bounce, value: manager.currentStep)

            VStack(spacing: FSSpacing.sm) {
                Text("הזהות אומתה בהצלחה!")
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)

                Text("הפרופיל שלך מאומת כעת. הורים יוכלו לראות את תג האימות שלך.")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: FSSpacing.xs) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(Color.fsVerified)
                Text("בייביסיטר מאומת")
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsTint)
            }
            .padding(.horizontal, FSSpacing.lg)
            .padding(.vertical, FSSpacing.sm)
            .background(Color.fsTint.opacity(0.1))
            .clipShape(Capsule())

            Spacer(minLength: FSSpacing.xl)
        }
    }

    // MARK: - Failed

    /// Whether the failure is due to a name or birth-date mismatch (requires fixing personal info).
    private var isDataMismatchFailure: Bool {
        manager.nameMismatch != nil || manager.birthDateMismatch != nil
    }

    private func failedStep(reason: String) -> some View {
        VStack(spacing: FSSpacing.xl) {
            Spacer(minLength: FSSpacing.xl)

            Image(systemName: isDataMismatchFailure ? "exclamationmark.triangle.fill" : "xmark.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(isDataMismatchFailure ? Color.fsWarning : Color.fsDestructive)

            VStack(spacing: FSSpacing.sm) {
                Text(isDataMismatchFailure ? "הפרטים אינם תואמים" : "האימות נכשל")
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)

                Text(reason)
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, FSSpacing.md)

                if isDataMismatchFailure {
                    Text("חזור לשלב הפרטים האישיים ותקן את הנתונים, או סרוק מסמך מתאים.")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, FSSpacing.md)
                }
            }

            Spacer(minLength: FSSpacing.xl)
        }
    }

    // MARK: - Bottom Action

    @ViewBuilder
    private var bottomAction: some View {
        VStack(spacing: FSSpacing.sm) {
            switch manager.currentStep {
            case .documentCapture:
                if manager.documentImage != nil {
                    // Confirm & scan button
                    Button {
                        Task {
                            _ = await manager.verifyDocument(
                                onboardingBirthDate: onboardingBirthDate,
                                onboardingFirstName: onboardingFirstName,
                                onboardingLastName: onboardingLastName
                            )
                        }
                    } label: {
                        Label("אמת מסמך", systemImage: "checkmark.shield")
                            .font(.fsHeadline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, FSSpacing.actionButtonVPadding)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.horizontal, FSSpacing.lg)
                }

            case .selfieCapture:
                Button {
                    Task {
                        let result = await manager.verifyFaceMatch()
                        if result.isMatch {
                            // Upload docs and mark verified in DB
                            if let uid = userID ?? authViewModel.currentUser?.id {
                                do {
                                    try await manager.completeVerification(userID: uid)
                                } catch {
                                    // Upload/DB update failed — revert to failed state
                                    manager.currentStep = .failed("האימות הצליח אך העלאת המסמכים נכשלה. נסה שוב.")
                                    return
                                }
                            }
                            if var user = authViewModel.currentUser {
                                user.idVerified = true
                                authViewModel.updateUser(user)
                            }
                            onVerified?()
                        }
                    }
                } label: {
                    Text("אמת זהות")
                        .font(.fsHeadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.actionButtonVPadding)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(manager.selfieImage == nil)
                .padding(.horizontal, FSSpacing.lg)

            case .success:
                Button {
                    dismiss()
                } label: {
                    Text("סיום")
                        .font(.fsHeadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.actionButtonVPadding)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, FSSpacing.lg)

            case .failed:
                if isDataMismatchFailure {
                    // Data mismatch — offer to dismiss (go fix info) or re-scan
                    Button {
                        dismiss()
                    } label: {
                        Text("חזור לתקן את הפרטים")
                            .font(.fsHeadline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, FSSpacing.actionButtonVPadding)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.horizontal, FSSpacing.lg)

                    Button {
                        manager.reset()
                        documentImages = []
                        selfieImages = []
                    } label: {
                        Text("סרוק מסמך אחר")
                            .font(.fsSubheadline)
                            .foregroundStyle(Color.fsTint)
                    }
                    .padding(.top, FSSpacing.xxs)
                } else {
                    Button {
                        manager.reset()
                        documentImages = []
                        selfieImages = []
                    } label: {
                        Text("נסה שוב")
                            .font(.fsHeadline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, FSSpacing.actionButtonVPadding)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.horizontal, FSSpacing.lg)
                }

            case .documentProcessing, .selfieProcessing:
                EmptyView()
            }
        }
        .padding(.vertical, FSSpacing.sm)
        .background(Color.fsGroupedBackground)
    }
}

// MARK: - Document Frame Camera View

/// Full-screen camera view with a dashed document-shaped frame overlay
/// to guide the user in positioning their ID document.
struct DocumentFrameCameraView: View {

    @Environment(\.dismiss) private var dismiss
    @State private var capturedImage: UIImage?

    var onCapture: (UIImage) -> Void

    var body: some View {
        ZStack {
            // Camera preview
            DocumentCameraPreview(capturedImage: $capturedImage)
                .ignoresSafeArea()

            // Dark overlay with transparent document cutout
            DocumentFrameOverlay()
                .ignoresSafeArea()

            // UI controls on top
            VStack {
                // Top bar
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(Circle().fill(.black.opacity(0.5)))
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)

                Spacer()

                // Guide text
                Text("מקם את המסמך בתוך המסגרת")
                    .font(.fsHeadline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, FSSpacing.lg)
                    .padding(.vertical, FSSpacing.sm)
                    .background(Capsule().fill(.black.opacity(0.5)))

                Spacer()

                // Capture button
                Button {
                    // Trigger capture in the camera preview
                    NotificationCenter.default.post(name: .documentCameraCapture, object: nil)
                } label: {
                    ZStack {
                        Circle()
                            .fill(.white)
                            .frame(width: 72, height: 72)
                        Circle()
                            .strokeBorder(.white, lineWidth: 4)
                            .frame(width: 80, height: 80)
                    }
                }
                .padding(.bottom, 40)
            }
        }
        .onChange(of: capturedImage) { _, newImage in
            if let image = newImage {
                onCapture(image)
                dismiss()
            }
        }
    }
}

/// The dashed rectangular overlay with a transparent cutout for the document area.
struct DocumentFrameOverlay: View {
    var body: some View {
        GeometryReader { geo in
            let frameWidth = geo.size.width * 0.85
            let frameHeight = frameWidth * 0.63 // ~ID card aspect ratio
            let frameRect = CGRect(
                x: (geo.size.width - frameWidth) / 2,
                y: (geo.size.height - frameHeight) / 2 - 40,
                width: frameWidth,
                height: frameHeight
            )

            ZStack {
                // Dark semi-transparent background
                Color.black.opacity(0.5)

                // Clear the document area
                RoundedRectangle(cornerRadius: 12)
                    .frame(width: frameWidth, height: frameHeight)
                    .position(x: frameRect.midX, y: frameRect.midY)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()

            // Dashed border around the cutout
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.white, style: StrokeStyle(lineWidth: 2.5, dash: [10, 6]))
                .frame(width: frameWidth, height: frameHeight)
                .position(x: frameRect.midX, y: frameRect.midY)

            // Corner accents
            let cornerSize: CGFloat = 24
            let cornerWeight: CGFloat = 3.5
            let corners: [(CGFloat, CGFloat, Double)] = [
                (frameRect.minX, frameRect.minY, 0),     // top-left
                (frameRect.maxX, frameRect.minY, 90),    // top-right
                (frameRect.maxX, frameRect.maxY, 180),   // bottom-right
                (frameRect.minX, frameRect.maxY, 270),   // bottom-left
            ]

            ForEach(0..<corners.count, id: \.self) { i in
                let (x, y, angle) = corners[i]
                CornerAccent(size: cornerSize, weight: cornerWeight)
                    .foregroundStyle(Color.fsTint)
                    .rotationEffect(.degrees(angle))
                    .position(x: x, y: y)
            }
        }
        .allowsHitTesting(false)
    }
}

/// A small L-shaped corner accent for the document frame.
struct CornerAccent: Shape {
    let size: CGFloat
    let weight: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: size))
            p.addLine(to: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: size, y: 0))
            p.addLine(to: CGPoint(x: size, y: weight))
            p.addLine(to: CGPoint(x: weight, y: weight))
            p.addLine(to: CGPoint(x: weight, y: size))
            p.closeSubpath()
        }
    }
}

// MARK: - Camera Preview (AVCaptureSession wrapper)

struct DocumentCameraPreview: UIViewControllerRepresentable {
    @Binding var capturedImage: UIImage?

    func makeUIViewController(context: Context) -> DocumentCameraViewController {
        let vc = DocumentCameraViewController()
        vc.onCapture = { image in
            DispatchQueue.main.async {
                capturedImage = image
            }
        }
        return vc
    }

    func updateUIViewController(_ uiViewController: DocumentCameraViewController, context: Context) {}
}

class DocumentCameraViewController: UIViewController {

    var onCapture: ((UIImage) -> Void)?

    private let cameraSession = CameraSessionWrapper()
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override func viewDidLoad() {
        super.viewDidLoad()
        setupCamera()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(capturePhoto),
            name: .documentCameraCapture,
            object: nil
        )
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        cameraSession.stop()
        NotificationCenter.default.removeObserver(self)
    }

    private func setupCamera() {
        let session = cameraSession.session

        session.beginConfiguration()
        session.sessionPreset = .photo

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else {
            session.commitConfiguration()
            return
        }

        if session.canAddInput(input) { session.addInput(input) }
        if session.canAddOutput(cameraSession.output) { session.addOutput(cameraSession.output) }
        session.commitConfiguration()

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        previewLayer = preview

        cameraSession.start()
    }

    @objc private func capturePhoto() {
        cameraSession.capturePhoto { [weak self] image in
            DispatchQueue.main.async {
                self?.onCapture?(image)
            }
        }
    }
}

/// Wraps AVCaptureSession to handle Sendable requirements in Swift 6.
private final class CameraSessionWrapper: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    let output = AVCapturePhotoOutput()
    private var completionHandler: ((UIImage) -> Void)?

    func start() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session.startRunning()
        }
    }

    func stop() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.session.stopRunning()
        }
    }

    func capturePhoto(completion: @escaping (UIImage) -> Void) {
        completionHandler = completion
        let settings = AVCapturePhotoSettings()
        output.capturePhoto(with: settings, delegate: self)
    }

    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.completionHandler?(image)
            self?.completionHandler = nil
        }
    }
}

extension Notification.Name {
    static let documentCameraCapture = Notification.Name("documentCameraCapture")
}

// MARK: - Selfie Camera (Front-facing)

struct SelfieCaptureCameraView: UIViewControllerRepresentable {
    @Binding var capturedImage: [UIImage]
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = .front
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: SelfieCaptureCameraView

        init(_ parent: SelfieCaptureCameraView) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.dismiss()
            if let image = info[.originalImage] as? UIImage {
                parent.capturedImage.append(image)
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Preview

#Preview {
    IDVerificationView()
        .environment(AuthViewModel())
        .environment(\.layoutDirection, .rightToLeft)
}

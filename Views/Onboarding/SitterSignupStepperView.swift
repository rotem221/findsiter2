// SitterSignupStepperView.swift
// Findsiter
//
// Multi-step sitter onboarding: Personal → Location → Experience → Skills → Terms.
// Matches Roshaket's SitterSignupStepper with Apple-native UI.

import SwiftUI
import UIKit

struct SitterSignupStepperView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(OnboardingViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    @State private var verificationCompleted = false
    @State private var showVerificationSheet = false
    @State private var isAdvancing = false
    /// שדה טלפון — @State מקומי כדי שהטקסט יוצג בזמן אמת (כמו שם פרטי), עם הגבלה לספרות
    @State private var phoneInput: String = ""

    // Profile image picker
    @State private var showImageSourcePicker = false
    @State private var showImagePicker = false
    @State private var showCamera = false
    @State private var selectedImages: [UIImage] = []

    private let steps = [
        SitterStepInfo(title: "פרטים אישיים", icon: "person.fill"),
        SitterStepInfo(title: "מיקום", icon: "mappin.circle.fill"),
        SitterStepInfo(title: "ניסיון ומחיר", icon: "briefcase.fill"),
        SitterStepInfo(title: "כישורים", icon: "star.fill"),
        SitterStepInfo(title: "תנאי שימוש", icon: "doc.text.fill"),
    ]

    private let experienceOptions = [
        ("<1", "פחות משנה"),
        ("1-2", "1-2 שנים"),
        ("3-5", "3-5 שנים"),
        ("5+", "5+ שנים"),
    ]

    private let skillOptions = [
        "החלפת חיתולים",
        "הכנת ארוחות",
        "עזרה בשיעורי בית",
        "פעילויות יצירה",
        "משחקים חינוכיים",
        "קריאת סיפורים",
        "טיולים לפארק",
        "ניקיון קל",
        "עזרה במקלחת",
        "ליווי לשינה",
        "עזרה עם תינוקות",
        "משחקים בחוץ",
    ]

    var body: some View {
        @Bindable var vm = viewModel

        ZStack {
            VStack(spacing: 0) {
                // Progress bar
                stepProgressBar

                // Step content
                TabView(selection: $vm.currentStep) {
                    personalInfoStep.tag(0)
                    locationStep.tag(1)
                    experienceStep.tag(2)
                    skillsStep.tag(3)
                    termsStep.tag(4)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.easeInOut(duration: 0.3), value: viewModel.currentStep)
                .onChange(of: viewModel.currentStep) { _, newValue in
                    // Prevent swiping forward beyond the highest reached step
                    if newValue > viewModel.highestReachedStep {
                        viewModel.currentStep = viewModel.highestReachedStep
                    }
                }

                // Bottom bar
                bottomBar
            }
            .background(Color.fsGroupedBackground)
            .navigationTitle(steps[viewModel.currentStep].title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationBarBackButtonHidden(true)
            .disabled(viewModel.isLoading)
            .blur(radius: viewModel.isLoading ? 3 : 0)

            if viewModel.isLoading {
                ZStack {
                    Color.black.opacity(0.1)
                        .ignoresSafeArea()

                    VStack(spacing: FSSpacing.md) {
                        ProgressView()
                            .controlSize(.large)
                        Text("רק רגע...")
                            .font(.fsSubheadline)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                    .padding(FSSpacing.xl)
                    .background(Color.fsSecondaryBackground)
                    .clipShape(RoundedRectangle(cornerRadius: FSRadius.lg))
                    .fsShadow(.card)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut, value: viewModel.isLoading)
        .onTapGesture {
            hideKeyboard()
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    if viewModel.currentStep > 0 {
                        withAnimation { viewModel.currentStep -= 1 }
                    } else {
                        Task {
                            await viewModel.cancelOnboarding()
                            authViewModel.resetOnboardingRole()
                            dismiss()
                        }
                    }
                } label: {
                    Group {
                        if viewModel.currentStep > 0 {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.right")
                                Text("חזרה")
                            }
                            .font(.fsSubheadline)
                        } else {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                    }
                    .contentTransition(.symbolEffect(.replace))
                }
            }
        }
        .sheet(isPresented: $showVerificationSheet) {
            IDVerificationView(
                onVerified: {
                    verificationCompleted = true
                    viewModel.idVerified = true
                },
                onboardingBirthDate: viewModel.birthdate,
                onboardingFirstName: viewModel.firstName,
                onboardingLastName: viewModel.lastName
            )
            .environment(authViewModel)
        }
    }

    // MARK: - Progress Bar

    private var stepProgressBar: some View {
        HStack(spacing: FSSpacing.xxs) {
            ForEach(0..<steps.count, id: \.self) { index in
                Capsule()
                    .fill(index <= viewModel.currentStep ? Color.fsTint : Color.fsTertiaryFill)
                    .frame(height: 4)
                    .animation(.spring(response: 0.3), value: viewModel.currentStep)
            }
        }
        .padding(.horizontal, FSSpacing.lg)
        .padding(.vertical, FSSpacing.sm)
    }

    // MARK: - Step 0: Personal Info

    private var personalInfoStep: some View {
        @Bindable var vm = viewModel
        return ScrollView {
            VStack(spacing: FSSpacing.md) {

                // Profile image picker
                Button {
                    showImageSourcePicker = true
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        Group {
                            if let image = viewModel.selectedProfileImage {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Image(systemName: "person.crop.circle.fill")
                                    .resizable()
                                    .foregroundStyle(Color.fsTertiaryFill)
                            }
                        }
                        .frame(width: 100, height: 100)
                        .clipShape(Circle())

                        Image(systemName: "camera.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(6)
                            .background(Color.fsTint)
                            .clipShape(Circle())
                            .offset(x: -2, y: -2)
                    }
                }
                .buttonStyle(.plain)
                .padding(.bottom, FSSpacing.xs)
                .confirmationDialog("בחירת תמונה", isPresented: $showImageSourcePicker, titleVisibility: .visible) {
                    Button("גלריה") {
                        selectedImages = []
                        showImagePicker = true
                    }
                    Button("מצלמה") {
                        selectedImages = []
                        showCamera = true
                    }
                    if viewModel.selectedProfileImage != nil {
                        Button("הסרת תמונה", role: .destructive) {
                            viewModel.selectedProfileImage = nil
                            selectedImages = []
                        }
                    }
                }
                .sheet(isPresented: $showImagePicker) {
                    PhotoPickerView(selectedImages: $selectedImages, selectionLimit: 1)
                }
                .sheet(isPresented: $showCamera) {
                    CameraPickerView(selectedImages: $selectedImages)
                }
                .onChange(of: selectedImages) { _, newImages in
                    if let image = newImages.first {
                        viewModel.selectedProfileImage = image
                    }
                }

                OnboardingTextField(icon: "person", title: "שם פרטי", text: $vm.firstName, hasError: viewModel.invalidField == "firstName")
                OnboardingTextField(icon: "person", title: "שם משפחה", text: $vm.lastName, hasError: viewModel.invalidField == "lastName")
                OnboardingTextField(icon: "envelope", title: "אימייל", text: $vm.email, keyboard: .emailAddress, autocapitalization: false, disabled: viewModel.authEmail != nil, hasError: viewModel.invalidField == "email")
                // טלפון — מבנה זהה לשם פרטי, הגבלה לספרות בלבד
                VStack(alignment: .leading, spacing: FSSpacing.xs) {
                    Label("טלפון", systemImage: "phone")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                    TextField("טלפון", text: $phoneInput)
                        .keyboardType(.numberPad)
                        .textInputAutocapitalization(.never)
                        .font(.fsBody)
                        .foregroundStyle(Color.fsLabel)
                        .padding(.horizontal, FSSpacing.md)
                        .padding(.vertical, FSSpacing.sm)
                        .background(viewModel.invalidField == "phone" ? Color.fsDestructive.opacity(0.2) : Color.fsSecondaryBackground)
                        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                        .onChange(of: phoneInput) { _, newValue in
                            let digits = newValue.filter { "0123456789".contains($0) }
                            let sanitized = String(digits.prefix(10))
                            viewModel.phone = sanitized
                            if phoneInput != sanitized {
                                phoneInput = sanitized
                            }
                        }
                }
                .padding(.horizontal, FSSpacing.lg)
                .onAppear {
                    phoneInput = viewModel.phone
                }

                // Birthdate picker
                VStack(alignment: .leading, spacing: FSSpacing.xs) {
                    HStack {
                        Label("תאריך לידה", systemImage: "calendar")
                    }
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)

                    DatePicker(
                        "תאריך לידה",
                        selection: Binding(
                            get: { viewModel.birthdate ?? Calendar.current.date(byAdding: .year, value: -18, to: Date())! },
                            set: { viewModel.birthdate = $0 }
                        ),
                        in: ...Date(),
                        displayedComponents: .date
                    )
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: "he"))
                    .frame(maxHeight: 150)
                    .clipped()
                    .padding(FSSpacing.xs)
                    .background(viewModel.invalidField == "birthdate" ? Color.fsDestructive.opacity(0.2) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: FSRadius.sm))

                    if let bd = viewModel.birthdate {
                        let age = Calendar.current.dateComponents([.year], from: bd, to: Date()).year ?? 0
                        Text("גיל: \(age)")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                }
                .padding(.horizontal, FSSpacing.lg)

                // Gender picker
                VStack(alignment: .leading, spacing: FSSpacing.xs) {
                    Label("מין", systemImage: "person.2")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)

                    Picker("מין", selection: $vm.gender) {
                        Text("בחר/י").tag(String?.none)
                        Text("זכר").tag(String?("male"))
                        Text("נקבה").tag(String?("female"))
                        Text("מעדיפ/ה לא לציין").tag(String?("prefer_not_to_say"))
                    }
                    .pickerStyle(.segmented)
                    .padding(FSSpacing.xs)
                    .background(viewModel.invalidField == "gender" ? Color.fsDestructive.opacity(0.2) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: FSRadius.sm))
                }
                .padding(.horizontal, FSSpacing.lg)

                errorView
            }
            .padding(.vertical, FSSpacing.md)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Step 1: Location

    private var locationStep: some View {
        @Bindable var vm = viewModel
        return ScrollView {
            VStack(spacing: FSSpacing.lg) {
                LocationPickerView(
                    address: $vm.address,
                    city: $vm.city,
                    latitude: $vm.latitude,
                    longitude: $vm.longitude,
                    hasError: viewModel.invalidField == "location"
                )

                errorView
            }
            .padding(.vertical, FSSpacing.md)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Step 2: Experience & Price

    private var experienceStep: some View {
        @Bindable var vm = viewModel
        return ScrollView {
            VStack(spacing: FSSpacing.lg) {
                // Experience picker
                VStack(alignment: .leading, spacing: FSSpacing.sm) {
                    Label("ניסיון", systemImage: "briefcase")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: FSSpacing.sm) {
                        ForEach(experienceOptions, id: \.0) { value, label in
                            Button {
                                viewModel.experience = value
                            } label: {
                                Text(label)
                                    .font(.fsBody)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, FSSpacing.sm)
                                    .background(viewModel.experience == value ? Color.fsTint.opacity(0.15) : Color.fsSecondaryBackground)
                                    .foregroundStyle(viewModel.experience == value ? Color.fsTint : Color.fsLabel)
                                    .clipShape(RoundedRectangle(cornerRadius: FSRadius.sm))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: FSRadius.sm)
                                            .strokeBorder(viewModel.experience == value ? Color.fsTint : Color.clear, lineWidth: 1.5)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(FSSpacing.sm)
                    .background(viewModel.invalidField == "experience" ? Color.fsDestructive.opacity(0.2) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                }
                .padding(.horizontal, FSSpacing.lg)

                // Price range
                VStack(alignment: .leading, spacing: FSSpacing.sm) {
                    Label("טווח מחירים (לשעה)", systemImage: "sheqelsign.circle")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)

                    VStack(spacing: FSSpacing.md) {
                        HStack {
                            Text("מינימום:")
                                .font(.fsBody)
                                .foregroundStyle(Color.fsSecondaryLabel)
                            Spacer()
                            Text("\u{20AA}\(Int(viewModel.minPrice))")
                                .font(.fsHeadline)
                                .foregroundStyle(Color.fsTint)
                        }
                        Slider(value: $vm.minPrice, in: 20...200, step: 5)
                            .tint(Color.fsTint)

                        HStack {
                            Text("מקסימום:")
                                .font(.fsBody)
                                .foregroundStyle(Color.fsSecondaryLabel)
                            Spacer()
                            Text("\u{20AA}\(Int(viewModel.maxPrice))")
                                .font(.fsHeadline)
                                .foregroundStyle(Color.fsTint)
                        }
                        Slider(value: $vm.maxPrice, in: 20...200, step: 5)
                            .tint(Color.fsTint)
                    }
                }
                .padding(.horizontal, FSSpacing.lg)

                errorView
            }
            .padding(.vertical, FSSpacing.md)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Step 3: Skills & Bio

    private var skillsStep: some View {
        @Bindable var vm = viewModel
        return ScrollView {
            VStack(spacing: FSSpacing.lg) {
                // Skills
                VStack(alignment: .leading, spacing: FSSpacing.sm) {
                    Label("כישורים", systemImage: "star")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)

                    Text("בחר/י את הכישורים שלך (לפחות אחד)")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)

                    FlowLayout(spacing: FSSpacing.xs) {
                        ForEach(skillOptions, id: \.self) { skill in
                            SkillChip(
                                title: skill,
                                isSelected: viewModel.selectedSkills.contains(skill)
                            ) {
                                if viewModel.selectedSkills.contains(skill) {
                                    viewModel.selectedSkills.remove(skill)
                                } else {
                                    viewModel.selectedSkills.insert(skill)
                                }
                            }
                        }
                    }
                    .padding(FSSpacing.sm)
                    .background(viewModel.invalidField == "skills" ? Color.fsDestructive.opacity(0.2) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                }
                .padding(.horizontal, FSSpacing.lg)

                // Bio
                VStack(alignment: .leading, spacing: FSSpacing.xs) {
                    HStack {
                        Label("תיאור אישי (אופציונלי)", systemImage: "text.alignright")
                            .font(.fsSubheadline)
                            .foregroundStyle(Color.fsSecondaryLabel)

                        Spacer()

                        Button {
                            Task { await viewModel.generateBio() }
                        } label: {
                            HStack(spacing: 4) {
                                if viewModel.isGeneratingBio {
                                    ProgressView()
                                        .controlSize(.mini)
                                } else {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 13, weight: .medium))
                                }
                                Text("סיוע AI")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .padding(.horizontal, FSSpacing.sm)
                            .padding(.vertical, 4)
                            .background(viewModel.canGenerateBio ? Color.fsTint.opacity(0.12) : Color.fsTertiaryFill)
                            .foregroundStyle(viewModel.canGenerateBio ? Color.fsTint : Color.fsTertiaryLabel)
                            .clipShape(Capsule())
                        }
                        .disabled(!viewModel.canGenerateBio || viewModel.isGeneratingBio)
                    }

                    TextEditor(text: $vm.bio)
                        .frame(minHeight: 100)
                        .scrollContentBackground(.hidden)
                        .padding(FSSpacing.sm)
                        .background(Color.fsSecondaryBackground)
                        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                        .disabled(viewModel.isGeneratingBio)
                        .opacity(viewModel.isGeneratingBio ? 0.8 : 1.0)
                        .overlay(alignment: .topLeading) {
                            if viewModel.bio.isEmpty && !viewModel.isGeneratingBio {
                                Text("ספר/י קצת על עצמך...")
                                    .font(.fsBody)
                                    .foregroundStyle(Color.fsTertiaryLabel)
                                    .padding(.horizontal, FSSpacing.md)
                                    .padding(.vertical, FSSpacing.sm + 4)
                                    .allowsHitTesting(false)
                            }
                        }

                    HStack {
                        Text("\(viewModel.bio.count)/500")
                            .font(.fsCaption)
                            .foregroundStyle(viewModel.bio.count > 500 ? Color.fsDestructive : Color.fsTertiaryLabel)

                        Spacer()

                        if viewModel.aiGenerationCount > 0 {
                            Text("\(viewModel.aiGenerationCount)/3 שימושים")
                                .font(.fsCaption)
                                .foregroundStyle(Color.fsTertiaryLabel)
                        }
                    }
                }
                .padding(.horizontal, FSSpacing.lg)

                errorView
            }
            .padding(.vertical, FSSpacing.md)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Step 4: Terms + Verification Button

    private var termsStep: some View {
        @Bindable var vm = viewModel
        return ScrollView {
            VStack(spacing: FSSpacing.lg) {
                Spacer(minLength: FSSpacing.md)

                // ID Verification Button
                VStack(spacing: FSSpacing.sm) {
                    if verificationCompleted {
                        // Verified state — greyed out button with badge
                        HStack(spacing: FSSpacing.sm) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(Color.fsSuccess)
                            Text("הזהות אומתה")
                                .font(.fsHeadline)
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FSSpacing.md)
                        .background(Color.fsTertiaryFill)
                        .clipShape(RoundedRectangle(cornerRadius: FSRadius.lg))
                    } else {
                        Button {
                            showVerificationSheet = true
                        } label: {
                            HStack(spacing: FSSpacing.sm) {
                                Image(systemName: "person.text.rectangle.fill")
                                    .font(.system(size: 22))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("אמת את הזהות שלך")
                                        .font(.fsHeadline)
                                    Text("מגביר אמון ומקדם את הפרופיל")
                                        .font(.fsCaption)
                                        .foregroundStyle(Color.fsTint.opacity(0.7))
                                }
                                Spacer()
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(Color.fsTint)
                            .padding(FSSpacing.md)
                            .background(Color.fsTint.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: FSRadius.lg))
                            .overlay(
                                RoundedRectangle(cornerRadius: FSRadius.lg)
                                    .strokeBorder(Color.fsTint.opacity(0.2), lineWidth: 1.5)
                            )
                        }
                        .buttonStyle(.plain)

                        Text("ניתן לדלג ולבצע בהמשך מהגדרות הפרופיל")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsTertiaryLabel)
                    }
                }
                .padding(.horizontal, FSSpacing.lg)

                // Divider
                Divider()
                    .padding(.horizontal, FSSpacing.lg)

                // Terms section
                Image(systemName: "doc.text.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(Color.fsTint)

                Text("תנאי שימוש ומדיניות פרטיות")
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)
                    .multilineTextAlignment(.center)

                Text("כדי להשלים את ההרשמה, יש לאשר את תנאי השימוש ומדיניות הפרטיות של Findsiter.")
                    .font(.fsBody)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, FSSpacing.lg)

                HStack(alignment: .top, spacing: FSSpacing.xs) {
                    Toggle("", isOn: $vm.termsAccepted)
                        .toggleStyle(CheckboxToggleStyle())
                    Text("אני מסכים/ה לתנאי השימוש ומדיניות הפרטיות")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsLabel)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(FSSpacing.md)
                .background(viewModel.invalidField == "terms" ? Color.fsDestructive.opacity(0.2) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                .padding(.horizontal, FSSpacing.lg)

                errorView
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Bottom Bar

    private var bottomBar: some View {
        VStack(spacing: FSSpacing.sm) {
            Button {
                guard !isAdvancing else { return }
                hideKeyboard()
                let step = viewModel.currentStep
                if step < steps.count - 1 {
                    if step == 0 {
                        isAdvancing = true
                        Task {
                            if await viewModel.validatePersonalInfoAsync() {
                                let next = viewModel.currentStep + 1
                                viewModel.highestReachedStep = max(viewModel.highestReachedStep, next)
                                withAnimation { viewModel.currentStep = next }
                            }
                            isAdvancing = false
                        }
                    } else if viewModel.validateSitterStep(step) {
                        isAdvancing = true
                        let next = viewModel.currentStep + 1
                        viewModel.highestReachedStep = max(viewModel.highestReachedStep, next)
                        withAnimation { viewModel.currentStep = next }
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(400))
                            isAdvancing = false
                        }
                    }
                } else {
                    isAdvancing = true
                    Task {
                        if let user = await viewModel.submitSitterProfile() {
                            authViewModel.completeOnboarding(user: user)
                        }
                        isAdvancing = false
                    }
                }
            } label: {
                Group {
                    if viewModel.isLoading || isAdvancing {
                        ProgressView().tint(.white)
                    } else {
                        Text(viewModel.currentStep < steps.count - 1 ? "הבא" : "סיום הרשמה")
                    }
                }
                .font(.fsHeadline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, FSSpacing.actionButtonVPadding)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(viewModel.isLoading || isAdvancing)
            .padding(.horizontal, FSSpacing.lg)

            Text("שלב \(viewModel.currentStep + 1) מתוך \(steps.count)")
                .font(.fsCaption)
                .foregroundStyle(Color.fsTertiaryLabel)
        }
        .padding(.vertical, FSSpacing.sm)
        .background(Color.fsGroupedBackground)
    }

    // MARK: - Error

    @ViewBuilder
    private var errorView: some View {
        if let error = viewModel.errorMessage {
            Text(error)
                .font(.fsFootnote)
                .foregroundStyle(Color.fsDestructive)
                .multilineTextAlignment(.center)
                .padding(.horizontal, FSSpacing.lg)
                .transition(.opacity)
        }
    }

    private func hideKeyboard() {
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }
}

private struct SitterStepInfo {
    let title: String
    let icon: String
}

// MARK: - Skill Chip

struct SkillChip: View {
    let title: String
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Text(title)
                .font(.fsSubheadline)
                .padding(.horizontal, FSSpacing.sm)
                .padding(.vertical, FSSpacing.xs)
                .background(isSelected ? Color.fsTint.opacity(0.15) : Color.fsSecondaryBackground)
                .foregroundStyle(isSelected ? Color.fsTint : Color.fsLabel)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(isSelected ? Color.fsTint : Color.clear, lineWidth: 1.5)
                )
        }
        .buttonStyle(.plain)
    }
}

// FlowLayout is defined in SitterExplorerView.swift

// MARK: - Preview

#Preview {
    NavigationStack {
        SitterSignupStepperView()
            .environment(AuthViewModel())
            .environment(OnboardingViewModel())
            .environment(\.layoutDirection, .rightToLeft)
    }
}

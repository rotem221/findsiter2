// ParentSignupStepperView.swift
// Findsiter
//
// Multi-step parent onboarding: Personal Info → Location → Kids → Terms.
// Matches Roshaket's ParentSignupStepper with Apple-native UI.

import SwiftUI

struct ParentSignupStepperView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(OnboardingViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss
    @State private var isAdvancing = false
    /// שדה טלפון — @State מקומי כדי שהטקסט יוצג בזמן אמת (כמו שם פרטי), עם הגבלה לספרות
    @State private var phoneInput: String = ""

    // Profile image picker
    @State private var showImageSourcePicker = false
    @State private var showImagePicker = false
    @State private var showCamera = false
    @State private var selectedImages: [UIImage] = []

    private let steps = [
        StepInfo(title: "פרטים אישיים", icon: "person.fill"),
        StepInfo(title: "מיקום", icon: "mappin.circle.fill"),
        StepInfo(title: "ילדים", icon: "figure.2.and.child.holdinghands"),
        StepInfo(title: "תנאי שימוש", icon: "doc.text.fill"),
    ]

    var body: some View {
        @Bindable var vm = viewModel

        ZStack {
            VStack(spacing: 0) {
                // Progress indicator
                stepProgressBar

                // Step content
                TabView(selection: $vm.currentStep) {
                    personalInfoStep.tag(0)
                    locationStep.tag(1)
                    kidsStep.tag(2)
                    termsStep.tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.easeInOut(duration: 0.3), value: viewModel.currentStep)
                .onChange(of: viewModel.currentStep) { _, newValue in
                    // Prevent swiping forward beyond the highest reached step
                    if newValue > viewModel.highestReachedStep {
                        viewModel.currentStep = viewModel.highestReachedStep
                    }
                }

                // Bottom navigation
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

                OnboardingTextField(
                    icon: "person",
                    title: "שם פרטי",
                    text: $vm.firstName,
                    hasError: viewModel.invalidField == "firstName"
                )

                OnboardingTextField(
                    icon: "person",
                    title: "שם משפחה",
                    text: $vm.lastName,
                    hasError: viewModel.invalidField == "lastName"
                )

                OnboardingTextField(
                    icon: "envelope",
                    title: "אימייל",
                    text: $vm.email,
                    keyboard: .emailAddress,
                    autocapitalization: false,
                    disabled: viewModel.authEmail != nil,
                    hasError: viewModel.invalidField == "email"
                )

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

    // MARK: - Step 2: Kids

    private var kidsStep: some View {
        @Bindable var vm = viewModel
        return ScrollView {
            VStack(spacing: FSSpacing.md) {
                ForEach(Array(viewModel.kids.enumerated()), id: \.element.id) { index, kid in
                    KidFormCard(
                        kid: Binding(
                            get: { viewModel.kids[index] },
                            set: { viewModel.kids[index] = $0 }
                        ),
                        index: index,
                        onRemove: { viewModel.removeKid(at: index) },
                        showRemove: viewModel.kids.count > 1,
                        hasError: viewModel.invalidField == "kids"
                    )
                }

                Button {
                    viewModel.addKid()
                } label: {
                    Label("הוסף ילד/ה", systemImage: "plus.circle.fill")
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsTint)
                }
                .padding(.top, FSSpacing.sm)

                errorView
            }
            .padding(.vertical, FSSpacing.md)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Step 3: Terms

    private var termsStep: some View {
        @Bindable var vm = viewModel
        return ScrollView {
            VStack(spacing: FSSpacing.lg) {
                Spacer(minLength: FSSpacing.xl)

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
                    } else if viewModel.validateParentStep(step) {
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
                        if let user = await viewModel.submitParentProfile() {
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

            // Step indicator text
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

// MARK: - Step Info

private struct StepInfo {
    let title: String
    let icon: String
}

// MARK: - Preview

#Preview {
    NavigationStack {
        ParentSignupStepperView()
            .environment(AuthViewModel())
            .environment(OnboardingViewModel())
            .environment(\.layoutDirection, .rightToLeft)
    }
}

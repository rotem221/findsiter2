// IntroView.swift
// Findsiter
//
// 4-step onboarding flow matching Roshaket's IntroScreen.
// Slides: Welcome → Vision → Comfort → Auth (sign-in / sign-up).
// Uses Lottie animations with light/dark mode variants.
// Uses FindsiterLogo imageset with automatic light/dark switching.
// Marks intro as seen via @AppStorage so it only shows once.

import SwiftUI
import Lottie
import WebKit

// MARK: - Intro Slide Model

private struct IntroSlide: Identifiable {
    let id: Int
    let title: String
    let content: String
    /// Light-mode Lottie JSON filename (without extension).
    let lightAnimation: String
    /// Dark-mode Lottie JSON filename (without extension).
    let darkAnimation: String
    let isLast: Bool

    init(id: Int, title: String, content: String,
         lightAnimation: String, darkAnimation: String? = nil,
         isLast: Bool = false) {
        self.id = id
        self.title = title
        self.content = content
        self.lightAnimation = lightAnimation
        self.darkAnimation = darkAnimation ?? lightAnimation
        self.isLast = isLast
    }
}

private let introSlides: [IntroSlide] = [
    IntroSlide(
        id: 0,
        title: "ברוכים הבאים ל-FindSiter",
        content: "האפליקציה הראשונה בישראל שמחברת בין הורים לבייביסיטר תוצרת כחול לבן בצורה בטוחה ואמינה.",
        lightAnimation: "Baby"
    ),
    IntroSlide(
        id: 1,
        title: "חזון ומטרות",
        content: "מטרת העל שלנו היא חיבור ישיר בין הורים לבייביסיטרים תוך שימוש בטכנולוגיות הכי חדשניות על מנת לייצר אמינות ונוחות בין שני הצדדים.",
        lightAnimation: "BabyCare",
        darkAnimation: "BabyCare2Dark"
    ),
    IntroSlide(
        id: 2,
        title: "תרגישו בנוח",
        content: "תהליך זיהוי מתקדם ומקצועי בעל בקרות מבוצע בתהליך ההרשמה, שקיפות מלאה אודות הבייביסיטר ומערכת צ׳אט מלאה על מנת לייצר תחושת בטחון מלאה.",
        lightAnimation: "BabyCare2",
        darkAnimation: "BabyCareDark"
    ),
    IntroSlide(
        id: 3,
        title: "בואו נצא לדרך!",
        content: "בחרו כיצד תרצו להתקדם",
        lightAnimation: "Confetti",
        isLast: true
    ),
]

// MARK: - IntroView

private let termsOfUseURL = URL(string: "https://findsiter.com/legal/terms")!
private let privacyPolicyURL = URL(string: "https://findsiter.com/legal/privacy")!

struct IntroView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("intro_seen") private var introSeen = false
    @State private var currentPage = 0
    @State private var isSignUp = false
    @State private var webViewURL: URL?
    @State private var webViewTitle: String = ""

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.fsBackground.ignoresSafeArea()

            // Tap anywhere on background to dismiss keyboard
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    hideKeyboard()
                }

            VStack(spacing: 0) {
                // Top bar
                topBar

                // Page content — fills all available space
                TabView(selection: $currentPage) {
                    ForEach(introSlides) { slide in
                        if slide.isLast {
                            authSlide(slide)
                                .tag(slide.id)
                        } else {
                            infoSlide(slide)
                                .tag(slide.id)
                        }
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.spring(response: 0.4), value: currentPage)
                .onChange(of: currentPage) { _, newPage in
                    if newPage < introSlides.count - 1 {
                        hideKeyboard()
                    }
                }
            }

            // Bottom area: page dots + next button
            // Pinned at the bottom; stays behind the keyboard
            bottomControls
                .ignoresSafeArea(.keyboard)
        }
        .sheet(isPresented: Binding(
            get: { webViewURL != nil },
            set: { if !$0 { webViewURL = nil; webViewTitle = "" } }
        )) {
            if let url = webViewURL {
                WebViewSheet(url: url, title: webViewTitle)
            }
        }
        .onAppear {
            if introSeen {
                currentPage = introSlides.count - 1
            }
        }
    }

    // MARK: - Top Bar

    @ViewBuilder
    private var topBar: some View {
        HStack {
            Spacer()
            if currentPage < introSlides.count - 1 {
                Button {
                    withAnimation(.spring(response: 0.4)) {
                        currentPage = introSlides.count - 1
                    }
                } label: {
                    Text("דלג")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .padding(.horizontal, FSSpacing.md)
                        .padding(.vertical, FSSpacing.actionButtonVPadding)
                }
            } else {
                Button {
                    introSeen = true
                    authViewModel.continueAsGuest()
                } label: {
                    Text("המשך כאורח")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .padding(.horizontal, FSSpacing.md)
                        .padding(.vertical, FSSpacing.xs)
                }
            }
        }
        .padding(.horizontal, FSSpacing.sm)
        .padding(.top, FSSpacing.xs)
    }

    // MARK: - Bottom Controls (dots + button)

    @ViewBuilder
    private var bottomControls: some View {
        VStack(spacing: FSSpacing.md) {
            // Custom page indicator
            HStack(spacing: FSSpacing.xs) {
                ForEach(introSlides) { slide in
                    Capsule()
                        .fill(currentPage == slide.id ? Color.fsTint : Color.fsTertiaryFill)
                        .frame(
                            width: currentPage == slide.id ? 28 : 8,
                            height: 8
                        )
                        .animation(.spring(response: 0.3), value: currentPage)
                }
            }

            // Next button (only on info pages)
            if currentPage < introSlides.count - 1 {
                Button {
                    withAnimation(.spring(response: 0.4)) {
                        currentPage += 1
                    }
                } label: {
                    HStack(spacing: FSSpacing.xs) {
                        Text("הבא")
                            .font(.fsHeadline)
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, FSSpacing.actionButtonVPadding)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, FSSpacing.lg)
            }
        }
        .padding(.vertical, FSSpacing.sm)
        .padding(.bottom, FSSpacing.md)
        .frame(maxWidth: .infinity)
        .background(Color.fsBackground)
    }

    // MARK: - Info Slide (Slides 1-3)

    @ViewBuilder
    private func infoSlide(_ slide: IntroSlide) -> some View {
        VStack(spacing: FSSpacing.lg) {
            Spacer()

            // Lottie Animation
            LottieAnimationView(
                name: colorScheme == .dark ? slide.darkAnimation : slide.lightAnimation
            )
            .frame(height: 240)
            .padding(.horizontal, FSSpacing.lg)

            // Text content
            VStack(spacing: FSSpacing.sm) {
                Text(slide.title)
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)
                    .multilineTextAlignment(.center)

                Text(slide.content)
                    .font(.fsBody)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }
            .padding(.horizontal, FSSpacing.lg)

            Spacer()
            Spacer()
        }
    }

    // MARK: - Auth Slide (Last page — Sign In / Sign Up)

    @ViewBuilder
    private func authSlide(_ slide: IntroSlide) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: FSSpacing.sm) {
                // Logo with confetti overlay — compact spacing
                ZStack {
                    // Confetti behind logo
                    LottieAnimationView(name: "Confetti", loopMode: .playOnce)
                        .frame(width: 240, height: 240)
                        .opacity(currentPage == slide.id ? 1 : 0)

                    // FindSiter Logo — auto switches light/dark via Asset Catalog (larger on sign-in only)
                    Image("FindsiterLogo")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: isSignUp ? 218 : 280, height: isSignUp ? 87 : 112)
                        .animation(.easeInOut(duration: 0.3), value: isSignUp)
                }
                .frame(height: isSignUp ? 110 : 160)
                .clipped()

                Text(slide.title)
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)

                // Auth content (Form, Verification, or Reset)
                authContent(for: slide)
                
                // Extra bottom padding to keep content above the dots overlay
                Spacer(minLength: 100)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .overlay(alignment: .top) {
            // Success Overlay (optional, matching Roshaket's showSuccessScreen)
            if authViewModel.isAuthenticated {
                Color.fsBackground.ignoresSafeArea()
                    .overlay {
                        VStack(spacing: FSSpacing.lg) {
                            LottieAnimationView(name: "Confetti")
                                .frame(width: 200, height: 200)
                            Text("מצוין! התחברת בהצלחה")
                                .font(.fsTitle)
                                .foregroundStyle(Color.fsLabel)
                        }
                    }
                    .transition(.opacity)
            }
        }
    }

    // MARK: - Auth Slide Switcher

    @ViewBuilder
    private func authContent(for slide: IntroSlide) -> some View {
        if authViewModel.resetStep != .idle {
            passwordResetView
        } else if authViewModel.signupStep == .verifyCode {
            verificationView
        } else {
            authForm
        }
    }

    // MARK: - Auth Form

    @ViewBuilder
    private var authForm: some View {
        @Bindable var vm = authViewModel

        VStack(spacing: FSSpacing.md) {
            AuthTextField(
                icon: "envelope",
                placeholder: "אימייל",
                text: $vm.email,
                contentType: .emailAddress,
                keyboard: .emailAddress,
                autocapitalization: .never
            )
            .padding(.horizontal, FSSpacing.lg)

            VStack(alignment: .leading, spacing: FSSpacing.xs) {
                AuthSecureField(
                    icon: "lock",
                    placeholder: "סיסמה",
                    text: $vm.password,
                    contentType: isSignUp ? .newPassword : .password
                )
                .padding(.horizontal, FSSpacing.lg)
                
                if !isSignUp {
                    Button {
                        withAnimation {
                            authViewModel.resetStep = .email
                        }
                    } label: {
                        Text("שכחתי סיסמה")
                            .font(.fsFootnote)
                            .foregroundStyle(Color.fsTint)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, FSSpacing.lg)
                }
            }

            if isSignUp {
                AuthSecureField(
                    icon: "lock",
                    placeholder: "אימות סיסמה",
                    text: $vm.confirmPassword,
                    contentType: .newPassword
                )
                .padding(.horizontal, FSSpacing.lg)
                
                HStack(alignment: .top, spacing: FSSpacing.xs) {
                    Toggle("", isOn: $vm.termsAccepted)
                        .toggleStyle(CheckboxToggleStyle())
                    HStack(spacing: 4) {
                        Text("אני מאשר/ת את")
                            .font(.fsFootnote)
                        Button {
                            webViewURL = termsOfUseURL
                            webViewTitle = "תנאי שימוש"
                        } label: {
                            Text("תנאי השימוש")
                                .font(.fsFootnote)
                                .foregroundStyle(Color.fsTint)
                                .underline()
                        }
                        .buttonStyle(.plain)
                        Text("ו")
                            .font(.fsFootnote)
                        Button {
                            webViewURL = privacyPolicyURL
                            webViewTitle = "מדיניות פרטיות"
                        } label: {
                            Text("מדיניות הפרטיות")
                                .font(.fsFootnote)
                                .foregroundStyle(Color.fsTint)
                                .underline()
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .rightToLeft)
                }
                .padding(.horizontal, FSSpacing.lg)
            }

            // Error message
            if let error = authViewModel.errorMessage {
                Text(error)
                    .font(.fsFootnote)
                    .foregroundStyle(Color.fsDestructive)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, FSSpacing.lg)
            }

            // Primary action
            Button {
                hideKeyboard()
                Task {
                    if isSignUp {
                        await authViewModel.signUp()
                    } else {
                        await authViewModel.signIn()
                    }
                    if authViewModel.isAuthenticated {
                        introSeen = true
                    }
                }
            } label: {
                Group {
                    if authViewModel.isLoading {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text(isSignUp ? "הרשמה" : "התחברות")
                    }
                }
                .font(.fsHeadline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, FSSpacing.actionButtonVPadding)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(authViewModel.isLoading)
            .padding(.horizontal, FSSpacing.lg)
            
            OrDivider()
                .padding(.horizontal, FSSpacing.lg)
            
            SocialLoginButtons()
                .padding(.horizontal, FSSpacing.lg)
            
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    isSignUp.toggle()
                    authViewModel.errorMessage = nil
                }
            } label: {
                Text(isSignUp ? "כבר יש לך חשבון? התחבר" : "אין לך חשבון? הירשם")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsTint)
            }
        }
    }

    // MARK: - Verification View

    @ViewBuilder
    private var verificationView: some View {
        @Bindable var vm = authViewModel
        VStack(spacing: FSSpacing.lg) {
            VStack(spacing: FSSpacing.xs) {
                Text("אימות אימייל")
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)
                Text("שלחנו קוד בן 6 ספרות ל-\(authViewModel.email)")
                    .font(.fsFootnote)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, FSSpacing.lg)

            AuthTextField(
                icon: "number",
                placeholder: "קוד אימות (6 ספרות)",
                text: $vm.resetCode, // Reusing resetCode for convenience or add field
                keyboard: .numberPad
            )
            .padding(.horizontal, FSSpacing.lg)
            .onChange(of: authViewModel.resetCode) { _, newValue in
                if newValue.count == 6 {
                    hideKeyboard()
                    Task {
                        await authViewModel.verifyEmailCode(code: newValue)
                    }
                }
            }

            if let error = authViewModel.errorMessage {
                Text(error)
                    .font(.fsFootnote)
                    .foregroundStyle(Color.fsDestructive)
                    .padding(.horizontal, FSSpacing.lg)
            }

            VStack(spacing: FSSpacing.md) {
                Button {
                    Task { await authViewModel.resendVerification() }
                } label: {
                    Text(authViewModel.canResend ? "שלח קוד שוב" : "ניתן לשלוח שוב בעוד \(authViewModel.resendTimer) שניות")
                        .font(.fsSubheadline)
                        .foregroundStyle(authViewModel.canResend ? Color.fsTint : Color.fsSecondaryLabel)
                }
                .disabled(!authViewModel.canResend)

                Button {
                    authViewModel.signupStep = .form
                } label: {
                    Text("חזרה להרשמה")
                        .font(.fsFootnote)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }
            }
        }
    }

    // MARK: - Password Reset View

    @ViewBuilder
    private var passwordResetView: some View {
        @Bindable var vm = authViewModel
        VStack(spacing: FSSpacing.lg) {
            Text("איפוס סיסמה")
                .font(.fsTitle)
                .foregroundStyle(Color.fsLabel)
            
            switch authViewModel.resetStep {
            case .email:
                VStack(spacing: FSSpacing.md) {
                    Text("הזן את כתובת האימייל שלך כדי לקבל קוד לאיפוס הסיסמה")
                        .font(.fsFootnote)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, FSSpacing.lg)

                    AuthTextField(icon: "envelope", placeholder: "אימייל", text: $vm.email, contentType: .emailAddress, keyboard: .emailAddress, autocapitalization: .never)
                        .padding(.horizontal, FSSpacing.lg)
                    
                    actionButton(title: "שלח קוד") {
                        await authViewModel.requestReset()
                    }
                }
            case .code:
                VStack(spacing: FSSpacing.md) {
                    Text("הזן את הקוד שנשלח ל-\(authViewModel.resetEmail)")
                        .font(.fsFootnote)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, FSSpacing.lg)
                    
                    AuthTextField(icon: "number", placeholder: "קוד (6 ספרות)", text: $vm.resetCode, keyboard: .numberPad)
                        .padding(.horizontal, FSSpacing.lg)
                    
                    actionButton(title: "אמת קוד") {
                        await authViewModel.verifyResetCode()
                    }
                }
            case .newPassword:
                VStack(spacing: FSSpacing.md) {
                    AuthSecureField(icon: "lock", placeholder: "סיסמה חדשה", text: $vm.newPassword, contentType: .newPassword)
                        .padding(.horizontal, FSSpacing.lg)
                    AuthSecureField(icon: "lock", placeholder: "אימות סיסמה חדשה", text: $vm.confirmNewPassword, contentType: .newPassword)
                        .padding(.horizontal, FSSpacing.lg)
                    
                    actionButton(title: "עדכן סיסמה") {
                        await authViewModel.performResetPassword()
                    }
                }
            default: EmptyView()
            }
            
            if let error = authViewModel.errorMessage {
                Text(error)
                    .font(.fsFootnote)
                    .foregroundStyle(Color.fsDestructive)
                    .padding(.horizontal, FSSpacing.lg)
            }
            
            Button {
                authViewModel.resetStep = .idle
                authViewModel.errorMessage = nil
            } label: {
                Text("ביטול")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
            }
        }
    }

    private func actionButton(title: String, action: @escaping () async -> Void) -> some View {
        Button {
            hideKeyboard()
            Task { await action() }
        } label: {
            Group {
                if authViewModel.isLoading {
                    ProgressView().tint(.white)
                } else {
                    Text(title)
                }
            }
            .font(.fsHeadline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, FSSpacing.actionButtonVPadding)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(authViewModel.isLoading)
        .padding(.horizontal, FSSpacing.lg)
    }

    // MARK: - Keyboard Dismiss Helper

    private func hideKeyboard() {
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }
}

// MARK: - Lottie Animation Wrapper

struct LottieAnimationView: View {
    let name: String
    var loopMode: LottieLoopMode = .loop

    @State private var playbackMode: LottiePlaybackMode = .paused

    var body: some View {
        LottieView(animation: .named(name))
            .playbackMode(playbackMode)
            .animationSpeed(1.0)
            .onAppear {
                switch loopMode {
                case .loop:
                    playbackMode = .playing(.toProgress(1, loopMode: .loop))
                default:
                    playbackMode = .playing(.toProgress(1, loopMode: .playOnce))
                }
            }
    }
}

// MARK: - Preview

#Preview {
    IntroView()
        .environment(AuthViewModel())
        .environment(\.layoutDirection, .rightToLeft)
}

#Preview("Dark Mode") {
    IntroView()
        .environment(AuthViewModel())
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
}

// MARK: - Checkbox Toggle Style

struct CheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(configuration.isOn ? Color.fsTint : Color.fsTertiaryLabel)
                    .font(.system(size: 20))
                configuration.label
            }
        }
        .buttonStyle(.plain)
    }
}

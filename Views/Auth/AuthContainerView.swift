// AuthContainerView.swift
// Findsiter
//
// Container for sign-in / sign-up forms.
// Refined to match exactly the style and content of IntroView's auth slide.
// Supports sign-in, sign-up, email verification, and password reset.

import SwiftUI

private let termsOfUseURL = URL(string: "https://findsiter.com/legal/terms")!
private let privacyPolicyURL = URL(string: "https://findsiter.com/legal/privacy")!

struct AuthContainerView: View {

    @Environment(AuthViewModel.self) private var viewModel
    @State private var isSignUp = false
    @State private var webViewURL: URL?
    @State private var webViewTitle: String = ""

    var body: some View {
        @Bindable var vm = viewModel

        NavigationStack {
            ZStack {
                Color(red: 247/255, green: 241/255, blue: 236/255).ignoresSafeArea()
                
                // Tap to dismiss keyboard
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        hideKeyboard()
                    }

                ScrollView(showsIndicators: false) {
                    VStack(spacing: FSSpacing.sm) {
                        // Logo Header
                        Image("FindsiterLogo")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: isSignUp ? 218 : 280, height: isSignUp ? 87 : 112)
                            .padding(.top, FSSpacing.xxl)
                            .animation(.easeInOut(duration: 0.3), value: isSignUp)

                        Text(isSignUp ? "בואו נצא לדרך!" : "ברוכים הבאים")
                            .font(.fsTitle)
                            .foregroundStyle(Color.fsLabel)
                            .padding(.bottom, FSSpacing.lg)

                        // Content Switcher
                        if viewModel.resetStep != .idle {
                            passwordResetView
                        } else if viewModel.signupStep == .verifyCode {
                            verificationView
                        } else {
                            authForm
                        }
                        
                        Spacer(minLength: FSSpacing.xxl)
                    }
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .sheet(isPresented: Binding(
                get: { webViewURL != nil },
                set: { if !$0 { webViewURL = nil; webViewTitle = "" } }
            )) {
                if let url = webViewURL {
                    WebViewSheet(url: url, title: webViewTitle)
                }
            }
        }
    }

    // MARK: - Auth Form

    @ViewBuilder
    private var authForm: some View {
        @Bindable var vm = viewModel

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
                            viewModel.resetStep = .email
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
            if let error = viewModel.errorMessage {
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
                        await viewModel.signUp()
                    } else {
                        await viewModel.signIn()
                    }
                }
            } label: {
                Group {
                    if viewModel.isLoading {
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
            .disabled(viewModel.isLoading)
            .padding(.horizontal, FSSpacing.lg)
            
            OrDivider()
                .padding(.horizontal, FSSpacing.lg)
            
            SocialLoginButtons()
                .padding(.horizontal, FSSpacing.lg)
            
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    isSignUp.toggle()
                    viewModel.errorMessage = nil
                }
            } label: {
                Text(isSignUp ? "כבר יש לך חשבון? התחבר" : "אין לך חשבון? הירשם")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsTint)
            }
            
            Button {
                viewModel.continueAsGuest()
            } label: {
                Text("המשך כאורח")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .padding(.vertical, FSSpacing.xs)
            }
        }
    }

    // MARK: - Verification View

    @ViewBuilder
    private var verificationView: some View {
        @Bindable var vm = viewModel
        VStack(spacing: FSSpacing.lg) {
            VStack(spacing: FSSpacing.xs) {
                Text("אימות אימייל")
                    .font(.fsTitle)
                    .foregroundStyle(Color.fsLabel)
                Text("שלחנו קוד בן 6 ספרות ל-\(viewModel.email)")
                    .font(.fsFootnote)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, FSSpacing.lg)

            AuthTextField(
                icon: "number",
                placeholder: "קוד אימות (6 ספרות)",
                text: $vm.resetCode,
                keyboard: .numberPad
            )
            .padding(.horizontal, FSSpacing.lg)
            .onChange(of: viewModel.resetCode) { _, newValue in
                if newValue.count == 6 {
                    hideKeyboard()
                    Task {
                        await viewModel.verifyEmailCode(code: newValue)
                    }
                }
            }

            if let error = viewModel.errorMessage {
                Text(error)
                    .font(.fsFootnote)
                    .foregroundStyle(Color.fsDestructive)
                    .padding(.horizontal, FSSpacing.lg)
            }

            VStack(spacing: FSSpacing.md) {
                Button {
                    Task { await viewModel.resendVerification() }
                } label: {
                    Text(viewModel.canResend ? "שלח קוד שוב" : "ניתן לשלוח שוב בעוד \(viewModel.resendTimer) שניות")
                        .font(.fsSubheadline)
                        .foregroundStyle(viewModel.canResend ? Color.fsTint : Color.fsSecondaryLabel)
                }
                .disabled(!viewModel.canResend)

                Button {
                    viewModel.signupStep = .form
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
        @Bindable var vm = viewModel
        VStack(spacing: FSSpacing.lg) {
            Text("איפוס סיסמה")
                .font(.fsTitle)
                .foregroundStyle(Color.fsLabel)
            
            switch viewModel.resetStep {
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
                        await viewModel.requestReset()
                    }
                }
            case .code:
                VStack(spacing: FSSpacing.md) {
                    Text("הזן את הקוד שנשלח ל-\(viewModel.resetEmail)")
                        .font(.fsFootnote)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, FSSpacing.lg)
                    
                    AuthTextField(icon: "number", placeholder: "קוד (6 ספרות)", text: $vm.resetCode, keyboard: .numberPad)
                        .padding(.horizontal, FSSpacing.lg)
                    
                    actionButton(title: "אמת קוד") {
                        await viewModel.verifyResetCode()
                    }
                }
            case .newPassword:
                VStack(spacing: FSSpacing.md) {
                    AuthSecureField(icon: "lock", placeholder: "סיסמה חדשה", text: $vm.newPassword, contentType: .newPassword)
                        .padding(.horizontal, FSSpacing.lg)
                    AuthSecureField(icon: "lock", placeholder: "אימות סיסמה חדשה", text: $vm.confirmNewPassword, contentType: .newPassword)
                        .padding(.horizontal, FSSpacing.lg)
                    
                    actionButton(title: "עדכן סיסמה") {
                        await viewModel.performResetPassword()
                    }
                }
            default: EmptyView()
            }
            
            if let error = viewModel.errorMessage {
                Text(error)
                    .font(.fsFootnote)
                    .foregroundStyle(Color.fsDestructive)
                    .padding(.horizontal, FSSpacing.lg)
            }
            
            Button {
                viewModel.resetStep = .idle
                viewModel.errorMessage = nil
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
                if viewModel.isLoading {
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
        .disabled(viewModel.isLoading)
        .padding(.horizontal, FSSpacing.lg)
    }

    // MARK: - Keyboard Dismiss Helper

    private func hideKeyboard() {
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }
}

#Preview {
    AuthContainerView()
        .environment(AuthViewModel())
}

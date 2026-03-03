// AuthPromptSheet.swift
// Findsiter
//
// A sheet presented when a guest user tries to access restricted features.
// Now serves as the primary, unified login component for the entire app.
// Matches exactly the style and content of IntroView's auth slide.

import SwiftUI

private let termsOfUseURL = URL(string: "https://findsiter.com/legal/terms")!
private let privacyPolicyURL = URL(string: "https://findsiter.com/legal/privacy")!

struct AuthPromptSheet: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var isSignUp = false
    @State private var webViewURL: URL?
    @State private var webViewTitle: String = ""

    var body: some View {
        @Bindable var vm = authViewModel

        NavigationStack {
            ZStack {
                Color.fsWarmBackground.ignoresSafeArea()
                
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
                            .padding(.top, FSSpacing.xl)
                            .animation(.easeInOut(duration: 0.3), value: isSignUp)

                        Text(isSignUp ? "בואו נצא לדרך!" : "ברוכים הבאים")
                            .font(.fsTitle)
                            .foregroundStyle(Color.fsLabel)
                            .padding(.bottom, FSSpacing.lg)

                        // Content Switcher
                        if authViewModel.resetStep != .idle {
                            passwordResetView
                        } else if authViewModel.signupStep == .verifyCode {
                            verificationView
                        } else {
                            authForm
                        }
                        
                        Spacer(minLength: FSSpacing.xxl)
                    }
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.title3)
                            .foregroundStyle(Color.fsTertiaryLabel)
                    }
                    .buttonStyle(.plain)
                }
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
                        dismiss()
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
            
            SocialLoginButtons {
                dismiss()
            }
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
            
            Button {
                authViewModel.continueAsGuest()
                dismiss()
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
                text: $vm.resetCode,
                keyboard: .numberPad
            )
            .padding(.horizontal, FSSpacing.lg)
            .onChange(of: authViewModel.resetCode) { _, newValue in
                if newValue.count == 6 {
                    hideKeyboard()
                    Task {
                        await authViewModel.verifyEmailCode(code: newValue)
                        if authViewModel.isAuthenticated {
                            dismiss()
                        }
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
                        if authViewModel.isAuthenticated {
                            dismiss()
                        }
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

#Preview {
    AuthPromptSheet()
        .environment(AuthViewModel())
}

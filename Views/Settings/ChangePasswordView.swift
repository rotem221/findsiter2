// ChangePasswordView.swift
// Findsiter
//
// Allows users to reset/change their password using email verification code.
// Flow:
// 1. Enter new password & confirm.
// 2. Click "Save" -> sends code to email.
// 3. Enter code -> Verify code.
// 4. Reset password.

import SwiftUI

struct ChangePasswordView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthViewModel.self) private var authViewModel
    
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var verificationCode = ""
    @State private var codeSent = false
    @State private var codeVerified = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    
    // Focus management for code input
    @FocusState private var isCodeFocused: Bool
    
    var body: some View {
        NavigationStack {
            Form {
                if !codeSent {
                    passwordSection
                } else if !codeVerified {
                    codeSection
                } else {
                    finalResetSection
                }
                
                if let error = errorMessage {
                    Section {
                        Text(error)
                            .foregroundStyle(.red)
                            .font(.fsCaption)
                    }
                }
            }
            .navigationTitle(codeSent ? "אימות קוד" : "שינוי סיסמה")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("ביטול") { dismiss() }
                }
                
                ToolbarItem(placement: .confirmationAction) {
                    if !codeSent {
                        Button("שמירה") {
                            sendCode()
                        }
                        .disabled(newPassword.isEmpty || confirmPassword.isEmpty || isLoading)
                    } else if !codeVerified {
                        Button("אימות") {
                            verifyCode()
                        }
                        .disabled(verificationCode.count != 6 || isLoading)
                    } else {
                         Button("אישור") {
                             resetPassword()
                         }
                         .disabled(isLoading)
                    }
                }
            }
            .alert("הצלחה", isPresented: .constant(successMessage != nil)) {
                Button("אישור") {
                    dismiss()
                }
            } message: {
                Text(successMessage ?? "")
            }
        }
    }
    
    // MARK: - Sections
    
    private var passwordSection: some View {
        Section(header: Text("סיסמה חדשה"), footer: Text("לאחר לחיצה על 'שמירה' יישלח אליך קוד לאימות.")) {
            SecureField("סיסמה חדשה", text: $newPassword)
                .textContentType(.newPassword)
            
            SecureField("אימות סיסמה", text: $confirmPassword)
                .textContentType(.newPassword)
            
            if !newPassword.isEmpty && !confirmPassword.isEmpty {
                if newPassword == confirmPassword {
                    Label("הסיסמאות תואמות", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Label("הסיסמאות אינן תואמות", systemImage: "xmark.circle.fill")
                        .foregroundStyle(.red)
                }
            }
        }
    }
    
    private var codeSection: some View {
        Section(header: Text("קוד אימות"), footer: Text("הזן את הקוד בן 6 הספרות שנשלח לאימייל שלך.")) {
            TextField("קוד אימות", text: $verificationCode)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($isCodeFocused)
                .onChange(of: verificationCode) { _, newValue in
                    if newValue.count > 6 {
                        verificationCode = String(newValue.prefix(6))
                    }
                }
        }
    }
    
    private var finalResetSection: some View {
        Section {
            Button("לחץ לאישור סופי ושינוי הסיסמה") {
                resetPassword()
            }
        }
    }
    
    // MARK: - Actions
    
    private func sendCode() {
        guard newPassword == confirmPassword else {
            errorMessage = "הסיסמאות אינן תואמות"
            return
        }
        
        guard newPassword.count >= 6 else {
            errorMessage = "הסיסמה חייבת להיות באורך 6 תווים לפחות"
            return
        }
        
        isLoading = true
        errorMessage = nil
        
        Task {
            do {
                if let email = authViewModel.currentUser?.email {
                    let repo = AuthRepository()
                    try await repo.requestPasswordReset(email: email)
                    codeSent = true
                    errorMessage = nil 
                } else {
                    errorMessage = "לא נמצאה כתובת אימייל למשתמש."
                }
            } catch {
                errorMessage = "שגיאה בשליחת הקוד: \(error.localizedDescription)"
            }
            isLoading = false
        }
    }
    
    private func verifyCode() {
        isLoading = true
        errorMessage = nil
        
        Task {
            do {
                if let email = authViewModel.currentUser?.email {
                    let repo = AuthRepository()
                    let isValid = try await repo.verifyResetCode(email: email, code: verificationCode)
                    if isValid {
                        codeVerified = true
                    } else {
                        errorMessage = "הקוד שגוי או פג תוקפו."
                    }
                }
            } catch {
                errorMessage = "שגיאה באימות: \(error.localizedDescription)"
            }
            isLoading = false
        }
    }
    
    private func resetPassword() {
        isLoading = true
        errorMessage = nil
        
        Task {
            do {
                if let email = authViewModel.currentUser?.email {
                    let repo = AuthRepository()
                    try await repo.resetPassword(email: email, newPassword: newPassword)
                    successMessage = "הסיסמה שונתה בהצלחה!"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        dismiss()
                    }
                }
            } catch {
                errorMessage = "שגיאה באיפוס הסיסמה: \(error.localizedDescription)"
            }
            isLoading = false
        }
    }
}

#Preview {
    ChangePasswordView()
        .environment(AuthViewModel())
}

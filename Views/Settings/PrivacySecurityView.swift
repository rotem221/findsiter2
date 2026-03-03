// PrivacySecurityView.swift
// Findsiter
//
// Manages privacy settings, blocked users, password changes, and account deletion.

import SwiftUI

struct PrivacySecurityView: View {
    @Environment(AuthViewModel.self) private var authViewModel
    @State private var showChangePassword = false
    @State private var showDeleteConfirmation = false
    @State private var deleteInput = ""
    @State private var isDeleting = false
    @State private var deleteError: String?

    var body: some View {
        List {
            Section(header: Text("אבטחה")) {
                Button {
                    showChangePassword = true
                } label: {
                    SettingsRow(title: "שינוי סיסמה", icon: "lock.fill", color: .gray)
                }
            }
            
            Section(header: Text("פרטיות")) {
                NavigationLink(destination: BlockedUsersView()) {
                    SettingsRow(title: "משתמשים חסומים", icon: "person.slash.fill", color: .red)
                }
                
                NavigationLink(destination: CalendarSyncView()) {
                    SettingsRow(title: "סנכרון יומן", icon: "calendar", color: .blue)
                }
            }
            
            Section(header: Text("אזור סכנה"), footer: Text("פעולה זו תמחק את החשבון שלך ואת כל המידע המקושר אליו לצמיתות.")) {
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    SettingsRow(title: "מחיקת חשבון", icon: "trash.fill", color: .red)
                }
            }
        }
        .navigationTitle("פרטיות ואבטחה")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showChangePassword) {
            ChangePasswordView()
        }
        .alert("מחיקת חשבון", isPresented: $showDeleteConfirmation) {
            TextField("הקלד delete לאישור", text: $deleteInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            
            Button("ביטול", role: .cancel) {
                deleteInput = ""
            }
            Button("מחק", role: .destructive) {
                if deleteInput == "delete" {
                    performDelete()
                }
            }
            .disabled(deleteInput != "delete")
        } message: {
            Text("האם אתה בטוח? פעולה זו הינה בלתי הפיכה.\nכדי לאשר, הקלד 'delete'.")
        }
        .overlay {
            if isDeleting {
                ZStack {
                    Color.black.opacity(0.4).ignoresSafeArea()
                    ProgressView("מוחק חשבון...")
                        .padding()
                        .background(.regularMaterial)
                        .cornerRadius(12)
                }
            }
        }
    }
    
    private func performDelete() {
        isDeleting = true
        Task {
            do {
                try await authViewModel.deleteAccount()
                // Upon success, the user is logged out and returned to Intro via AuthViewModel state change.
            } catch {
                print("Delete error: \(error)")
                deleteError = error.localizedDescription
            }
            isDeleting = false
        }
    }
}

#Preview {
    NavigationStack {
        PrivacySecurityView()
            .environment(AuthViewModel())
    }
}

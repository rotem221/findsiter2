// AuthComponents.swift
// Findsiter
//
// Shared UI components for Auth and Intro screens.

import SwiftUI

struct AuthTextField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var contentType: UITextContentType? = nil
    var keyboard: UIKeyboardType = .default
    var autocapitalization: TextInputAutocapitalization = .sentences

    var body: some View {
        HStack(spacing: FSSpacing.sm) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.fsSecondaryLabel)
                .frame(width: 24)

            TextField(placeholder, text: $text)
                .textContentType(contentType)
                .keyboardType(keyboard)
                .textInputAutocapitalization(autocapitalization)
                .font(.fsBody)
        }
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.md)
        .background(Color.fsSecondaryBackground)
        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
        .fsShadow(.card)
    }
}

struct AuthSecureField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var contentType: UITextContentType? = nil
    @State private var showPassword = false

    var body: some View {
        HStack(spacing: FSSpacing.sm) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.fsSecondaryLabel)
                .frame(width: 24)

            Group {
                if showPassword {
                    TextField(placeholder, text: $text)
                } else {
                    SecureField(placeholder, text: $text)
                }
            }
            .textContentType(contentType)
            .font(.fsBody)

            Button {
                showPassword.toggle()
            } label: {
                Image(systemName: showPassword ? "eye.slash" : "eye")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.fsTertiaryLabel)
                    .padding(.horizontal, FSSpacing.xs)
            }
        }
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.md)
        .background(Color.fsSecondaryBackground)
        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
        .fsShadow(.card)
    }
}

// SocialLoginButtons.swift
// Findsiter
//
// Reusable Apple & Google sign-in buttons following Apple HIG.
// Used by both AuthContainerView and AuthPromptSheet.

import SwiftUI
import AuthenticationServices

// MARK: - Social Login Buttons Stack

struct SocialLoginButtons: View {

    @Environment(AuthViewModel.self) private var authViewModel
    var onSuccess: (() -> Void)?

    var body: some View {
        VStack(spacing: FSSpacing.sm) {
            // Apple Sign-In — native system button
            SignInWithAppleButton(.signIn) { request in
                request.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                switch result {
                case .success(let authorization):
                    if let credential = authorization.credential as? ASAuthorizationAppleIDCredential {
                        Task {
                            await authViewModel.signInWithApple(credential: credential)
                            if authViewModel.isAuthenticated {
                                onSuccess?()
                            }
                        }
                    }
                case .failure(let error):
                    if (error as NSError).code != ASAuthorizationError.canceled.rawValue {
                        authViewModel.errorMessage = "שגיאה בהתחברות עם Apple: \(error.localizedDescription)"
                    }
                }
            }
            .signInWithAppleButtonStyle(.black)
            .frame(height: 46)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            // Google Sign-In — custom button matching Apple HIG style
            GoogleSignInButton {
                Task {
                    await authViewModel.signInWithGoogle()
                    if authViewModel.isAuthenticated {
                        onSuccess?()
                    }
                }
            }
        }
    }
}

// MARK: - Google Sign-In Button (Apple HIG style)

/// Custom Google button styled to match Apple's `SignInWithAppleButton` appearance.
struct GoogleSignInButton: View {

    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                // Google "G" logo
                GoogleLogoView()
                    .frame(width: 18, height: 18)

                Text("התחברות באמצעות Google")
                    .font(.system(size: 17, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(backgroundColor)
            .foregroundStyle(foregroundColor)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(borderColor, lineWidth: colorScheme == .light ? 1 : 0)
            )
        }
        .buttonStyle(.plain)
    }

    private var backgroundColor: Color {
        colorScheme == .dark ? .white : .white
    }

    private var foregroundColor: Color {
        Color(.darkGray)
    }

    private var borderColor: Color {
        Color(.systemGray4)
    }
}

// MARK: - Google "G" Logo (drawn with SwiftUI)

/// Renders the official Google "G" multi-color logo as a SwiftUI Shape.
struct GoogleLogoView: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let cx = w / 2
            let cy = h / 2
            let r = min(w, h) / 2

            // Blue arc (right)
            var bluePath = Path()
            bluePath.addArc(center: CGPoint(x: cx, y: cy), radius: r,
                            startAngle: .degrees(-45), endAngle: .degrees(10), clockwise: false)
            bluePath.addLine(to: CGPoint(x: cx, y: cy))
            bluePath.closeSubpath()
            context.fill(bluePath, with: .color(Color(red: 0.26, green: 0.52, blue: 0.96)))

            // Green arc (bottom)
            var greenPath = Path()
            greenPath.addArc(center: CGPoint(x: cx, y: cy), radius: r,
                             startAngle: .degrees(10), endAngle: .degrees(120), clockwise: false)
            greenPath.addLine(to: CGPoint(x: cx, y: cy))
            greenPath.closeSubpath()
            context.fill(greenPath, with: .color(Color(red: 0.20, green: 0.66, blue: 0.33)))

            // Yellow arc (left-bottom)
            var yellowPath = Path()
            yellowPath.addArc(center: CGPoint(x: cx, y: cy), radius: r,
                              startAngle: .degrees(120), endAngle: .degrees(210), clockwise: false)
            yellowPath.addLine(to: CGPoint(x: cx, y: cy))
            yellowPath.closeSubpath()
            context.fill(yellowPath, with: .color(Color(red: 0.98, green: 0.74, blue: 0.02)))

            // Red arc (top-left)
            var redPath = Path()
            redPath.addArc(center: CGPoint(x: cx, y: cy), radius: r,
                           startAngle: .degrees(210), endAngle: .degrees(315), clockwise: false)
            redPath.addLine(to: CGPoint(x: cx, y: cy))
            redPath.closeSubpath()
            context.fill(redPath, with: .color(Color(red: 0.92, green: 0.26, blue: 0.21)))

            // White inner circle (creates the "G" cutout effect)
            let innerR = r * 0.55
            let innerCircle = Path(ellipseIn: CGRect(
                x: cx - innerR, y: cy - innerR,
                width: innerR * 2, height: innerR * 2
            ))
            context.fill(innerCircle, with: .color(.white))

            // Blue horizontal bar (the "G" crossbar)
            let barRect = CGRect(x: cx - innerR * 0.1, y: cy - innerR * 0.35,
                                 width: r * 0.95, height: innerR * 0.7)
            context.fill(Path(barRect), with: .color(Color(red: 0.26, green: 0.52, blue: 0.96)))
        }
    }
}

// MARK: - "Or" Divider

struct OrDivider: View {
    var body: some View {
        HStack {
            VStack { Divider() }
            Text("או")
                .font(.fsFootnote)
                .foregroundStyle(Color.fsSecondaryLabel)
                .padding(.horizontal, FSSpacing.xs)
            VStack { Divider() }
        }
        .padding(.vertical, FSSpacing.xs)
    }
}

// MARK: - Previews

#Preview("Social Buttons - Light") {
    VStack(spacing: 20) {
        SocialLoginButtons()
    }
    .padding()
    .environment(AuthViewModel())
}

#Preview("Social Buttons - Dark") {
    VStack(spacing: 20) {
        SocialLoginButtons()
    }
    .padding()
    .preferredColorScheme(.dark)
    .environment(AuthViewModel())
}

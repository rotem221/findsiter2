// SplashView.swift
// Findsiter
//
// Two-phase splash:
// Phase A — Full pink screen (#ff95d6) with the mascot's eyes looking around.
// Phase B — Iris-wipe: pink closes inward as a shrinking circle, then logo springs in.

import SwiftUI

struct SplashView: View {

    var onFinished: () -> Void

    // MARK: - Phase A — Eyes looking around

    @State private var pupilOffsetX: CGFloat = 0

    // MARK: - Phase B — Iris wipe (circle closing inward)

    @State private var irisScale: CGFloat = 1.0   // 1.0 = full screen, 0.0 = fully closed

    // MARK: - Phase C — Logo reveal

    @State private var logoOpacity: Double = 0
    @State private var logoScale: CGFloat = 0.5
    @State private var logoOffsetY: CGFloat = 20

    // MARK: - Dismiss

    @State private var dismissOpacity: Double = 1
    @State private var dismissScale: CGFloat = 1.0

    // MARK: - Colors

    private let pinkColor = Color(red: 255 / 255, green: 149 / 255, blue: 214 / 255)
    private let bgColor   = Color(red: 247 / 255, green: 241 / 255, blue: 236 / 255)

    // MARK: - Body

    var body: some View {
        GeometryReader { geo in
            let eyeSize: CGFloat = geo.size.width * 0.22
            // Diagonal ensures the circle covers every corner of the screen
            let diagonal = sqrt(geo.size.width * geo.size.width + geo.size.height * geo.size.height)

            ZStack {
                // Layer 1 — cream background (always visible)
                bgColor.ignoresSafeArea()

                // Layer 2 — logo (hidden initially, springs in after iris closes)
                Image("SplashLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 260)
                    .scaleEffect(logoScale)
                    .opacity(logoOpacity)
                    .offset(y: logoOffsetY)

                // Layer 3 — pink overlay with eyes, masked by shrinking circle
                ZStack {
                    pinkColor

                    HStack(spacing: eyeSize * 0.45) {
                        MascotEye(pupilOffsetX: pupilOffsetX, size: eyeSize)
                        MascotEye(pupilOffsetX: pupilOffsetX, size: eyeSize)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .mask(alignment: .center) {
                    Circle()
                        .frame(
                            width: diagonal * irisScale,
                            height: diagonal * irisScale
                        )
                }
            }
        }
        .scaleEffect(dismissScale)
        .opacity(dismissOpacity)
        .ignoresSafeArea()
        .task {
            await runAnimationSequence()
        }
    }

    // MARK: - Animation Sequence

    @MainActor
    private func runAnimationSequence() async {

        // ── Phase A: Eyes looking around ─────────────────────

        try? await Task.sleep(for: .milliseconds(300))

        // Look left
        withAnimation(.easeInOut(duration: 0.3)) {
            pupilOffsetX = -18
        }
        try? await Task.sleep(for: .milliseconds(400))

        // Look right
        withAnimation(.easeInOut(duration: 0.35)) {
            pupilOffsetX = 18
        }
        try? await Task.sleep(for: .milliseconds(400))

        // Look center
        withAnimation(.easeInOut(duration: 0.2)) {
            pupilOffsetX = 0
        }
        try? await Task.sleep(for: .milliseconds(350))

        // ── Phase B: Iris wipe — circle closes inward ───────

        withAnimation(.easeIn(duration: 0.65)) {
            irisScale = 0
        }

        // Wait for iris to fully close
        try? await Task.sleep(for: .milliseconds(700))

        // ── Phase C: Logo springs in ────────────────────────

        withAnimation(.spring(response: 0.55, dampingFraction: 0.65)) {
            logoOpacity = 1
            logoScale = 1.0
            logoOffsetY = 0
        }

        try? await Task.sleep(for: .milliseconds(800))

        // ── Dismiss ─────────────────────────────────────────

        withAnimation(.easeIn(duration: 0.3)) {
            dismissOpacity = 0
            dismissScale = 1.05
        }

        try? await Task.sleep(for: .milliseconds(320))
        onFinished()
    }
}

// MARK: - Eye Component

private struct MascotEye: View {

    let pupilOffsetX: CGFloat
    let size: CGFloat

    var body: some View {
        ZStack {
            // Sclera
            Ellipse()
                .fill(.white)
                .frame(width: size, height: size * 1.05)

            // Iris
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 55 / 255, green: 55 / 255, blue: 60 / 255),
                            Color(red: 30 / 255, green: 30 / 255, blue: 35 / 255)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * 0.3
                    )
                )
                .frame(width: size * 0.58, height: size * 0.58)
                .offset(x: pupilOffsetX)

            // Highlight
            Circle()
                .fill(.white.opacity(0.92))
                .frame(width: size * 0.16, height: size * 0.16)
                .offset(x: pupilOffsetX + size * 0.13, y: -size * 0.13)
        }
    }
}

// MARK: - Preview

#Preview {
    SplashView(onFinished: {})
}

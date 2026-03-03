// RoleSelectionView.swift
// Findsiter
//
// The first screen after authentication for new users (no parent/sitter record).
// User picks whether they are a parent or babysitter.
// Matches Roshaket's WelcomeScreen-simple with animated selection:
// - Vertical layout with large illustration images
// - Selected card animates to screen center, non-selected fades out
// - Header and footer fade out simultaneously
// - Scale pulse on selected card
// - Haptic feedback on tap

import SwiftUI

struct RoleSelectionView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @State private var onboardingVM = OnboardingViewModel()
    @State private var navigateToRole: UserRole?
    @State private var isAnimating = false

    // Per-element animation states (matching Roshaket's independent Animated.Value per element)
    @State private var headerOpacity: Double = 1
    @State private var footerOpacity: Double = 1
    @State private var parentOpacity: Double = 1
    @State private var sitterOpacity: Double = 1
    @State private var parentOffset: CGFloat = 0
    @State private var sitterOffset: CGFloat = 0
    @State private var selectedScale: CGFloat = 1
    @State private var animatingRole: UserRole?

    // Measured card positions for precise centering
    @State private var parentCenterY: CGFloat = 0
    @State private var sitterCenterY: CGFloat = 0
    @State private var containerMidY: CGFloat = 0

    /// Passed from the router when state is .needsOnboarding.
    let authUserID: String
    let authEmail: String?
    /// When the user already has a role (e.g. returning from incomplete onboarding), auto-navigate.
    var preselectedRole: UserRole? = nil

    private let illustrationSize: CGFloat = 160

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ZStack {
                    Color.fsGroupedBackground.ignoresSafeArea()

                    VStack(spacing: 0) {
                        Spacer()

                        // Header
                        Text("בחרו כיצד להירשם")
                            .font(.fsLargeTitle)
                            .foregroundStyle(Color.fsLabel)
                            .multilineTextAlignment(.center)
                            .opacity(headerOpacity)

                        Spacer()

                        // Parent option
                        roleOption(
                            role: .parent,
                            imageName: "ParentsIllustration",
                            title: "אני הורה",
                            subtitle: "מחפש/ת בייביסיטר אמין/ה"
                        )
                        .background(GeometryReader { g in
                            Color.clear.onAppear {
                                parentCenterY = g.frame(in: .named("container")).midY
                            }
                            .onChange(of: g.size) { _, _ in
                                parentCenterY = g.frame(in: .named("container")).midY
                            }
                        })
                        .offset(y: parentOffset)
                        .scaleEffect(animatingRole == .parent ? selectedScale : 1)
                        .opacity(parentOpacity)

                        Spacer()
                            .frame(height: FSSpacing.xs)

                        // Sitter option
                        roleOption(
                            role: .sitter,
                            imageName: "BabysitterIllustration",
                            title: "אני בייביסיטר",
                            subtitle: "אני רוצה להציע את שירותי כבייביסיטר"
                        )
                        .background(GeometryReader { g in
                            Color.clear.onAppear {
                                sitterCenterY = g.frame(in: .named("container")).midY
                            }
                            .onChange(of: g.size) { _, _ in
                                sitterCenterY = g.frame(in: .named("container")).midY
                            }
                        })
                        .offset(y: sitterOffset)
                        .scaleEffect(animatingRole == .sitter ? selectedScale : 1)
                        .opacity(sitterOpacity)

                        Spacer()

                        // Trust footer
                        Text("פלטפורמה בטוחה ומאומתת להורים ובייביסיטרים")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsTertiaryLabel)
                            .multilineTextAlignment(.center)
                            .opacity(footerOpacity)

                        Spacer()
                            .frame(height: FSSpacing.lg)
                    }
                    .coordinateSpace(name: "container")
                }
                .onAppear { containerMidY = geo.size.height / 2 }
                .onChange(of: geo.size.height) { _, h in containerMidY = h / 2 }
            }
            .navigationDestination(item: $navigateToRole) { role in
                if role == .parent {
                    ParentSignupStepperView()
                        .environment(onboardingVM)
                } else {
                    SitterSignupStepperView()
                        .environment(onboardingVM)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        Task { await authViewModel.signOut() }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                }
            }
        }
        .environment(authViewModel)
        .onAppear {
            onboardingVM.configure(authUserID: authUserID, email: authEmail)
            resetAnimations()
        }
        .onChange(of: navigateToRole) { _, newValue in
            // When the stepper is dismissed (popped), navigateToRole resets to nil.
            if newValue == nil {
                withAnimation(.easeInOut(duration: 0.3)) {
                    resetAnimations()
                }
            }
        }
        .task(id: authUserID) {
            if let role = preselectedRole, navigateToRole == nil {
                await onboardingVM.prepareOnboarding(role: role)
                navigateToRole = role
            }
        }
    }

    // MARK: - Role Option

    @ViewBuilder
    private func roleOption(
        role: UserRole,
        imageName: String,
        title: String,
        subtitle: String
    ) -> some View {
        Button {
            guard !isAnimating else { return }
            animateSelection(role: role)
        } label: {
            VStack(spacing: FSSpacing.xs) {
                Image(imageName)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: illustrationSize, height: illustrationSize)

                VStack(spacing: FSSpacing.xxxs) {
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.fsLabel)

                    Text(subtitle)
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, FSSpacing.lg)
        }
        .buttonStyle(.plain)
        .disabled(isAnimating)
    }

    // MARK: - Roshaket-Style Selection Animation

    private func animateSelection(role: UserRole) {
        isAnimating = true
        animatingRole = role

        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif

        // Calculate offset to move selected card's center to screen center
        let currentY = role == .parent ? parentCenterY : sitterCenterY
        let moveDistance = containerMidY - currentY

        Task {
            await onboardingVM.prepareOnboarding(role: role)

            // Phase 1: Fade out header + footer + non-selected card (200ms)
            withAnimation(.easeOut(duration: 0.2)) {
                headerOpacity = 0
                footerOpacity = 0
                if role == .parent {
                    sitterOpacity = 0
                } else {
                    parentOpacity = 0
                }
            }

            // Phase 1b: Spring-move selected card to center
            withAnimation(.spring(response: 0.45, dampingFraction: 0.65)) {
                if role == .parent {
                    parentOffset = moveDistance
                } else {
                    sitterOffset = moveDistance
                }
            }

            // Phase 2: Scale pulse (1 → 1.08 → 1)
            withAnimation(.easeInOut(duration: 0.175)) {
                selectedScale = 1.08
            }
            try? await Task.sleep(for: .milliseconds(175))
            withAnimation(.easeInOut(duration: 0.175)) {
                selectedScale = 1.0
            }

            // Hold briefly to show the beautiful centered state
            try? await Task.sleep(for: .milliseconds(250))

            // Navigate
            navigateToRole = role
            isAnimating = false
        }
    }

    // MARK: - Reset

    private func resetAnimations() {
        headerOpacity = 1
        footerOpacity = 1
        parentOpacity = 1
        sitterOpacity = 1
        parentOffset = 0
        sitterOffset = 0
        selectedScale = 1
        animatingRole = nil
        isAnimating = false
        navigateToRole = nil
    }
}

// MARK: - UserRole NavigationPath conformance

extension UserRole: Hashable {}

#Preview {
    RoleSelectionView(authUserID: "test-id", authEmail: "test@example.com")
        .environment(AuthViewModel())
        .environment(\.layoutDirection, .rightToLeft)
}

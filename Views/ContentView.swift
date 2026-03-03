// ContentView.swift
// Findsiter
//
// Main content view for Xcode Canvas preview.
// Wraps the full app routing logic with all required
// environment objects pre-configured.

import SwiftUI

struct ContentView: View {

    @State private var authViewModel = AuthViewModel()
    @State private var subscriptionManager = SubscriptionManager.shared
    @State private var locationManager = LocationManager()
    @State private var appearanceManager = AppearanceManager.shared

    var body: some View {
        RootView()
            .environment(authViewModel)
            .environment(subscriptionManager)
            .environment(locationManager)
            .environment(appearanceManager)
            .environment(\.layoutDirection, .rightToLeft)
            .preferredColorScheme(appearanceManager.preferredColorScheme)
            .task {
                appearanceManager.applyToWindow()
                await authViewModel.restoreSession()
                await subscriptionManager.configure()
            }
    }
}

// MARK: - Canvas Previews

#Preview("App — Intro (First Launch)") {
    let authVM = AuthViewModel()
    let _ = authVM.setDebugState(.signedOut)

    IntroView()
        .environment(authVM)
        .environment(\.layoutDirection, .rightToLeft)
}

#Preview("App — Signed In (Parent)") {
    let mockRepo = MockAuthRepository()
    let authVM = AuthViewModel(repository: mockRepo)
    let subMgr = SubscriptionManager.shared

    let _ = authVM.setDebugState(.signedIn(PreviewData.mockParent))
    let _ = subMgr.setDebugState(.notSubscribed)

    NavigationStack {
        MainTabView()
    }
    .environment(authVM)
    .environment(subMgr)
    .environment(LocationManager())
    .environment(AppearanceManager.shared)
    .environment(\.layoutDirection, .rightToLeft)
}

#Preview("App — Signed In (Sitter)") {
    let mockRepo = MockAuthRepository()
    let authVM = AuthViewModel(repository: mockRepo)
    let subMgr = SubscriptionManager.shared

    let _ = authVM.setDebugState(.signedIn(PreviewData.mockSitter1))
    let _ = subMgr.setDebugState(.subscribed(productID: "monthly", expirationDate: Date().addingTimeInterval(86400 * 30)))

    NavigationStack {
        MainTabView()
    }
    .environment(authVM)
    .environment(subMgr)
    .environment(LocationManager())
    .environment(AppearanceManager.shared)
    .environment(\.layoutDirection, .rightToLeft)
}

#Preview("App — Guest Mode") {
    let authVM = AuthViewModel()
    let _ = authVM.setDebugState(.guest)

    NavigationStack {
        MainTabView()
    }
    .environment(authVM)
    .environment(SubscriptionManager.shared)
    .environment(LocationManager())
    .environment(AppearanceManager.shared)
    .environment(\.layoutDirection, .rightToLeft)
}

#Preview("Dark Mode — Intro") {
    let authVM = AuthViewModel()
    let _ = authVM.setDebugState(.signedOut)

    IntroView()
        .environment(authVM)
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
}

#Preview("Settings — Appearance") {
    let mockRepo = MockAuthRepository()
    let authVM = AuthViewModel(repository: mockRepo)
    let subMgr = SubscriptionManager.shared

    let _ = authVM.setDebugState(.signedIn(PreviewData.mockSitter1))
    let _ = subMgr.setDebugState(.subscribed(productID: "monthly", expirationDate: Date().addingTimeInterval(86400 * 30)))

    NavigationStack {
        ProfileView()
    }
    .environment(authVM)
    .environment(subMgr)
    .environment(AppearanceManager.shared)
    .environment(\.layoutDirection, .rightToLeft)
}

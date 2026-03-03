// AppearanceManager.swift
// Findsiter
//
// Manages app-wide appearance (light / dark / system).
// Persists the user's preference via @AppStorage.
// Injected as @Environment so any view can read the current mode.

import SwiftUI
import Observation

// MARK: - Appearance Mode Enum

enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: "מערכת"
        case .light:  "בהיר"
        case .dark:   "כהה"
        }
    }

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light:  "sun.max.fill"
        case .dark:   "moon.fill"
        }
    }

    /// Converts to SwiftUI's optional ColorScheme.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light:  .light
        case .dark:   .dark
        }
    }
}

// MARK: - Active Sitter Display Mode

enum ActiveSitterDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case off
    case appWidget
    case dynamicIsland
    case both

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off: "כבוי"
        case .appWidget: "וויג׳ט באפליקציה"
        case .dynamicIsland: "דינמיק איילנד"
        case .both: "וויג׳ט באפליקציה + דינמיק איילנד"
        }
    }

    /// שם קצר לתצוגה ב-Picker (שורה אחת, עם קיצור ב־... כשצריך).
    var pickerDisplayName: String {
        switch self {
        case .off: "כבוי"
        case .appWidget: "וויג׳ט באפליקציה"
        case .dynamicIsland: "דינמיק איילנד"
        case .both: "וויג׳ט + דינמיק איילנד"
        }
    }

    var showAppWidget: Bool {
        self == .appWidget || self == .both
    }

    var showLiveActivity: Bool {
        self == .dynamicIsland || self == .both
    }
}

// MARK: - Appearance Manager

@Observable
@MainActor
final class AppearanceManager {

    static let shared = AppearanceManager()

    /// Persisted preference keys.
    private static let storageKey = "appearance_mode"
    private static let activeSitterKey = "active_sitter_mode"

    /// The current mode.
    var mode: AppearanceMode {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: Self.storageKey)
            applyToWindow()
        }
    }

    /// The active sitter display mode.
    var activeSitterMode: ActiveSitterDisplayMode {
        didSet {
            UserDefaults.standard.set(activeSitterMode.rawValue, forKey: Self.activeSitterKey)
            if !activeSitterMode.showLiveActivity {
                ShiftManager.shared.dismissLiveActivity()
            } else if ShiftManager.shared.didDismissLiveActivityThisSession {
                showRestartAlertForDynamicIsland = true
                ShiftManager.shared.clearDidDismissLiveActivityThisSession()
            }
        }
    }

    /// When true, show an alert asking to restart the app so Dynamic Island works again.
    var showRestartAlertForDynamicIsland = false

    private init() {
        let rawAppearance = UserDefaults.standard.string(forKey: Self.storageKey) ?? "system"
        self.mode = AppearanceMode(rawValue: rawAppearance) ?? .system

        let rawActiveSitter = UserDefaults.standard.string(forKey: Self.activeSitterKey) ?? "both"
        self.activeSitterMode = ActiveSitterDisplayMode(rawValue: rawActiveSitter) ?? .both
    }

    /// The SwiftUI `ColorScheme?` to apply via `.preferredColorScheme()`.
    var preferredColorScheme: ColorScheme? {
        mode.colorScheme
    }

    /// Forces the override onto the key window (for UIKit-backed views).
    func applyToWindow() {
        #if os(iOS)
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first else { return }

        for window in windowScene.windows {
            window.overrideUserInterfaceStyle = uiStyle
        }
        #endif
    }

    #if os(iOS)
    private var uiStyle: UIUserInterfaceStyle {
        switch mode {
        case .system: .unspecified
        case .light:  .light
        case .dark:   .dark
        }
    }
    #endif
}

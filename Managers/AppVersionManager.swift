// AppVersionManager.swift
// Findsiter
//
// Checks for app updates against the Supabase `app_versions` table.
// Determines whether an update is optional or mandatory (force update)
// and exposes state for the UI layer to present the appropriate prompt.

import Foundation
import UIKit
import Supabase

/// Row shape matching the `app_versions` Supabase table.
struct AppVersionRecord: Decodable {
    let id: String
    let platform: String
    let currentVersion: String
    let minRequiredVersion: String
    let storeUrl: String
    let releaseNotes: String?
    let forceUpdate: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case platform
        case currentVersion  = "current_version"
        case minRequiredVersion = "min_required_version"
        case storeUrl        = "store_url"
        case releaseNotes    = "release_notes"
        case forceUpdate     = "force_update"
    }
}

/// Describes the kind of update available.
enum UpdateType: Equatable {
    /// No update needed.
    case none
    /// A newer version exists but is not mandatory.
    case optional(storeURL: String, version: String, notes: String?)
    /// A newer version is required — the user must update before continuing.
    case forced(storeURL: String, version: String, notes: String?)
}

@MainActor
@Observable
final class AppVersionManager {

    static let shared = AppVersionManager()

    /// Current update state consumed by the UI.
    var updateType: UpdateType = .none

    /// Whether the user dismissed an optional update **in this session** only.
    /// Resets on every cold start so the prompt reappears next launch.
    var optionalUpdateDismissed = false

    /// The version string of the latest available version (shown in settings).
    var availableVersion: String?

    // MARK: - Constants

    /// Findsiter App Store URL.
    private static let appStoreURL = "https://apps.apple.com/il/app/findsiter/id6758737943"

    /// Minimum interval between remote checks (6 hours) — used only
    /// for non-critical in-session re-checks. Cold starts bypass this.
    private static let checkInterval: TimeInterval = 6 * 60 * 60

    /// UserDefaults keys.
    private static let lastCheckKey        = "app_version_last_check"
    private static let availableVersionKey = "app_version_available"

    // MARK: - Init

    private init() {
        // Restore persisted available version from previous session.
        self.availableVersion = UserDefaults.standard.string(forKey: Self.availableVersionKey)
    }

    // MARK: - Public API

    /// Fetches the latest version record from Supabase and updates `updateType`.
    /// Throttles to one remote call every `checkInterval` unless `force` is true.
    func checkForUpdate(force: Bool = false) async {
        let now = Date().timeIntervalSince1970
        let lastCheck = UserDefaults.standard.double(forKey: Self.lastCheckKey)

        if !force && (now - lastCheck) < Self.checkInterval {
            return
        }

        do {
            let records: [AppVersionRecord] = try await SupabaseClientFactory.shared
                .from("app_versions")
                .select()
                .eq("platform", value: "ios")
                .order("created_at", ascending: false)
                .limit(1)
                .execute()
                .value

            guard let latest = records.first else { return }

            UserDefaults.standard.set(now, forKey: Self.lastCheckKey)

            let installedVersion = currentAppVersion
            let latestVersion    = latest.currentVersion
            let minRequired      = latest.minRequiredVersion
            let storeURL         = latest.storeUrl.isEmpty ? Self.appStoreURL : latest.storeUrl

            // Track whether a newer version exists (for the settings button).
            let hasNewerVersion = compareVersions(installedVersion, isLessThan: latestVersion)
            availableVersion = hasNewerVersion ? latestVersion : nil
            UserDefaults.standard.set(availableVersion, forKey: Self.availableVersionKey)

            // If the installed version is below the minimum required → force update.
            if compareVersions(installedVersion, isLessThan: minRequired) {
                updateType = .forced(
                    storeURL: storeURL,
                    version: latestVersion,
                    notes: latest.releaseNotes
                )
                return
            }

            // If the record explicitly flags a force update and we are behind.
            if latest.forceUpdate && hasNewerVersion {
                updateType = .forced(
                    storeURL: storeURL,
                    version: latestVersion,
                    notes: latest.releaseNotes
                )
                return
            }

            // Optional update — newer version available but not mandatory.
            // Only suppress if the user already dismissed it in THIS session.
            if hasNewerVersion {
                if optionalUpdateDismissed {
                    updateType = .none
                    return
                }
                updateType = .optional(
                    storeURL: storeURL,
                    version: latestVersion,
                    notes: latest.releaseNotes
                )
                return
            }

            updateType = .none

        } catch {
            print("[AppVersionManager] Failed to check for update: \(error)")
        }
    }

    /// Mark the current optional update as dismissed for this session only.
    /// On next cold start `optionalUpdateDismissed` resets to `false`,
    /// so the prompt will appear again until the user actually updates.
    func skipCurrentVersion() {
        optionalUpdateDismissed = true
        updateType = .none
    }

    /// The App Store URL for Findsiter.
    var storeURL: URL {
        let urlString: String
        switch updateType {
        case .optional(let url, _, _), .forced(let url, _, _):
            urlString = url
        case .none:
            urlString = Self.appStoreURL
        }
        return URL(string: urlString) ?? URL(string: Self.appStoreURL)!
    }

    /// Open the App Store page.
    func openAppStore() {
        UIApplication.shared.open(storeURL)
    }

    // MARK: - Helpers

    /// The running app's marketing version (CFBundleShortVersionString).
    private var currentAppVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    /// Semantic version comparison: returns `true` when `lhs < rhs`.
    private func compareVersions(_ lhs: String, isLessThan rhs: String) -> Bool {
        let lhsParts = lhs.split(separator: ".").compactMap { Int($0) }
        let rhsParts = rhs.split(separator: ".").compactMap { Int($0) }

        let count = max(lhsParts.count, rhsParts.count)
        for i in 0..<count {
            let l = i < lhsParts.count ? lhsParts[i] : 0
            let r = i < rhsParts.count ? rhsParts[i] : 0
            if l < r { return true }
            if l > r { return false }
        }
        return false
    }
}

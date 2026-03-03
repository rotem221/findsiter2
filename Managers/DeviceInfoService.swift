// DeviceInfoService.swift
// Findsiter
//
// Collects device metadata (model, OS version, public IP)
// and updates `last_ip` and `last_login_at` on the user's profile row.

import Foundation
import UIKit
import Supabase

enum DeviceInfoService {

    // MARK: - Public IP

    /// Fetches the device's public IP address from an external service.
    static func fetchPublicIP() async -> String? {
        // Primary: ipify
        if let ip = await ipFrom(url: "https://api.ipify.org?format=json", keyPath: "ip") {
            return ip
        }
        // Fallback: ipinfo.io
        return await ipFrom(url: "https://ipinfo.io/json", keyPath: "ip")
    }

    // MARK: - Device Metadata

    /// Returns a dictionary of device info suitable for logging.
    @MainActor
    static func collectDeviceInfo() -> [String: String] {
        let device = UIDevice.current
        return [
            "device_model": deviceModelIdentifier(),
            "os_version": "\(device.systemName) \(device.systemVersion)",
            "app_version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            "build_number": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown",
            "locale": Locale.current.identifier
        ]
    }

    // MARK: - Log to Supabase

    /// Updates the user's profile with the current IP and login timestamp.
    /// Fire-and-forget — errors are printed but not thrown.
    /// `authUserID` is the Supabase auth UUID (auth.uid()), not the profile row ID.
    @MainActor
    static func recordLogin(userID authUserID: String, userRole: String) async {
        guard let ip = await fetchPublicIP() else {
            print("[DeviceInfoService] Could not fetch public IP — skipping log.")
            return
        }

        let table = userRole == "parent" ? "parents" : "sitters"

        do {
            // Update profile row with latest IP and login time (match on auth_user_id).
            try await SupabaseClientFactory.shared
                .from(table)
                .update([
                    "last_ip": ip,
                    "last_login_at": ISO8601DateFormatter().string(from: Date())
                ])
                .eq("auth_user_id", value: authUserID)
                .execute()

            print("[DeviceInfoService] Login recorded for \(userRole) \(authUserID.prefix(8))… IP=\(ip)")
        } catch {
            print("[DeviceInfoService] Failed to record login: \(error)")
        }
    }

    // MARK: - Helpers

    private static func ipFrom(url urlString: String, keyPath: String) async -> String? {
        guard let url = URL(string: urlString) else { return nil }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let ip = json[keyPath] as? String, !ip.isEmpty {
                return ip
            }
        } catch {}
        return nil
    }

    /// Returns the hardware model identifier (e.g. "iPhone16,2").
    private static func deviceModelIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(cString: $0)
            }
        }
    }
}

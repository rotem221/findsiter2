// BanManager.swift
// Findsiter
//
// Checks whether the current user or their IP address is banned.
// Subscribes to Supabase Realtime for instant ban enforcement.
// Exposes `banStatus` for the UI layer to present the BannedUserView.

import Foundation
import Supabase
import Realtime

// MARK: - Codable Row Models (match actual Supabase schema)

/// Maps a row from the `user_bans` Supabase table.
/// Actual columns: id, user_id, reason, banned_until, is_active,
///   banned_by (FK admins), created_at, updated_at,
///   user_type, user_name, user_email, banned_by_name, reason_code
struct UserBanRecord: Decodable {
    let id: String
    let userId: String
    let reason: String?
    let bannedUntil: String?
    let isActive: Bool
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case userId     = "user_id"
        case reason
        case bannedUntil = "banned_until"
        case isActive   = "is_active"
        case createdAt  = "created_at"
    }
}

/// Maps a row from the `ip_bans` Supabase table.
/// Actual columns: id, ip_address, reason, banned_until, is_active,
///   banned_by (FK admins), created_at, updated_at, user_id
struct IPBanRecord: Decodable {
    let id: String
    let ipAddress: String
    let reason: String?
    let bannedUntil: String?
    let isActive: Bool
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case ipAddress  = "ip_address"
        case reason
        case bannedUntil = "banned_until"
        case isActive   = "is_active"
        case createdAt  = "created_at"
    }
}

// MARK: - BanStatus

/// Describes an active ban.
struct BanStatus: Equatable {
    let isBanned: Bool
    let banType: BanType
    let reason: String?
    let expiresAt: Date?
    let bannedAt: Date?

    static let clear = BanStatus(isBanned: false, banType: .user, reason: nil, expiresAt: nil, bannedAt: nil)

    /// Human-readable remaining time in Hebrew.
    var remainingTimeText: String? {
        guard let expiresAt else { return "לצמיתות" }
        let remaining = expiresAt.timeIntervalSinceNow
        guard remaining > 0 else { return nil }

        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 2
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.calendar?.locale = Locale(identifier: "he")
        return formatter.string(from: remaining)
    }
}

enum BanType: String, Equatable {
    case user
    case ip
}

// MARK: - BanManager

@MainActor
@Observable
final class BanManager {

    static let shared = BanManager()

    /// Current ban status — observed by the UI.
    var banStatus: BanStatus = .clear

    /// The current user's public IP (cached after first fetch).
    private var currentIP: String?

    /// Supabase Realtime channels for live ban monitoring.
    private var userBanChannel: RealtimeChannelV2?
    private var ipBanChannel: RealtimeChannelV2?

    /// ISO8601 formatter reused across parsing calls.
    private let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private init() {}

    // MARK: - Public API

    /// Check IP ban only — used early in app launch before session restore.
    /// This blocks even guest/unauthenticated users.
    func checkIPBanOnly() async {
        print("[BanManager] checkIPBanOnly — fetching public IP…")
        let ip = await DeviceInfoService.fetchPublicIP()
        currentIP = ip

        guard let ip else {
            print("[BanManager] checkIPBanOnly — could not fetch IP, skipping.")
            return
        }
        print("[BanManager] checkIPBanOnly — IP = \(ip)")

        let ipBan = await checkIPBan(ip: ip)
        if ipBan.isBanned {
            print("[BanManager] ⛔ IP BAN DETECTED for \(ip)")
            banStatus = ipBan
        } else {
            print("[BanManager] No IP ban for \(ip)")
        }
        subscribeToIPBan(ip: ip)
    }

    /// Full ban check: user ban + IP ban.
    /// Called after sign-in. `authUserID` must be the Supabase auth UUID (auth.uid()),
    /// NOT the profile table row ID.
    func checkBans(authUserID: String) async {
        print("[BanManager] checkBans — authUserID = \(authUserID.prefix(8))…")

        // 1. IP ban check (if not already done during launch).
        if currentIP == nil {
            let ip = await DeviceInfoService.fetchPublicIP()
            currentIP = ip
        }

        if let ip = currentIP {
            let ipBan = await checkIPBan(ip: ip)
            if ipBan.isBanned {
                print("[BanManager] ⛔ IP BAN DETECTED for \(ip)")
                banStatus = ipBan
                subscribeToIPBan(ip: ip)
                return
            }
        }

        // 2. User ban check (uses auth.uid()).
        let userBan = await checkUserBan(authUserID: authUserID)
        if userBan.isBanned {
            print("[BanManager] ⛔ USER BAN DETECTED for \(authUserID.prefix(8))…")
            banStatus = userBan
        } else {
            print("[BanManager] No user ban for \(authUserID.prefix(8))…")
        }

        // 3. Subscribe to realtime changes.
        subscribeToUserBan(authUserID: authUserID)
        if let ip = currentIP {
            subscribeToIPBan(ip: ip)
        }
    }

    /// Removes realtime subscriptions and clears state (e.g. on sign-out).
    func stopListening() async {
        if let channel = userBanChannel {
            await SupabaseClientFactory.shared.realtimeV2.removeChannel(channel)
            userBanChannel = nil
        }
        if let channel = ipBanChannel {
            await SupabaseClientFactory.shared.realtimeV2.removeChannel(channel)
            ipBanChannel = nil
        }
        banStatus = .clear
        currentIP = nil
    }

    /// Re-check bans manually (e.g. from a "refresh" button on the ban screen).
    func refresh(authUserID: String) async {
        await checkBans(authUserID: authUserID)
    }

    // MARK: - Supabase Queries

    private func checkUserBan(authUserID: String) async -> BanStatus {
        do {
            let rows: [UserBanRecord] = try await SupabaseClientFactory.shared
                .from("user_bans")
                .select()
                .eq("user_id", value: authUserID)
                .eq("is_active", value: true)
                .order("created_at", ascending: false)
                .limit(1)
                .execute()
                .value

            print("[BanManager] user_bans query returned \(rows.count) row(s) for \(authUserID.prefix(8))…")

            guard let row = rows.first else { return .clear }
            return parseBanRecord(
                id: row.id,
                reason: row.reason,
                createdAtStr: row.createdAt,
                bannedUntilStr: row.bannedUntil,
                type: .user
            )
        } catch {
            print("[BanManager] user ban check FAILED: \(error)")
            return .clear
        }
    }

    private func checkIPBan(ip: String) async -> BanStatus {
        do {
            let rows: [IPBanRecord] = try await SupabaseClientFactory.shared
                .from("ip_bans")
                .select()
                .eq("ip_address", value: ip)
                .eq("is_active", value: true)
                .order("created_at", ascending: false)
                .limit(1)
                .execute()
                .value

            print("[BanManager] ip_bans query returned \(rows.count) row(s) for IP \(ip)")

            guard let row = rows.first else { return .clear }
            return parseBanRecord(
                id: row.id,
                reason: row.reason,
                createdAtStr: row.createdAt,
                bannedUntilStr: row.bannedUntil,
                type: .ip
            )
        } catch {
            print("[BanManager] IP ban check FAILED: \(error)")
            return .clear
        }
    }

    // MARK: - Realtime Subscriptions

    private func subscribeToUserBan(authUserID: String) {
        if let existing = userBanChannel {
            Task { await SupabaseClientFactory.shared.realtimeV2.removeChannel(existing) }
        }

        let channel = SupabaseClientFactory.shared.realtimeV2.channel("user_bans:\(authUserID)")

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "user_bans",
            filter: "user_id=eq.\(authUserID)"
        )

        userBanChannel = channel

        Task {
            await channel.subscribe()
            print("[BanManager] Subscribed to user_bans realtime for \(authUserID.prefix(8))…")
            for await _ in changes {
                print("[BanManager] Realtime: user_bans change detected, re-checking…")
                let status = await self.checkUserBan(authUserID: authUserID)
                await MainActor.run {
                    if status.isBanned || self.banStatus.banType == .user {
                        self.banStatus = status
                    }
                }
            }
        }
    }

    private func subscribeToIPBan(ip: String) {
        if let existing = ipBanChannel {
            Task { await SupabaseClientFactory.shared.realtimeV2.removeChannel(existing) }
        }

        let channel = SupabaseClientFactory.shared.realtimeV2.channel("ip_bans_\(ip.replacingOccurrences(of: ".", with: "_"))")

        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "ip_bans",
            filter: "ip_address=eq.\(ip)"
        )

        ipBanChannel = channel

        Task {
            await channel.subscribe()
            print("[BanManager] Subscribed to ip_bans realtime for IP \(ip)")
            for await _ in changes {
                print("[BanManager] Realtime: ip_bans change detected, re-checking…")
                let status = await self.checkIPBan(ip: ip)
                await MainActor.run {
                    self.banStatus = status
                }
            }
        }
    }

    // MARK: - Parsing

    private func parseBanRecord(
        id: String,
        reason: String?,
        createdAtStr: String?,
        bannedUntilStr: String?,
        type: BanType
    ) -> BanStatus {
        let bannedAt = createdAtStr.flatMap { isoFormatter.date(from: $0) }
        let expiresAt = bannedUntilStr.flatMap { isoFormatter.date(from: $0) }

        // If the ban has a deadline and it has passed, treat as not banned.
        if let expiresAt, expiresAt < Date() {
            print("[BanManager] Ban \(id.prefix(8))… is expired (banned_until=\(bannedUntilStr ?? "nil")), deactivating.")
            Task { await self.deactivateExpiredBan(id: id, table: type == .user ? "user_bans" : "ip_bans") }
            return .clear
        }

        print("[BanManager] Active ban found: id=\(id.prefix(8))… type=\(type.rawValue) reason=\(reason ?? "none") until=\(bannedUntilStr ?? "permanent")")
        return BanStatus(
            isBanned: true,
            banType: type,
            reason: reason,
            expiresAt: expiresAt,
            bannedAt: bannedAt
        )
    }

    private func deactivateExpiredBan(id: String, table: String) async {
        do {
            try await SupabaseClientFactory.shared
                .from(table)
                .update(["is_active": false])
                .eq("id", value: id)
                .execute()
        } catch {
            print("[BanManager] failed to deactivate expired ban: \(error)")
        }
    }
}

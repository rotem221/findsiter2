// SubscriptionManager.swift
// Findsiter
//
// Singleton that manages StoreKit 2 auto-renewable subscriptions
// for both Parent and Sitter roles. Handles purchasing, entitlement
// checks, transaction listening, and restore purchases.
// Role-aware: loads the correct product IDs based on the active user role.

import Foundation
import StoreKit
import Observation

@Observable
@MainActor
final class SubscriptionManager {

    // MARK: - Product Identifiers

    enum ProductID {
        // Sitter plans
        static let sitterMonthly = "com.findsiter.sitter.monthly.premium"
        static let sitterYearly  = "com.findsiter.sitter.yearly"

        // Parent plans
        static let parentMonthly = "com.findsiter.parent.monthly"
        static let parentYearly  = "com.findsiter.parent.yearly"

        /// All sitter product IDs.
        static var sitterAll: [String] { [sitterMonthly, sitterYearly] }

        /// All parent product IDs.
        static var parentAll: [String] { [parentMonthly, parentYearly] }

        /// Every known product ID (both roles).
        static var all: [String] { sitterAll + parentAll }

        // Legacy aliases (used in ActiveSubscriptionSheet for plan name detection)
        static let monthlyPlan = sitterMonthly
        static let yearlyPlan  = sitterYearly
    }

    // MARK: - Subscription State

    enum SubscriptionState: Sendable, Equatable {
        case unknown
        case notSubscribed
        case subscribed(productID: String, expirationDate: Date?)
        case expired
        case revoked
    }

    // MARK: - Published State

    private(set) var products: [Product] = []
    private(set) var subscriptionState: SubscriptionState = .unknown
    private(set) var isLoading = false
    var errorMessage: String?

    /// The role this manager is currently configured for.
    /// Determines which products to load and which entitlements to check.
    private(set) var activeRole: UserRole = .parent

    /// Whether a manual premium override (set from the Supabase dashboard) is active.
    private(set) var premiumOverrideActive = false

    /// Whether the DB `subscription_active` flag is true (set by Apple Server Notifications webhook).
    /// Acts as a server-side fallback when StoreKit can't find the local transaction
    /// (e.g. Sandbox, different device, TestFlight ↔ production mismatch).
    private(set) var dbSubscriptionActive = false

    /// Convenience: is the user currently entitled to premium features?
    /// True when **any** of these conditions hold:
    /// 1. Local StoreKit transaction is active (Apple purchase on this device)
    /// 2. DB `subscription_active = true` (Apple webhook confirmed)
    /// 3. DB `premium_override_until` is in the future (manual admin grant)
    var isEntitled: Bool {
        if case .subscribed = subscriptionState { return true }
        if dbSubscriptionActive { return true }
        return premiumOverrideActive
    }

    /// Product IDs for the currently active role.
    var roleProductIDs: [String] {
        activeRole == .sitter ? ProductID.sitterAll : ProductID.parentAll
    }

    // MARK: - Private

    private var transactionListener: Task<Void, Never>?

    // MARK: - Lifecycle

    static let shared = SubscriptionManager()

    private init() {}

    /// Call once at app launch to load products and begin listening for transactions.
    /// Uses the default role (parent). Call `configure(role:)` when user signs in.
    func configure() async {
        await loadProducts()
        startTransactionListener()
        await refreshEntitlementStatus()
    }

    /// Configure for a specific user role. Reloads products for that role.
    func configure(role: UserRole) async {
        activeRole = role
        await loadProducts()
        startTransactionListener()
        await refreshEntitlementStatus()
    }

    // MARK: - Load Products

    func loadProducts() async {
        isLoading = true
        errorMessage = nil

        do {
            let storeProducts = try await Product.products(for: roleProductIDs)
            // Sort so monthly appears first.
            products = storeProducts.sorted { $0.price < $1.price }
        } catch {
            errorMessage = "טעינת אפשרויות המנוי נכשלה. נסה שוב."
        }

        isLoading = false
    }

    // MARK: - Purchase

    /// Initiates a purchase for the given product.
    /// Returns `true` if the purchase succeeded.
    @discardableResult
    func purchase(_ product: Product) async -> Bool {
        isLoading = true
        errorMessage = nil

        do {
            let result = try await product.purchase()

            switch result {
            case .success(let verification):
                let transaction = try checkVerification(verification)
                await transaction.finish()
                await refreshEntitlementStatus()
                isLoading = false
                return true

            case .userCancelled:
                // No error — user simply dismissed the sheet.
                isLoading = false
                return false

            case .pending:
                // Ask-to-Buy or deferred payment.
                errorMessage = "הרכישה ממתינה לאישור."
                isLoading = false
                return false

            @unknown default:
                isLoading = false
                return false
            }
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
            return false
        }
    }

    // MARK: - Restore Purchases

    func restorePurchases() async {
        isLoading = true
        errorMessage = nil

        do {
            try await AppStore.sync()
            await refreshEntitlementStatus()
        } catch {
            errorMessage = "שחזור הרכישות נכשל. נסה שוב."
        }

        isLoading = false
    }

    // MARK: - Server-Side Entitlement Sync

    /// Syncs server-side entitlement flags from the user's DB profile.
    /// Call this on sign-in, on profile realtime updates, and on sign-out (pass `nil`).
    ///
    /// Two flags are synced:
    /// - `dbSubscriptionActive`: mirrors `subscription_active` (set by Apple webhook)
    /// - `premiumOverrideActive`: mirrors `premium_override_until > now` (admin grant)
    func updateOverrideStatus(from user: AppUser?) {
        premiumOverrideActive = user?.hasPremiumOverride ?? false
        dbSubscriptionActive = user?.subscriptionActive ?? false
    }

    // MARK: - Entitlement Check

    /// Reads the current entitlement from StoreKit 2's `Transaction.currentEntitlements`.
    /// Checks both sitter and parent product IDs for the active role.
    func refreshEntitlementStatus() async {
        var foundActive = false

        for await result in Transaction.currentEntitlements {
            guard let transaction = try? checkVerification(result) else { continue }

            // Check if the transaction matches ANY known product ID (covers role switches)
            if ProductID.all.contains(transaction.productID) {
                if transaction.revocationDate != nil {
                    subscriptionState = .revoked
                } else if let expiration = transaction.expirationDate, expiration < Date.now {
                    subscriptionState = .expired
                } else {
                    subscriptionState = .subscribed(
                        productID: transaction.productID,
                        expirationDate: transaction.expirationDate
                    )
                    foundActive = true
                }
            }
        }

        if !foundActive && subscriptionState != .revoked {
            subscriptionState = .notSubscribed
        }
    }

    // MARK: - Transaction Listener

    /// Listens for external transaction updates (renewals, revocations, refunds)
    /// that happen while the app is running.
    private func startTransactionListener() {
        guard transactionListener == nil else { return }
        transactionListener = Task.detached(priority: .background) { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if let transaction = try? self.checkVerification(result) {
                    await transaction.finish()
                    await self.refreshEntitlementStatus()
                }
            }
        }
    }

    // MARK: - Verification

    /// Unwraps a `VerificationResult`, throwing if StoreKit
    /// could not verify the transaction's JWS signature.
    private nonisolated func checkVerification<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified(_, let error):
            throw error
        case .verified(let value):
            return value
        }
    }

    #if DEBUG
    func setDebugState(_ newState: SubscriptionState, products: [Product] = []) {
        subscriptionState = newState
        self.products = products
    }
    #endif
}

// MARK: - Helpers

extension Product {
    /// User-facing price string (e.g. "₪19.90 / חודש").
    var localizedPeriodPrice: String {
        guard let subscription else { return displayPrice }
        let period = subscription.subscriptionPeriod
        let unitName: String = switch period.unit {
        case .month: "חודש"
        case .year:  "שנה"
        case .week:  "שבוע"
        case .day:   "יום"
        @unknown default: ""
        }
        return "\(displayPrice) / \(unitName)"
    }
}

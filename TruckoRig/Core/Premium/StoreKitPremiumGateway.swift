import Foundation
import StoreKit
import UIKit

struct PremiumCatalog: Equatable, Sendable {
    /// Monthly price exactly as StoreKit formats it. `nil` until StoreKit answers.
    var displayPrice: String?
    var includesFreeMonth: Bool
    /// Annual price from StoreKit. `nil` hides the annual choice (product not created or not returned).
    var annualDisplayPrice: String? = nil
    var annualIncludesFreeMonth: Bool = false
    /// Free-trial length StoreKit reported for each plan. `nil` uses `StoreTrialLength.fallback`.
    var monthlyTrial: StoreTrialLength? = nil
    var annualTrial: StoreTrialLength? = nil
    /// Whole percent the year saves against twelve months, from StoreKit's numeric prices.
    var annualSavingsPercent: Int? = nil
    /// Annual price divided by 12, formatted with that product's `priceFormatStyle`.
    var annualPerMonthDisplayPrice: String? = nil
    /// Twelve months minus the year, in the annual product's price format (GB-138 6.14).
    /// Nil when the year saves nothing.
    var annualSavingsDisplayPrice: String? = nil

    var offersAnnual: Bool { PremiumPolicy.displayPrice(annualDisplayPrice) != nil }

    func displayPrice(for plan: PremiumPlan) -> String? {
        switch plan {
        case .monthly: return PremiumPolicy.displayPrice(displayPrice)
        case .annual: return PremiumPolicy.displayPrice(annualDisplayPrice)
        }
    }

    func includesFreeMonth(for plan: PremiumPlan) -> Bool {
        switch plan {
        case .monthly: return includesFreeMonth
        case .annual: return annualIncludesFreeMonth
        }
    }

    /// Trial length to print for a plan: StoreKit's when known, else 14 days on both plans.
    func trialLength(for plan: PremiumPlan) -> StoreTrialLength {
        switch plan {
        case .monthly: return StoreTrialLength.resolved(monthlyTrial, plan: .monthly)
        case .annual: return StoreTrialLength.resolved(annualTrial, plan: .annual)
        }
    }
}

struct PremiumEntitlement: Equatable, Sendable {
    var isActive: Bool
    var purchaseID: String
    var facts: SubscriptionPeriodFacts
    var displayPrice: String?
    var plan: PremiumPlan? = nil
    /// StoreKit renewal info. Unknown (on-device entitlement only) counts as renewing.
    var willAutoRenew: Bool = true
}

enum PremiumPurchaseOutcome: Equatable {
    case success
    case cancelled
    case pending
    case unavailable
}

@MainActor
protocol PremiumGateway: AnyObject {
    func loadCatalog() async throws -> PremiumCatalog
    func currentEntitlement() async throws -> PremiumEntitlement?
    func purchase() async throws -> PremiumPurchaseOutcome
    func purchase(plan: PremiumPlan) async throws -> PremiumPurchaseOutcome
    func restore() async throws
    func showManageSubscriptions() async
    func updates() -> AsyncStream<Void>
}

extension PremiumGateway {
    /// Gateways that only know one product treat every plan as that product.
    func purchase(plan: PremiumPlan) async throws -> PremiumPurchaseOutcome {
        try await purchase()
    }
}

/// Preview and test stand-in. Premium stays off and nothing is scheduled.
@MainActor
final class InactivePremiumGateway: PremiumGateway {
    func loadCatalog() async throws -> PremiumCatalog {
        PremiumCatalog(displayPrice: nil, includesFreeMonth: true)
    }

    func currentEntitlement() async throws -> PremiumEntitlement? { nil }

    func purchase() async throws -> PremiumPurchaseOutcome { .unavailable }

    func restore() async throws {}

    func showManageSubscriptions() async {}

    func updates() -> AsyncStream<Void> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }
}

/// StoreKit 2. The trial end is the transaction expiration, or the renewal date when that is all StoreKit sent.
///
/// Nothing is cached between launches: Premium is off until StoreKit answers, and the answer is
/// read again on every launch and foreground (`PremiumController.refreshIfStale`).
@MainActor
final class StoreKitPremiumGateway: PremiumGateway {
    func loadCatalog() async throws -> PremiumCatalog {
        let products = try await products()
        let monthly = products[.monthly]
        let annual = products[.annual]
        // Apple gives one introductory offer per group: a driver who already used it sees no trial.
        let eligible = await Self.eligibleForIntroOffer(monthly ?? annual)
        return PremiumCatalog(
            displayPrice: monthly?.displayPrice,
            includesFreeMonth: eligible && (monthly.map(Self.offersFreeMonth) ?? false),
            annualDisplayPrice: annual?.displayPrice,
            annualIncludesFreeMonth: eligible && (annual.map(Self.offersFreeMonth) ?? false),
            monthlyTrial: monthly.flatMap(Self.trialLength),
            annualTrial: annual.flatMap(Self.trialLength),
            annualSavingsPercent: PremiumPolicy.annualSavingsPercent(monthly: monthly?.price, annual: annual?.price),
            annualPerMonthDisplayPrice: annual.map(Self.perMonthText),
            annualSavingsDisplayPrice: Self.savingsText(monthly: monthly, annual: annual)
        )
    }

    func currentEntitlement() async throws -> PremiumEntitlement? {
        // Offline the product list can fail or hang; the signed entitlements below still answer,
        // so the list gets a short deadline (GB-138 6.1).
        let products = await products(deadline: 5)
        // Statuses are per subscription group, so any product in the group returns both plans.
        if let subscription = products.values.compactMap(\.subscription).first,
           let statuses = try? await subscription.status {
            let mapped: [PremiumEntitlement] = statuses.compactMap { status in
                guard let transaction = try? status.transaction.payloadValue,
                      let renewal = try? status.renewalInfo.payloadValue else { return nil }
                var entitlement = Self.entitlement(
                    state: status.state,
                    transaction: transaction,
                    renewalDate: renewal.renewalDate,
                    products: products
                )
                entitlement.willAutoRenew = renewal.willAutoRenew
                return entitlement
            }
            if let trial = mapped.first(where: { $0.isActive && $0.facts.introductoryFreeTrial }) {
                return trial
            }
            if let active = mapped.first(where: \.isActive) {
                return active
            }
        }
        // Signed on-device entitlements: still works when the product list did not load.
        for await result in Transaction.currentEntitlements {
            guard let transaction = try? result.payloadValue,
                  PremiumPlan(productID: transaction.productID) != nil,
                  transaction.revocationDate == nil else { continue }
            if let expiration = transaction.expirationDate, expiration < Date() { continue }
            return Self.entitlement(
                state: .subscribed,
                transaction: transaction,
                renewalDate: nil,
                products: products
            )
        }
        return nil
    }

    func purchase() async throws -> PremiumPurchaseOutcome {
        try await purchase(plan: .monthly)
    }

    func purchase(plan: PremiumPlan) async throws -> PremiumPurchaseOutcome {
        guard let product = try await products()[plan] else { return .unavailable }
        switch try await product.purchase() {
        case .success(let verification):
            let transaction = try verification.payloadValue
            await transaction.finish()
            return .success
        case .userCancelled:
            return .cancelled
        case .pending:
            return .pending
        @unknown default:
            return .unavailable
        }
    }

    func restore() async throws {
        try await AppStore.sync()
    }

    func showManageSubscriptions() async {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard let scene else { return }
        try? await AppStore.showManageSubscriptions(in: scene)
    }

    func updates() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let task = Task {
                for await result in Transaction.updates {
                    if let transaction = try? result.payloadValue {
                        await transaction.finish()
                    }
                    continuation.yield(())
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// The product list, or empty when StoreKit fails or does not answer within the deadline.
    private func products(deadline seconds: Double) async -> [PremiumPlan: Product] {
        await withTaskGroup(of: [PremiumPlan: Product]?.self) { group in
            group.addTask { try? await self.products() }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? [:]
        }
    }

    /// Only products StoreKit returned. A plan missing from App Store Connect is simply absent.
    private func products() async throws -> [PremiumPlan: Product] {
        let loaded = try await Product.products(for: PremiumPolicy.allProductIDs)
        var byPlan: [PremiumPlan: Product] = [:]
        for product in loaded {
            if let plan = PremiumPlan(productID: product.id) { byPlan[plan] = product }
        }
        return byPlan
    }

    /// `true` when StoreKit cannot tell (no product), so the copy does not hide a trial by mistake.
    private static func eligibleForIntroOffer(_ product: Product?) async -> Bool {
        guard let subscription = product?.subscription else { return true }
        return await subscription.isEligibleForIntroOffer
    }

    /// Yearly price ÷ 12, in the product's own currency format. Not a second StoreKit price.
    private static func savingsText(monthly: Product?, annual: Product?) -> String? {
        guard let monthly, let annual else { return nil }
        let saved = monthly.price * 12 - annual.price
        return saved > 0 ? saved.formatted(annual.priceFormatStyle) : nil
    }

    private static func perMonthText(_ product: Product) -> String {
        let perMonth = PaywallPriceMath.monthlyEquivalent(ofAnnual: product.price)
        return perMonth.formatted(product.priceFormatStyle)
    }

    /// Length of the free introductory offer, straight from StoreKit.
    private static func trialLength(_ product: Product) -> StoreTrialLength? {
        guard let intro = product.subscription?.introductoryOffer, intro.paymentMode == .freeTrial else { return nil }
        let unit: StoreTrialLength.Unit
        switch intro.period.unit {
        case .day: unit = .day
        case .week: unit = .week
        case .month: unit = .month
        case .year: unit = .year
        @unknown default: return nil
        }
        return StoreTrialLength(periodValue: intro.period.value, unit: unit, periodCount: intro.periodCount)
    }

    private static func offersFreeMonth(_ product: Product) -> Bool {
        let intro = product.subscription?.introductoryOffer
        return intro?.paymentMode == .freeTrial || intro?.id == PremiumPolicy.freeMonthOfferID
    }

    /// Copies StoreKit's dates. Does not add a month to the purchase date.
    private static func entitlement(
        state: Product.SubscriptionInfo.RenewalState,
        transaction: Transaction,
        renewalDate: Date?,
        products: [PremiumPlan: Product]
    ) -> PremiumEntitlement {
        let plan = PremiumPlan(productID: transaction.productID)
        let entitled: Bool
        // Apple grants access while subscribed or in the grace period only. Billing retry has no
        // access (Android treats an on-hold subscription the same way); a refunded one is revoked.
        switch state {
        case .subscribed, .inGracePeriod:
            entitled = transaction.revocationDate == nil
        default:
            entitled = false
        }
        let facts = SubscriptionPeriodFacts(
            isEntitled: entitled,
            introductoryFreeTrial: isFreeTrial(transaction),
            transactionExpiration: transaction.expirationDate,
            renewalDate: renewalDate
        )
        return PremiumEntitlement(
            isActive: entitled,
            purchaseID: String(transaction.originalID),
            facts: facts,
            displayPrice: plan.flatMap { products[$0]?.displayPrice },
            plan: plan
        )
    }

    private static func isFreeTrial(_ transaction: Transaction) -> Bool {
        if #available(iOS 17.2, *) {
            if let offer = transaction.offer {
                let introductory = offer.type == .introductory || offer.id == PremiumPolicy.freeMonthOfferID
                return introductory && offer.paymentMode == .freeTrial
            }
        }
        if transaction.offerType == .introductory {
            let mode = transaction.offerPaymentModeStringRepresentation?.uppercased()
            return mode == nil || mode == "FREE_TRIAL"
        }
        return transaction.offerID == PremiumPolicy.freeMonthOfferID
    }
}

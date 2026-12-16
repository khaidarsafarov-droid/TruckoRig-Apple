import Foundation

/// Premium stand-in for UI tests. Same prices and 14-day trial as `PremiumUITests.storekit`.
///
/// `xcodebuild` on the GitHub macOS runner does not hand that file to StoreKit, so a real
/// `Product.purchase()` comes back empty. This gateway only exists while the UI-test launch
/// flag is set. A normal launch still uses StoreKit.
@MainActor
final class UITestPremiumGateway: PremiumGateway {
    private var purchased: PremiumPlan?

    func loadCatalog() async throws -> PremiumCatalog {
        let trial = StoreTrialLength(value: 14, unit: .day)
        let introductory = purchased == nil
        return PremiumCatalog(
            displayPrice: "$4.99",
            includesFreeMonth: introductory,
            annualDisplayPrice: "$49.99",
            annualIncludesFreeMonth: introductory,
            monthlyTrial: trial,
            annualTrial: trial,
            annualSavingsPercent: 16,
            annualPerMonthDisplayPrice: "$4.17",
            annualSavingsDisplayPrice: "$9.89"
        )
    }

    func currentEntitlement() async throws -> PremiumEntitlement? {
        guard let purchased else { return nil }
        let price = purchased == .annual ? "$49.99" : "$4.99"
        let end = Date().addingTimeInterval(14 * 24 * 60 * 60)
        return PremiumEntitlement(
            isActive: true,
            purchaseID: "uitest-\(purchased.rawValue)",
            facts: SubscriptionPeriodFacts(
                isEntitled: true,
                introductoryFreeTrial: true,
                transactionExpiration: end,
                renewalDate: end
            ),
            displayPrice: price,
            plan: purchased
        )
    }

    func purchase() async throws -> PremiumPurchaseOutcome {
        try await purchase(plan: .monthly)
    }

    func purchase(plan: PremiumPlan) async throws -> PremiumPurchaseOutcome {
        purchased = plan
        return .success
    }

    func restore() async throws {}

    func showManageSubscriptions() async {}

    func updates() -> AsyncStream<Void> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }
}

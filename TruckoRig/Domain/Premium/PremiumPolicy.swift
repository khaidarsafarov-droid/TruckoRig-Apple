import Foundation

/// One paid plan the driver can pick. Both live in the same App Store subscription group,
/// so StoreKit treats a switch as an upgrade or downgrade, never as a second subscription.
public enum PremiumPlan: String, CaseIterable, Equatable, Sendable {
    case monthly
    case annual

    /// App Store Connect product id. Must match the product created in the subscription group.
    public var productID: String {
        switch self {
        case .monthly: return PremiumPolicy.productID
        case .annual: return PremiumPolicy.annualProductID
        }
    }

    public init?(productID: String) {
        guard let plan = Self.allCases.first(where: { $0.productID == productID }) else { return nil }
        self = plan
    }
}

/// The App Store subscription. The free month is an introductory offer, not a timer in the app.
public enum PremiumPolicy {
    /// Monthly product id. Same id the Android app uses in Play Console.
    public static let productID = "premium_monthly_subscription"

    /// Annual product id, in the same subscription group as the monthly one.
    /// Android sells the year as base plan `yearly` of its single Play product.
    public static let annualProductID = "premium_yearly_subscription"

    /// Every product the app asks StoreKit for. A product StoreKit does not return is hidden.
    public static let allProductIDs: [String] = PremiumPlan.allCases.map(\.productID)

    /// Subscription group reference name in App Store Connect and in `Premium.storekit`.
    public static let subscriptionGroupName = "Premium"

    /// Introductory offer. StoreKit reports it on the transaction; the app does not invent the end date.
    public static let freeMonthOfferID = "free-month"

    /// StoreKit's formatted price, or `nil`. Screens show neutral copy without a number when `nil`.
    public static func displayPrice(_ storePrice: String?) -> String? {
        let trimmed = storePrice?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Whole percent the annual plan saves against twelve monthly payments, from StoreKit's
    /// numeric prices. `nil` when either price is missing or the year is not cheaper.
    public static func annualSavingsPercent(monthly: Decimal?, annual: Decimal?) -> Int? {
        guard let monthly, let annual, monthly > 0, annual > 0 else { return nil }
        let yearOfMonths = monthly * 12
        guard annual < yearOfMonths else { return nil }
        let saved = (yearOfMonths - annual) / yearOfMonths * 100
        let rounded = NSDecimalNumber(decimal: saved).doubleValue.rounded(.down)
        let percent = Int(rounded)
        return percent > 0 ? percent : nil
    }

    /// Ask once, before any purchase. Opening the app does not start the free trial.
    public static func shouldPromptForSubscription(subscribed: Bool, offerAlreadyHandled: Bool) -> Bool {
        !subscribed && !offerAlreadyHandled
    }

    /// Feature gates. Premium is an active store subscription, and that includes the store's
    /// introductory free trial. `firstLaunchAt` is the old on-device trial key: it stays on the
    /// phone and is ignored, so a driver still inside those 14 days is on the free plan.
    public static func isPremium(storeSubscriptionActive: Bool, firstLaunchAt: Date? = nil) -> Bool {
        _ = firstLaunchAt
        return storeSubscriptionActive
    }

    /// Opening or resuming the app asks StoreKit again when the last answer is older than this.
    /// `Transaction.currentEntitlements` reads the device's signed receipt, so the check is cheap
    /// and a refund or expiry is noticed on the next resume.
    public static let foregroundRefreshAge: TimeInterval = 5 * 60

    /// A clock set back (last check in the future) counts as stale, so StoreKit is asked again.
    public static func shouldRefreshOnForeground(now: Date, lastCheck: Date?) -> Bool {
        guard let lastCheck else { return true }
        if lastCheck > now { return true }
        return now.timeIntervalSince(lastCheck) >= foregroundRefreshAge
    }
}

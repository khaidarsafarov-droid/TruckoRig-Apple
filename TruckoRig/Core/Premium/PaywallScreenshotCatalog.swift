import Foundation

/// Prices for the App Store review screenshot when StoreKit has not returned a yearly product.
///
/// The numbers are the US storefront prices in `TruckoRig/Resources/Premium.storekit`
/// (`premium_monthly_subscription` 2.99, `premium_yearly_subscription` 24.99). A normal launch
/// never uses this: `screenshot` is true only for `-TruckoRigPaywallScreenshot`.
enum PaywallScreenshotCatalog {
    static func fallbackIfNeeded(_ loaded: PremiumCatalog, screenshot: Bool) -> PremiumCatalog {
        guard screenshot else { return loaded }
        let monthlyMissing = PremiumPolicy.displayPrice(loaded.displayPrice) == nil
        let annualMissing = PremiumPolicy.displayPrice(loaded.annualDisplayPrice) == nil
        guard monthlyMissing || annualMissing else { return loaded }

        var filled = loaded
        if monthlyMissing {
            filled.displayPrice = usd(PremiumPolicy.usMonthlyCatalogPrice)
            filled.includesFreeMonth = true
            if filled.monthlyTrial == nil {
                filled.monthlyTrial = .monthlyFallback
            }
        }
        if annualMissing {
            filled.annualDisplayPrice = usd(PremiumPolicy.usAnnualCatalogPrice)
            filled.annualIncludesFreeMonth = true
            if filled.annualTrial == nil {
                filled.annualTrial = .annualFallback
            }
        }
        if filled.annualSavingsPercent == nil {
            filled.annualSavingsPercent = PremiumPolicy.annualSavingsPercent(
                monthly: PremiumPolicy.usMonthlyCatalogPrice,
                annual: PremiumPolicy.usAnnualCatalogPrice
            )
        }
        return filled
    }

    /// en_US currency, the same shape StoreKit uses for the USA storefront (`$24.99`).
    static func usd(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = Locale(identifier: "en_US")
        formatter.currencyCode = "USD"
        return formatter.string(from: NSDecimalNumber(decimal: value)) ?? ""
    }
}

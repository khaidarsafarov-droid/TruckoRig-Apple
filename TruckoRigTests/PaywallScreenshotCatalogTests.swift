import XCTest
@testable import TruckoRig

final class PaywallScreenshotCatalogTests: XCTestCase {
    func testFallbackUsesTheStoreKitFileUSPrices() {
        let empty = PremiumCatalog(displayPrice: nil, includesFreeMonth: true)
        let filled = PaywallScreenshotCatalog.fallbackIfNeeded(empty, screenshot: true)
        XCTAssertEqual(filled.displayPrice, "$2.99")
        XCTAssertEqual(filled.annualDisplayPrice, "$24.99")
        XCTAssertEqual(filled.annualSavingsPercent, 30)
        XCTAssertTrue(filled.includesFreeMonth)
        XCTAssertTrue(filled.annualIncludesFreeMonth)
        XCTAssertEqual(filled.monthlyTrial, Optional(StoreTrialLength.monthlyFallback))
        XCTAssertEqual(filled.annualTrial, Optional(StoreTrialLength.annualFallback))
    }

    func testFallbackKeepsPricesStoreKitAlreadyReturned() {
        let loaded = PremiumCatalog(
            displayPrice: "$2.99",
            includesFreeMonth: true,
            annualDisplayPrice: "$24.99",
            annualIncludesFreeMonth: true,
            annualSavingsPercent: 30
        )
        XCTAssertEqual(PaywallScreenshotCatalog.fallbackIfNeeded(loaded, screenshot: true), loaded)
    }

    func testFallbackStaysOffForANormalLaunch() {
        let empty = PremiumCatalog(displayPrice: nil, includesFreeMonth: true)
        XCTAssertEqual(PaywallScreenshotCatalog.fallbackIfNeeded(empty, screenshot: false), empty)
    }
}

import XCTest
@testable import TruckoRigDomain

final class PremiumAccessTests: XCTestCase {
    /// A fresh install has no store subscription. The old on-device first-launch date does not grant Premium.
    func testFreshInstallWithNoSubscriptionIsNotPremium() {
        let firstLaunch = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(PremiumPolicy.isPremium(storeSubscriptionActive: false, firstLaunchAt: firstLaunch))
        XCTAssertFalse(PremiumPolicy.isPremium(storeSubscriptionActive: false, firstLaunchAt: nil))
        XCTAssertTrue(PremiumPolicy.isPremium(storeSubscriptionActive: true, firstLaunchAt: nil))
    }
}

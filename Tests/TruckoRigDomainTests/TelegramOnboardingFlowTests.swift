import XCTest
@testable import TruckoRigDomain

final class TelegramOnboardingFlowTests: XCTestCase {

    func testStepOrder() {
        XCTAssertEqual(TelegramOnboardingFlow.step(premiumUnlocked: false, tokenSaved: false), .premium)
        XCTAssertEqual(TelegramOnboardingFlow.step(premiumUnlocked: true, tokenSaved: false), .token)
        XCTAssertEqual(TelegramOnboardingFlow.step(premiumUnlocked: true, tokenSaved: true), .pair)
        XCTAssertEqual(TelegramOnboardingFlow.step(premiumUnlocked: false, tokenSaved: true), .pair)
    }

    func testPriceNote() {
        XCTAssertEqual(
            TelegramOnboardingFlow.priceNote(displayPrice: nil, includesFreeTrial: true, trialDays: 14),
            .trialNoPrice
        )
        XCTAssertEqual(
            TelegramOnboardingFlow.priceNote(displayPrice: "  ", includesFreeTrial: false, trialDays: 14),
            .paidNoPrice
        )
        let trial = TelegramOnboardingFlow.priceNote(displayPrice: "$2.99", includesFreeTrial: true, trialDays: 0)
        XCTAssertEqual(trial, .trial(days: 1, price: "$2.99"))
        let paid = TelegramOnboardingFlow.priceNote(displayPrice: "$2.99", includesFreeTrial: false, trialDays: 14)
        XCTAssertEqual(paid, .price("$2.99"))
        let euros = TelegramOnboardingFlow.priceNote(displayPrice: "4,99 €", includesFreeTrial: false, trialDays: 14)
        XCTAssertEqual(euros, .price("4,99 €"))
    }
}

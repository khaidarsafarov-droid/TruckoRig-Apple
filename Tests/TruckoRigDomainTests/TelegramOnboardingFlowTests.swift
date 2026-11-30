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
        XCTAssertNil(TelegramOnboardingFlow.priceNote(displayPrice: nil, includesFreeTrial: true))
        XCTAssertNil(TelegramOnboardingFlow.priceNote(displayPrice: "  ", includesFreeTrial: false))
        let trial = TelegramOnboardingFlow.priceNote(displayPrice: "$2.99", includesFreeTrial: true)
        XCTAssertEqual(trial, .trial(price: "$2.99"))
        let paid = TelegramOnboardingFlow.priceNote(displayPrice: "$2.99", includesFreeTrial: false)
        XCTAssertEqual(paid, .price("$2.99"))
    }
}

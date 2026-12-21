import XCTest
@testable import TruckoRigDomain

final class PaywallPitchTests: XCTestCase {
    func testTimelineDaysFollowTheIntroOffer() {
        let twoWeeks = PaywallPitch.timeline(trialDays: 14)
        XCTAssertEqual(twoWeeks.reminderDay, 12)
        XCTAssertEqual(twoWeeks.endDay, 14)

        let oneWeek = PaywallPitch.timeline(trialDays: 7)
        XCTAssertEqual(oneWeek.reminderDay, 5)
        XCTAssertEqual(oneWeek.endDay, 7)

        let month = PaywallPitch.timeline(trialDays: 30)
        XCTAssertEqual(month.reminderDay, 28)
        XCTAssertEqual(month.endDay, 30)
    }

    func testSubheadMatchesSettlementWeeks() {
        XCTAssertEqual(PaywallPitch.subhead(trialDays: 14), .twoSettlementWeeks)
        XCTAssertEqual(PaywallPitch.subhead(trialDays: 7), .oneSettlementWeek)
        XCTAssertEqual(PaywallPitch.subhead(trialDays: 30), .days(30))
        XCTAssertEqual(PaywallPitch.subhead(trialDays: 0), .days(1))
    }

    func testFullPaywallIsSettingsAndTheFirstShow() {
        XCTAssertEqual(PaywallPresentation.forEntry(.general), .full)
        XCTAssertEqual(PaywallPresentation.forEntry(.goal), .short)
        XCTAssertEqual(PaywallPresentation.forEntry(.export), .short)
        XCTAssertEqual(PaywallPresentation.forEntry(.scanner), .short)
        XCTAssertEqual(PaywallPresentation.forEntry(.smartFileImport), .short)
    }

    func testShortBulletsLeadWithTheLockedTool() {
        XCTAssertEqual(PaywallBullet.ordered(for: .goal).first, .week)
        XCTAssertEqual(PaywallBullet.ordered(for: .export).first, .export)
        XCTAssertEqual(PaywallBullet.ordered(for: .goal).count, 6)
        XCTAssertEqual(PaywallBullet.ordered(for: .telegram).first, .telegram)
        XCTAssertEqual(PaywallBullet.ordered(for: .tax).first, .tax)
        XCTAssertEqual(PaywallBullet.ordered(for: .scanner).first, .proof)
        XCTAssertEqual(Set(PaywallBullet.ordered(for: .map)), Set(PaywallBullet.allCases))
    }

    func testPerMonthAndSavingsComeFromTheDecimals() {
        let monthly = Decimal(string: "4.99")
        let annual = Decimal(string: "49.99")
        XCTAssertEqual(PremiumPolicy.annualSavingsPercent(monthly: monthly, annual: annual), 16)
        XCTAssertNil(PremiumPolicy.annualSavingsPercent(monthly: nil, annual: annual))
        XCTAssertNil(PremiumPolicy.annualSavingsPercent(monthly: monthly, annual: Decimal(string: "80")))
        guard let annual else {
            XCTFail("annual price did not parse")
            return
        }

        let perMonth = PaywallPriceMath.monthlyEquivalent(ofAnnual: annual)
        let text = PaywallPriceMath.format(perMonth, currencyCode: "USD", locale: Locale(identifier: "en_US"))
        XCTAssertEqual(text, "$4.17")

        let euro = PaywallPriceMath.format(perMonth, currencyCode: "EUR", locale: Locale(identifier: "fr_FR"))
        XCTAssertFalse(euro.contains("$"))
        XCTAssertTrue(euro.contains("4"))
    }

    func testStoreKitReminderIsTwoDaysBeforeTheEnd() {
        XCTAssertEqual(TrialReminderPolicy.lead, 2 * 24 * 60 * 60)
        let end = Date(timeIntervalSince1970: 1_700_000_000)
        let trigger = TrialReminderPolicy.triggerDate(trialEnd: end)
        XCTAssertEqual(trigger.timeIntervalSince(end), -TrialReminderPolicy.lead)
    }
}

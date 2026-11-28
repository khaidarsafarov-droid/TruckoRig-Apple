import Foundation
import XCTest
@testable import TruckoRigDomain

final class LoadFieldsExtractorTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_795_000_000)

    func testChatMessageInRussianSlangIsRead() {
        let text = "берем Laredo TX завтра, сдаем Memphis TN, ставка $2400, 990 mi, штраф $250 за опоздание"
        let fields = LoadFieldsExtractor.extract(text, reference: reference)
        XCTAssertEqual(fields.rate, 2400)
        XCTAssertEqual(fields.miles, 990)
        XCTAssertEqual(fields.pointA, "Laredo, TX")
        XCTAssertEqual(fields.pointB, "Memphis, TN")
    }

    func testStopBlocksBeatBillingAddressAndLatestReceiverIsDelivery() {
        let text = """
            C.H. Robinson Carrier Load Confirmation - #405515639
            SHIPPER #1:     Acme Glass             Pick Up Date:   08/02/22
                            Columbus, OH 43207
            RECEIVER #1:    Store A                Delivery Date:  08/03/22
                            Harrisburg, PA 17104
            RECEIVER #2:    Store B                Delivery Date:  08/04/22
                            Denver, PA 17517-9774
            Rate Details
            Line Haul - FLAT RATE        1     $2,481.00     $2,481.00
            Total:                                            $2,481.00
            SUBMIT FREIGHT BILL TO:
                                      CHRW Billing
                                      Chicago, IL 60654
            """
        let fields = LoadFieldsExtractor.extract(text, reference: reference)
        XCTAssertEqual(fields.rate, 2481)
        XCTAssertEqual(fields.pointA, "Columbus, OH")
        XCTAssertEqual(fields.pointB, "Denver, PA")
        XCTAssertEqual(fields.tripId, "405515639")
    }

    func testPenaltyIsNeverTheRateInAGenericConfirmation() {
        let text = "RATE CONFIRMATION\nLoad # 7C54089\nTotal Rate: $1,100.00\nLate fee: $250 per occurrence\n284 Miles"
        let fields = LoadFieldsExtractor.extract(text, reference: reference)
        XCTAssertEqual(fields.rate, 1100)
        XCTAssertEqual(fields.miles, 284)
    }

    func testOcrLeadingFiveIsFixedAgainstItemisedSum() {
        let text = "Line Haul $1,600.00\nFuel Surcharge $250.00\nTotal Carrier Pay: 51,850.00\nPickup: Dallas, TX 75201"
        XCTAssertEqual(RateConTextExtractor.extract(text).rate, 1850)
    }

    func testSlashOrderIsDecidedForTheWholeMessage() {
        let today = ParserDay(year: 2026, month: 11, day: 18)
        XCTAssertNotNil(today)
        guard let today else { return }
        XCTAssertEqual(MultilingualDate.extract("PU 12/01 08:00, DEL 11/30", today: today)?.iso, "2026-12-01")
        XCTAssertEqual(MultilingualDate.extract("PU 29/11 08:00 DEL 01/12", today: today)?.iso, "2026-11-29")
        XCTAssertEqual(MultilingualDate.extract("carga 05.12 temprano", today: today)?.iso, "2026-12-05")
    }

    func testBotAsksForMissingFieldsAndSavesAfterReplies() {
        let text = """
            Load # 884120
            Pickup: Laredo, TX 78045 12/01 08:00
            Delivery: Memphis, TN 38118 12/02 07:00
            990 miles, dry van 53', 42000 lbs
            """
        let decision = TelegramIngest.decide(text, reference: reference)
        guard case .partialLoad(_, let missing, let draft) = decision else {
            return XCTFail("a load without a rate must come back as a partial load, got \(decision)")
        }
        XCTAssertEqual(missing, ["rate"])
        let filled = IncompleteLoadFill.apply(draft, reply: "$2,400")
        XCTAssertEqual(filled?.rate, 2400)
        XCTAssertEqual(filled?.missingKeys, [])
        XCTAssertNil(IncompleteLoadFill.apply(draft, reply: "/cancel"))
    }

    func testReplyFillsTripThenRateThenStops() {
        var draft = TelegramPartialDraft(fields: LoadFields(), raw: "")
        XCTAssertEqual(draft.missingKeys, ["trip", "rate", "pickup", "delivery"])
        for reply in ["t-114r1s5mh", "1771.47", "West Jefferson, OH", "Montgomery, PA"] {
            draft = IncompleteLoadFill.apply(draft, reply: reply) ?? draft
        }
        XCTAssertEqual(draft.tripId, "T-114R1S5MH")
        XCTAssertEqual(draft.rate, 1771.47)
        XCTAssertEqual(draft.load.pointB, "Montgomery, PA")
        XCTAssertTrue(draft.missingKeys.isEmpty)
    }

    func testTypoInFollowUpKeepsTheDraft() throws {
        var draft = TelegramPartialDraft(fields: LoadFields(), raw: "")
        draft.tripId = "T-114R1S5MH"
        XCTAssertEqual(draft.missingKeys.first, "rate")
        XCTAssertEqual(IncompleteLoadFill.classify(draft, reply: "abc"), .invalid(field: "rate"))
        XCTAssertNil(IncompleteLoadFill.apply(draft, reply: "abc"))
        XCTAssertEqual(IncompleteLoadFill.classify(draft, reply: "/cancel"), .notAnswer)
        let paste = String(repeating: "Pickup somewhere far away. ", count: 3)
        XCTAssertEqual(IncompleteLoadFill.classify(draft, reply: paste), .notAnswer)
        guard case .filled(let filled) = IncompleteLoadFill.classify(draft, reply: "$1,900") else {
            return XCTFail("a money reply must fill the rate")
        }
        XCTAssertEqual(filled.rate, 1900)
        XCTAssertNil(filled.invalidReplies)
    }

    func testOldDraftWithoutCounterStillDecodes() throws {
        let json = #"{"tripId":"T-1","rate":0,"miles":0,"pointA":"","pointB":"","raw":"x"}"#
        let draft = try JSONDecoder().decode(TelegramPartialDraft.self, from: Data(json.utf8))
        XCTAssertNil(draft.invalidReplies)
    }
}

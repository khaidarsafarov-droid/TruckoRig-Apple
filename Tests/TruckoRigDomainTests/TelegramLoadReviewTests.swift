import Foundation
import XCTest
@testable import TruckoRigDomain

/// Doubtful Telegram loads (unusual rate per mile, pickup after delivery) are saved without «Да / Править».
/// The review helpers stay only to finish reviews opened by older app versions.
final class TelegramLoadReviewTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_795_000_000)
    static let lowRateLoad = """
    Load #: 4455667
    Pickup: Dallas, TX 75201
    Delivery: Atlanta, GA 30301
    Rate: $300.00
    Miles: 1,000
    """
    static let pickupAfterDeliveryLoad = """
    Load #: 4455668
    Pickup: Dallas, TX 75201 03/20/2026
    Delivery: Atlanta, GA 30301 03/18/2026
    Rate: $2,300.00
    Miles: 800
    """

    private func loads(_ text: String) -> [ParsedLoad] {
        guard case .saveLoads(let loads) = TelegramIngest.decide(text, reference: reference) else { return [] }
        return loads
    }

    func testLowRatePerMileIsRecognizedAsASavableLoad() throws {
        guard case .saveLoads(let parsed) = TelegramIngest.decide(Self.lowRateLoad, reference: reference) else {
            return XCTFail("low rate per mile load should be recognized and saved")
        }
        XCTAssertEqual(parsed.count, 1)
        // The flag is still reported for diagnostics, but the engine no longer holds the load
        // for a review.
        let flags = TelegramLoadReview.blockingFlags(parsed, text: Self.lowRateLoad, reference: reference)
        XCTAssertEqual(flags, [.rpmLow])
    }

    func testPickupAfterDeliveryIsRecognizedAsASavableLoad() throws {
        let decision = TelegramIngest.decide(Self.pickupAfterDeliveryLoad, reference: reference)
        guard case .saveLoads(let parsed) = decision else {
            return XCTFail("pickup-after-delivery load should be recognized and saved")
        }
        XCTAssertEqual(parsed.count, 1)
        XCTAssertTrue(
            TelegramLoadReview.blockingFlags(parsed, text: Self.pickupAfterDeliveryLoad, reference: reference)
                .contains(.pickupAfterDelivery)
        )
    }

    func testOrdinaryLoadIsSavedWithoutAsking() {
        let text = Self.lowRateLoad.replacingOccurrences(of: "$300.00", with: "$2,300.00")
        let parsed = loads(text)
        XCTAssertEqual(parsed.count, 1)
        XCTAssertTrue(TelegramLoadReview.blockingFlags(parsed, text: text, reference: reference).isEmpty)
    }

    func testBatchesAreNotGated() throws {
        let load = try XCTUnwrap(loads(Self.lowRateLoad).first)
        let flags = TelegramLoadReview.blockingFlags([load, load], text: Self.lowRateLoad, reference: reference)
        XCTAssertTrue(flags.isEmpty)
    }

    func testMessageKeyboardAndEdit() throws {
        let load = try XCTUnwrap(loads(Self.lowRateLoad).first)
        let review = TelegramLoadReviewDraft(
            raw: Self.lowRateLoad, date: nil, fileName: nil,
            draft: TelegramPartialDraft(fields: LoadFields(load), raw: Self.lowRateLoad), flags: [.rpmLow]
        )
        let message = TelegramLoadReview.message(review, .ru)
        XCTAssertTrue(message.contains("Ставка за милю слишком низкая"))
        XCTAssertTrue(message.contains("(Да)"))
        let keyboard = TelegramLoadReview.keyboard(.ru)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(keyboard.utf8)) as? [String: Any])
        let row = try XCTUnwrap((json["inline_keyboard"] as? [[[String: String]]])?.first)
        XCTAssertEqual(row.map { $0["text"] }, ["Да", "Править"])
        XCTAssertEqual(row.map { $0["callback_data"] }, [TelegramLoadReview.yes, TelegramLoadReview.edit])
        XCTAssertTrue(TelegramReceiptData.isCallback(TelegramLoadReview.yes))

        let edit = try XCTUnwrap(TelegramLoadReview.editDraft(review))
        XCTAssertEqual(edit.rate, 0)
        XCTAssertEqual(edit.missingKeys, ["rate"])
        var dates = review
        dates.flags = [ReviewFlag.pickupAfterDelivery.rawValue]
        XCTAssertNil(TelegramLoadReview.editDraft(dates))

        let data = try JSONEncoder().encode(review)
        XCTAssertEqual(try JSONDecoder().decode(TelegramLoadReviewDraft.self, from: data), review)
    }

    func testReviewTapIsRoutedAsAReceiptCallback() {
        let update = TelegramUpdate(
            updateId: 1, chatId: "7", chatType: "private", text: TelegramLoadReview.yes,
            callbackQueryId: "cb", isCallbackQuery: true
        )
        let context = TelegramRouterContext(boundChatId: 7, language: .ru)
        let steps = TelegramRouter.steps(for: update, context: context)
        XCTAssertTrue(steps.contains(.receipt(chatId: "7", data: TelegramLoadReview.yes)))
    }
}

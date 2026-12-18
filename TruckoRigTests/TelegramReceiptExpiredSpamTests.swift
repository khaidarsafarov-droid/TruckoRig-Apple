import XCTest
@testable import TruckoRig

/// The chat from the Dec 7 screenshot: a rate confirmation was reviewed, then "draft expired"
/// arrived five times. Extra sync passes and extra taps must not repeat that line, and a load
/// review is not a receipt. Mirrors Android `TelegramReceiptExpiredSpamTest`.
@MainActor
final class TelegramReceiptExpiredSpamTests: XCTestCase {

    private var suiteNames: [String] = []

    override func tearDown() {
        for name in suiteNames {
            UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
        }
        suiteNames = []
        super.tearDown()
    }

    func testSameRateConUpdateIsSavedOnceAndDoesNotAskOrExpire() async throws {
        let body = try updatesJSON(chat: chat, text: Self.needsReview, updateId: 7)
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 200, body: body))
        )
        let harness = try makeHarness(transport: transport)
        harness.prefs.chatId = Int64(chat)
        // The offset is cleared each pass: getUpdates handed the same row back because the
        // previous offset was not confirmed yet. The handled-id ledger is what keeps it to one reply.
        for _ in 0..<Self.passes {
            harness.prefs.offset = 0
            _ = await harness.engine.runOnce(token: token)
        }
        let texts = messageTexts(transport)
        // A recognized load is saved right away, without the «Да / Править» review.
        XCTAssertEqual(texts.filter { $0.hasPrefix(reviewPrefix(harness.settings)) }.count, 0)
        XCTAssertEqual(texts.filter { $0.contains(expiredLine(harness.settings)) }.count, 0)
        XCTAssertEqual(texts.count, 1)
        XCTAssertEqual(try harness.database.loads().count, 1)
        XCTAssertNil(harness.prefs.loadReview(String(chat)))
        XCTAssertTrue(harness.prefs.isUpdateHandled(7))
    }

    func testRepeatedYesOnAFinishedLoadReviewDoesNotSendReceiptExpired() async throws {
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 200, body: #"{"ok":true,"result":[]}"#))
        )
        let harness = try makeHarness(transport: transport)
        harness.prefs.chatId = Int64(chat)
        seedSavedReview(harness.prefs)
        for index in 0..<Self.passes {
            let body = try callbackJSON(chat: chat, data: TelegramLoadReview.yes, updateId: 30 + index)
            transport.getUpdates = .success(TelegramHTTPResponse(status: 200, body: body))
            _ = await harness.engine.runOnce(token: token)
        }
        let texts = messageTexts(transport)
        XCTAssertEqual(try harness.database.loads().count, 1)
        XCTAssertEqual(texts.filter { $0.contains(expiredLine(harness.settings)) }.count, 0)
        XCTAssertEqual(texts.count, 1)
        XCTAssertNil(harness.prefs.loadReview(String(chat)))
    }

    func testTapsAfterTheLoadReviewDraftIsGoneStayQuiet() async throws {
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 200, body: #"{"ok":true,"result":[]}"#))
        )
        let harness = try makeHarness(transport: transport)
        harness.prefs.chatId = Int64(chat)
        for index in 0..<Self.passes {
            let body = try callbackJSON(chat: chat, data: TelegramLoadReview.yes, updateId: 20 + index)
            transport.getUpdates = .success(TelegramHTTPResponse(status: 200, body: body))
            _ = await harness.engine.runOnce(token: token)
        }
        let texts = messageTexts(transport)
        XCTAssertEqual(texts.filter { $0.contains(expiredLine(harness.settings)) }.count, 0)
        XCTAssertTrue(texts.isEmpty)
        XCTAssertEqual(try harness.database.loads().count, 0)
        XCTAssertEqual(transport.urls.filter { $0.contains("/answerCallbackQuery") }.count, Self.passes)
    }

    func testOneExpiredReceiptDraftIsAnnouncedOnceAcrossSyncPasses() async throws {
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 200, body: #"{"ok":true,"result":[]}"#))
        )
        let harness = try makeHarness(transport: transport)
        harness.prefs.chatId = Int64(chat)
        harness.prefs.setReceipt(String(chat), Self.paycheckDraft)
        harness.prefs.expireReceiptDraft(String(chat))
        for index in 0..<Self.passes {
            let body = try callbackJSON(chat: chat, data: TelegramReceiptData.confirm, updateId: 40 + index)
            transport.getUpdates = .success(TelegramHTTPResponse(status: 200, body: body))
            _ = await harness.engine.runOnce(token: token)
        }
        // Same confirm again, with the offset rolled back the way an unconfirmed poll comes back.
        harness.prefs.offset = 0
        let again = try callbackJSON(chat: chat, data: TelegramReceiptData.confirm, updateId: 40)
        transport.getUpdates = .success(TelegramHTTPResponse(status: 200, body: again))
        _ = await harness.engine.runOnce(token: token)

        let texts = messageTexts(transport)
        let expired = expiredLine(harness.settings)
        XCTAssertEqual(texts.filter { $0.contains(expired) }.count, 1)
        XCTAssertEqual(texts.count, 1)
        XCTAssertTrue(try harness.database.fetchGraph().paychecks.isEmpty)
    }

    private func seedSavedReview(_ prefs: TelegramPrefs) {
        let fields = LoadFields(
            tripId: "T-116KYL6KW",
            rate: 2500,
            miles: 850,
            pointA: "Garner, NC",
            pointB: "Perrysburg, OH"
        )
        let draft = TelegramPartialDraft(fields: fields, raw: Self.savedLoad)
        let review = TelegramLoadReviewDraft(
            raw: Self.savedLoad, date: nil, fileName: nil, draft: draft, flags: [.rpmLow]
        )
        prefs.setLoadReview(String(chat), review)
    }

    private func expiredLine(_ settings: AppSettings) -> String {
        TelegramCopy.text("sync_receipt_expired", language(settings))
    }

    private func reviewPrefix(_ settings: AppSettings) -> String {
        let probed = TelegramCopy.text("sync_load_needs_review", language(settings), "\u{1}")
        return probed.components(separatedBy: "\u{1}").first ?? probed
    }

    private func language(_ settings: AppSettings) -> TelegramLanguage {
        TelegramLanguage.resolve(
            appLanguage: settings.language.rawValue,
            deviceIdentifier: Locale.current.identifier
        )
    }

    private func messageTexts(_ transport: ScriptedTelegramTransport) -> [String] {
        transport.sentTexts.compactMap { Self.formFields($0)["text"] }
    }

    private static func formFields(_ body: String) -> [String: String] {
        var fields: [String: String] = [:]
        for part in body.split(separator: "&") {
            let pieces = part.split(separator: "=", maxSplits: 1).map(String.init)
            guard pieces.count == 2 else { continue }
            fields[formDecode(pieces[0])] = formDecode(pieces[1])
        }
        return fields
    }

    private static func formDecode(_ value: String) -> String {
        let spaced = value.replacingOccurrences(of: "+", with: " ")
        return spaced.removingPercentEncoding ?? spaced
    }

    private struct Harness {
        var database: AppDatabase
        var prefs: TelegramPrefs
        var settings: AppSettings
        var engine: TelegramEngine
    }

    private func makeHarness(transport: ScriptedTelegramTransport) throws -> Harness {
        let name = "telegram-expired-spam-\(UUID().uuidString)"
        suiteNames.append(name)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        let database = try AppDatabase.ephemeral()
        let settings = AppSettings(defaults: defaults, widgetDefaults: defaults)
        let prefs = TelegramPrefs(defaults: defaults)
        let engine = TelegramEngine(database: database, settings: settings, prefs: prefs, session: transport)
        return Harness(database: database, prefs: prefs, settings: settings, engine: engine)
    }

    private func callbackJSON(chat: Int, data: String, updateId: Int) throws -> String {
        let payload: [String: Any] = [
            "ok": true,
            "result": [[
                "update_id": updateId,
                "callback_query": [
                    "id": "cb-\(updateId)",
                    "data": data,
                    "message": ["message_id": 4, "chat": ["id": chat, "type": "private"]],
                ],
            ]],
        ]
        let json = try JSONSerialization.data(withJSONObject: payload)
        return String(decoding: json, as: UTF8.self)
    }

    private func updatesJSON(chat: Int, text: String, updateId: Int) throws -> String {
        let payload: [String: Any] = [
            "ok": true,
            "result": [[
                "update_id": updateId,
                "message": [
                    "message_id": 3,
                    "date": 1_700_000_000,
                    "text": text,
                    "chat": ["id": chat, "type": "private"],
                ],
            ]],
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        return String(decoding: data, as: UTF8.self)
    }

    /// Same shape as the token the other engine tests script. It never leaves this process.
    private let token = "123456789:AAHabcdefghijklmnopqrstuvwxyz0123456789"
    private let chat = 7

    private static let passes = 5

    /// $300 for 1,000 miles: a rate per mile no broker pays, once held for «Да / Править».
    private static let needsReview = "Load #: 4455667\nPickup: Dallas, TX 75201\nDelivery: Atlanta, GA 30301\n" +
        "Rate: $300.00\nMiles: 1,000"

    private static let savedLoad = """
    Trip ID: T-116KYL6KW
    Total Rate: 2500.00
    Total Loaded Miles: 850 mi
    Pu-address: SWF2, Garner, NC
    Del-address: TOL3, Perrysburg, OH
    """

    private static let paycheckDraft = TelegramReceiptDraft(
        kind: "paycheck",
        amount: 100,
        text: "Net Pay 100.00",
        awaitingTyped: false,
        date: nil,
        gallons: nil,
        pricePerGallon: nil,
        location: nil,
        driverName: nil,
        weekHint: nil,
        fileName: nil
    )
}

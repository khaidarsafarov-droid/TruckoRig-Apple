import XCTest
@testable import TruckoRig

/// The long-poll engine with a scripted HTTP client: a failed poll, an offline catch-up, and a saved load.
@MainActor
final class TelegramEngineTests: XCTestCase {

    private var suiteNames: [String] = []

    override func tearDown() {
        for name in suiteNames {
            UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
        }
        suiteNames = []
        super.tearDown()
    }

    func testRunOnceRecordsAFailedGetUpdates() async throws {
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 500, body: "unavailable"))
        )
        let harness = try makeHarness(transport: transport)
        let outcome = await harness.engine.runOnce(token: token)
        XCTAssertTrue(outcome.failed)
        XCTAssertEqual(outcome.status, 500)
        XCTAssertEqual(outcome.processed, 0)
        XCTAssertTrue(try harness.database.loads().isEmpty)
        XCTAssertTrue(transport.urls.contains { $0.contains("/getUpdates") && $0.contains("timeout=25") })
    }

    func testCatchUpFailsOfflineWithoutWriting() async throws {
        let transport = ScriptedTelegramTransport(getUpdates: .failure(URLError(.notConnectedToInternet)))
        let harness = try makeHarness(transport: transport)
        let outcome = await harness.engine.catchUp(token: token)
        XCTAssertTrue(outcome.failed)
        XCTAssertEqual(outcome.processed, 0)
        XCTAssertTrue(try harness.database.loads().isEmpty)
        XCTAssertEqual(harness.prefs.offset, 0)
        XCTAssertTrue(transport.urls.contains { $0.contains("/getUpdates") && $0.contains("timeout=0") })
    }

    func testRunOnceWritesAParsedLoad() async throws {
        let text = """
        Trip ID: T-116KYL6KW
        Total Rate: 2500.00
        Total Loaded Miles: 850 mi
        Pu-address: SWF2, Garner, NC
        Del-address: TOL3, Perrysburg, OH
        """
        let body = try updatesJSON(chat: 7, text: text)
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 200, body: body))
        )
        let harness = try makeHarness(transport: transport)
        harness.prefs.chatId = 7
        let changes = JournalWrites()
        harness.engine.onJournalChanged = { _ in changes.value += 1 }

        let outcome = await harness.engine.runOnce(token: token)
        XCTAssertFalse(outcome.failed)
        XCTAssertEqual(outcome.processed, 1)
        XCTAssertEqual(harness.prefs.offset, 9)
        XCTAssertEqual(harness.prefs.lastLoadTrip, "T-116KYL6KW")
        XCTAssertGreaterThan(changes.value, 0)
        let stored = try XCTUnwrap(harness.database.load(tripId: "T-116KYL6KW"))
        XCTAssertEqual(stored.totalRate, 2500, accuracy: 0.001)
        XCTAssertEqual(stored.totalMiles, 850, accuracy: 0.001)
        XCTAssertEqual(stored.pointA ?? "", "Garner, NC")
        XCTAssertEqual(stored.pointB ?? "", "Perrysburg, OH")
    }

    func testCatchUpKeepsAnUpdateTelegramDidNotAccept() async throws {
        let text = """
        Trip ID: T-116KYL6KW
        Total Rate: 2500.00
        Total Loaded Miles: 850 mi
        Pu-address: SWF2, Garner, NC
        Del-address: TOL3, Perrysburg, OH
        """
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 200, body: try updatesJSON(chat: 7, text: text)))
        )
        transport.acceptsMessages = false
        let harness = try makeHarness(transport: transport)
        harness.prefs.chatId = 7
        let outcome = await harness.engine.catchUp(token: token)
        XCTAssertTrue(outcome.failed)
        // The offset stays put, so the next poll retries the update instead of dropping it.
        XCTAssertEqual(harness.prefs.offset, 0)
        XCTAssertEqual(harness.prefs.poison(8), 1)
    }

    func testTypoInFollowUpKeepsThePartialLoad() async throws {
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 200, body: try updatesJSON(chat: 7, text: "abc")))
        )
        let harness = try makeHarness(transport: transport)
        harness.prefs.chatId = 7
        var fields = LoadFields()
        fields.tripId = "T-116KYL6KW"
        fields.pointA = "Garner, NC"
        fields.pointB = "Perrysburg, OH"
        harness.prefs.setPartialLoad("7", TelegramPartialDraft(fields: fields, raw: "T-116KYL6KW"))
        _ = await harness.engine.runOnce(token: token)
        let kept = try XCTUnwrap(harness.prefs.partialLoad("7"))
        XCTAssertEqual(kept.tripId, "T-116KYL6KW")
        XCTAssertEqual(kept.invalidReplies, 1)
        XCTAssertTrue(try harness.database.loads().isEmpty)
    }

    func testStashKeepsOnlyTheNewestMessages() throws {
        let name = "telegram-stash-\(UUID().uuidString)"
        suiteNames.append(name)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let prefs = TelegramPrefs(defaults: defaults)
        let rows = (1...80).map { TelegramStash(updateId: Int64($0), chatId: "7", text: "m\($0)", date: nil) }
        prefs.setStash(rows)
        let kept = prefs.stash()
        XCTAssertEqual(kept.count, TelegramPrefs.stashLimit)
        XCTAssertEqual(kept.first?.updateId, 31)
        XCTAssertEqual(kept.last?.updateId, 80)
    }

    func testDoubtfulLoadIsSavedImmediatelyWithoutAsking() async throws {
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(
                status: 200, body: try updatesJSON(chat: 7, text: Self.lowRateLoad)
            ))
        )
        let harness = try makeHarness(transport: transport)
        harness.prefs.chatId = 7
        _ = await harness.engine.runOnce(token: token)
        XCTAssertEqual(try harness.database.loads().count, 1)
        XCTAssertNil(harness.prefs.loadReview("7"))
        XCTAssertFalse(transport.sentTexts.contains { $0.contains(TelegramLoadReview.yes) })
        XCTAssertFalse(transport.sentTexts.contains { $0.contains("inline_keyboard") })
    }

    func testLoadWithPickupAfterDeliveryIsSavedImmediatelyWithoutAsking() async throws {
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(
                status: 200, body: try updatesJSON(chat: 7, text: Self.pickupAfterDeliveryLoad)
            ))
        )
        let harness = try makeHarness(transport: transport)
        harness.prefs.chatId = 7
        _ = await harness.engine.runOnce(token: token)
        XCTAssertEqual(try harness.database.loads().count, 1)
        XCTAssertNil(harness.prefs.loadReview("7"))
        XCTAssertFalse(transport.sentTexts.contains { $0.contains("inline_keyboard") })
    }

    /// A «Да» button from a review opened before the update still saves the load it was holding.
    func testOldYesButtonStillSavesAPendingReview() async throws {
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 200, body: #"{"ok":true,"result":[]}"#))
        )
        let harness = try makeHarness(transport: transport)
        harness.prefs.chatId = 7
        seedPendingReview(harness.prefs)
        transport.getUpdates = .success(TelegramHTTPResponse(
            status: 200, body: try callbackJSON(chat: 7, data: TelegramLoadReview.yes, updateId: 9)
        ))
        _ = await harness.engine.runOnce(token: token)
        XCTAssertEqual(try harness.database.loads().count, 1)
        XCTAssertNil(harness.prefs.loadReview("7"))
    }

    /// A «Править» button from a review opened before the update still asks for the rate again.
    func testOldEditButtonStillAsksForTheRateAgain() async throws {
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 200, body: #"{"ok":true,"result":[]}"#))
        )
        let harness = try makeHarness(transport: transport)
        harness.prefs.chatId = 7
        seedPendingReview(harness.prefs)
        transport.getUpdates = .success(TelegramHTTPResponse(
            status: 200, body: try callbackJSON(chat: 7, data: TelegramLoadReview.edit, updateId: 9)
        ))
        _ = await harness.engine.runOnce(token: token)
        XCTAssertTrue(try harness.database.loads().isEmpty)
        XCTAssertNil(harness.prefs.loadReview("7"))
        XCTAssertEqual(harness.prefs.partialLoad("7")?.missingKeys, ["rate"])
    }

    private func seedPendingReview(_ prefs: TelegramPrefs) {
        var fields = LoadFields()
        fields.tripId = "4455667"
        fields.rate = 300
        fields.miles = 1000
        fields.pointA = "Dallas, TX"
        fields.pointB = "Atlanta, GA"
        let draft = TelegramPartialDraft(fields: fields, raw: Self.lowRateLoad)
        prefs.setLoadReview("7", TelegramLoadReviewDraft(
            raw: Self.lowRateLoad, date: nil, fileName: nil, draft: draft, flags: [.rpmLow]
        ))
    }

    /// $300 for 1,000 miles: a rate per mile no broker pays.
    private static let lowRateLoad = "Load #: 4455667\nPickup: Dallas, TX 75201\nDelivery: Atlanta, GA 30301\n" +
        "Rate: $300.00\nMiles: 1,000"
    /// Normal rate, but the pickup is after the delivery.
    private static let pickupAfterDeliveryLoad = "Load #: 4455668\nPickup: Dallas, TX 75201 03/20/2026\n" +
        "Delivery: Atlanta, GA 30301 03/18/2026\nRate: $2,300.00\nMiles: 800"

    private let token = "123456789:AAHabcdefghijklmnopqrstuvwxyz0123456789"

    private struct Harness {
        var database: AppDatabase
        var prefs: TelegramPrefs
        var engine: TelegramEngine
    }

    private func makeHarness(transport: ScriptedTelegramTransport) throws -> Harness {
        let name = "telegram-engine-\(UUID().uuidString)"
        suiteNames.append(name)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        let database = try AppDatabase.ephemeral()
        let settings = AppSettings(defaults: defaults, widgetDefaults: defaults)
        let prefs = TelegramPrefs(defaults: defaults)
        let engine = TelegramEngine(database: database, settings: settings, prefs: prefs, session: transport)
        return Harness(database: database, prefs: prefs, engine: engine)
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

    private func updatesJSON(chat: Int, text: String) throws -> String {
        let payload: [String: Any] = [
            "ok": true,
            "result": [[
                "update_id": 8,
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
}

/// Counts journal writes from the engine callback without capturing a mutating local.
private final class JournalWrites: @unchecked Sendable {
    var value = 0
}

/// Records every URL and answers `getUpdates` from a script. Other methods succeed.
final class ScriptedTelegramTransport: TelegramTransport, @unchecked Sendable {
    var getUpdates: Result<TelegramHTTPResponse, Error>
    /// When false, `sendMessage` answers 500 so the update counts as failed.
    var acceptsMessages = true
    /// When true, every call answers 401 Unauthorized.
    var unauthorizedAll = false
    private(set) var urls: [String] = []
    private(set) var sentTexts: [String] = []

    init(getUpdates: Result<TelegramHTTPResponse, Error>) {
        self.getUpdates = getUpdates
    }

    func send(_ request: TelegramHTTPRequest) async throws -> TelegramHTTPResponse {
        urls.append(request.url)
        if unauthorizedAll {
            let body = #"{"ok":false,"error_code":401,"description":"Unauthorized"}"#
            return TelegramHTTPResponse(status: 401, body: body)
        }
        if request.url.contains("/getUpdates") {
            return try getUpdates.get()
        }
        if request.url.contains("/sendMessage") {
            sentTexts.append(request.body ?? "")
            if !acceptsMessages { return TelegramHTTPResponse(status: 500, body: #"{"ok":false}"#) }
        }
        return TelegramHTTPResponse(status: 200, body: #"{"ok":true,"result":true}"#)
    }

    func download(token: String, fileId: String) async throws -> Data {
        Data()
    }

    func setProfilePhoto(token: String, jpeg: Data) async -> Bool {
        true
    }
}

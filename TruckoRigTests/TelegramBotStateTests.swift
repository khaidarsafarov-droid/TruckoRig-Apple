import XCTest
@testable import TruckoRig

/// App-target checks: a 401 from Telegram marks the key rejected, and the last load survives a restart.
@MainActor
final class TelegramBotStateTests: XCTestCase {

    private var suiteNames: [String] = []
    private var scopes: [AccountScope] = []

    override func tearDown() {
        for name in suiteNames {
            UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
        }
        suiteNames = []
        for scope in scopes {
            try? TelegramTokenStore(account: scope.storeKey).delete()
        }
        scopes = []
        super.tearDown()
    }

    private func defaults() throws -> UserDefaults {
        let name = "telegram-state-\(UUID().uuidString)"
        suiteNames.append(name)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private let loadText = """
    Trip ID: T-116KYL6KW
    Total Rate: 2500.00
    Total Loaded Miles: 850 mi
    Pu-address: SWF2, Garner, NC
    Del-address: TOL3, Perrysburg, OH
    """

    private func updatesJSON(chat: Int, text: String, updateId: Int = 8, edited: Bool = false) throws -> String {
        let message: [String: Any] = [
            "message_id": 3,
            "date": 1_700_000_000,
            "text": text,
            "chat": ["id": chat, "type": "private"],
        ]
        let payload: [String: Any] = [
            "ok": true,
            "result": [["update_id": updateId, edited ? "edited_message" : "message": message]],
        ]
        let json = try JSONSerialization.data(withJSONObject: payload)
        return String(decoding: json, as: UTF8.self)
    }

    // MARK: - 401

    func testUnauthorizedGetUpdatesStopsThePoll() async throws {
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 401, body: #"{"ok":false,"error_code":401}"#))
        )
        let defaults = try defaults()
        let engine = TelegramEngine(
            database: try AppDatabase.ephemeral(),
            settings: AppSettings(defaults: defaults, widgetDefaults: defaults),
            prefs: TelegramPrefs(defaults: defaults),
            session: transport
        )
        let outcome = await engine.runOnce(token: "123:abc")
        XCTAssertTrue(outcome.failed)
        XCTAssertTrue(outcome.stop)
        XCTAssertEqual(outcome.status, 401)
    }

    func testTestTokenWith401ShowsKeyRejected() async throws {
        let scope = AccountScope.user("tg-test-\(UUID().uuidString)")
        scopes.append(scope)
        let store = TelegramTokenStore(account: scope.storeKey)
        do {
            try store.write("123456789:AAHabcdefghijklmnopqrstuvwxyz0123456789")
        } catch TelegramTokenStoreError.keychain(let status) {
            XCTFail("Keychain refused the simulator host (\(status)).")
            return
        }
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 401, body: #"{"ok":false,"error_code":401}"#))
        )
        transport.unauthorizedAll = true
        let defaults = try defaults()
        let coordinator = TelegramCoordinator(
            database: try AppDatabase.ephemeral(),
            settings: AppSettings(defaults: defaults, widgetDefaults: defaults),
            scope: scope,
            session: transport
        )
        XCTAssertFalse(coordinator.keyRejected)
        await coordinator.testToken()
        XCTAssertTrue(coordinator.keyRejected)
        XCTAssertFalse(coordinator.listening)
        XCTAssertEqual(coordinator.statusMessage, String(localized: "settings.telegram.keyRejected"))
    }

    // MARK: - Last load persistence

    func testLastLoadSurvivesARestartAndUndoUsesIt() async throws {
        let defaults = try defaults()
        let database = try AppDatabase.ephemeral()
        let settings = AppSettings(defaults: defaults, widgetDefaults: defaults)
        let transport = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 200, body: try updatesJSON(chat: 7, text: loadText)))
        )
        let prefs = TelegramPrefs(defaults: defaults)
        prefs.chatId = 7
        let engine = TelegramEngine(database: database, settings: settings, prefs: prefs, session: transport)
        _ = await engine.runOnce(token: "123:abc")
        XCTAssertEqual(prefs.lastLoadTrip, "T-116KYL6KW")
        XCTAssertNotNil(try database.load(tripId: "T-116KYL6KW"))

        // "Restart": new prefs and engine over the same stored defaults and database.
        let reopened = TelegramPrefs(defaults: defaults)
        XCTAssertEqual(reopened.lastLoadTrip, "T-116KYL6KW")
        XCTAssertEqual(reopened.lastLoadId, prefs.lastLoadId)
        let undo = ScriptedTelegramTransport(
            getUpdates: .success(
                TelegramHTTPResponse(status: 200, body: try updatesJSON(chat: 7, text: "/undo", updateId: 9))
            )
        )
        let restarted = TelegramEngine(database: database, settings: settings, prefs: reopened, session: undo)
        let outcome = await restarted.runOnce(token: "123:abc")
        XCTAssertFalse(outcome.failed)
        XCTAssertNil(try database.load(tripId: "T-116KYL6KW"))
        XCTAssertNil(reopened.lastLoadTrip)
    }

    // MARK: - edited_message

    func testEditedMessageRepliesWithHintAndDoesNotChangeTheLoad() async throws {
        let defaults = try defaults()
        let database = try AppDatabase.ephemeral()
        let settings = AppSettings(defaults: defaults, widgetDefaults: defaults)
        let save = ScriptedTelegramTransport(
            getUpdates: .success(TelegramHTTPResponse(status: 200, body: try updatesJSON(chat: 7, text: loadText)))
        )
        let prefs = TelegramPrefs(defaults: defaults)
        prefs.chatId = 7
        let saver = TelegramEngine(database: database, settings: settings, prefs: prefs, session: save)
        _ = await saver.runOnce(token: "123:abc")

        let editedText = loadText.replacingOccurrences(of: "2500.00", with: "2900.00")
        let edit = ScriptedTelegramTransport(
            getUpdates: .success(
                TelegramHTTPResponse(
                    status: 200, body: try updatesJSON(chat: 7, text: editedText, updateId: 9, edited: true)
                )
            )
        )
        let outcome = await TelegramEngine(database: database, settings: settings, prefs: prefs, session: edit)
            .runOnce(token: "123:abc")
        XCTAssertFalse(outcome.failed)
        XCTAssertEqual(prefs.offset, 10)
        let stored = try XCTUnwrap(try database.load(tripId: "T-116KYL6KW"))
        XCTAssertEqual(stored.totalRate, 2500, accuracy: 0.001)
        XCTAssertEqual(try database.loads().count, 1)
        XCTAssertEqual(edit.sentTexts.count, 1)
        let sent = edit.sentTexts[0].replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? edit.sentTexts[0]
        XCTAssertTrue(sent.contains("apply edits") || sent.contains("I don"), sent)
    }
}

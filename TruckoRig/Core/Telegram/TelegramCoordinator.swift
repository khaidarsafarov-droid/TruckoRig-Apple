import BackgroundTasks
import Foundation
import Observation

/// Starts and stops the on-device long poll. The 25-second poll runs only while the driver is in the app.
@MainActor
@Observable
final class TelegramCoordinator {
    private let database: AppDatabase
    private let settings: AppSettings
    private let prefs: TelegramPrefs
    private let tokens: TelegramTokenStore
    private let session: TelegramTransport
    private var poll: Task<Void, Never>?
    /// True only while the scene is active. Background catch-up uses a short poll instead.
    private var driverIsPresent = false

    var isPremium: () -> Bool = { false }
    var onJournalChanged: ((JournalTables) -> Void)?

    private(set) var hasToken = false
    private(set) var listening = false
    private(set) var paired = false
    private(set) var pairingCode = ""
    private(set) var username: String?
    private(set) var statusMessage: String?
    /// Telegram answered 401: the token was revoked. The poller is stopped until a new token is saved.
    private(set) var keyRejected = false
    private(set) var busy = false
    /// When the bot last got an answer from Telegram. Nil before the first check.
    private(set) var lastCheckAt: Date?

    init(
        database: AppDatabase,
        settings: AppSettings,
        scope: AccountScope = .local,
        session: TelegramTransport = TelegramSession()
    ) {
        self.database = database
        self.settings = settings
        self.session = session
        self.prefs = TelegramPrefs(scope: scope)
        self.tokens = TelegramTokenStore(account: scope.storeKey)
        UserBrokerTemplates.current = prefs.brokerTemplates
        refreshLocal()
    }

    func launch() {
        refreshLocal()
        resume()
    }

    /// Long-poll only while the driver is in the app with the bot turned on.
    func noteDriverPresence(_ present: Bool) {
        driverIsPresent = present
        if present {
            resume()
        } else {
            pause()
        }
    }

    func resume() {
        guard driverIsPresent else {
            pause()
            return
        }
        refreshLocal()
        // Android `TelegramBotForegroundService.start` returns immediately when Premium is locked.
        guard isPremium() else {
            pause()
            return
        }
        guard hasToken else {
            pause()
            return
        }
        guard poll == nil else {
            listening = true
            return
        }
        listening = true
        poll = Task { [weak self] in
            await self?.loop()
        }
    }

    func pause() {
        poll?.cancel()
        poll = nil
        listening = false
    }

    /// Pull to refresh. Returns the Android toast when a token is saved.
    func pullToRefresh() async -> String? {
        refreshLocal()
        guard isPremium() else { return nil }
        guard hasToken, let token = try? tokens.read() else { return nil }
        let engine = makeEngine()
        _ = await engine.catchUp(token: token)
        resume()
        return String(localized: "journal.telegram.syncStarted")
    }

    func catchUpInBackground() async -> Bool {
        refreshLocal()
        guard isPremium() else { return false }
        guard let token = try? tokens.read(), !token.isEmpty else { return false }
        let engine = makeEngine()
        let outcome = await engine.catchUp(token: token)
        return !outcome.stop
    }

    func saveToken(_ raw: String) async -> String? {
        let token = TelegramTokenRules.normalized(raw)
        if token.isEmpty { return String(localized: "settings.telegram.missing") }
        if !TelegramTokenRules.isPlausible(token) { return String(localized: "settings.telegram.invalid") }
        busy = true
        defer { busy = false }
        let health = await health(token)
        if health.unauthorized || !health.ok {
            return health.unauthorized ? String(localized: "settings.telegram.invalid") : (health.error ?? String(localized: "settings.telegram.invalid"))
        }
        do {
            try tokens.write(token)
        } catch {
            return String(localized: "settings.telegram.secure")
        }
        hasToken = true
        username = health.username
        let engine = makeEngine()
        await engine.applyBranding(token: token, forceName: true)
        statusMessage = String(localized: "settings.telegram.saved")
        keyRejected = false
        resume()
        return nil
    }

    func testToken() async {
        guard let token = try? tokens.read() else {
            hasToken = false
            statusMessage = String(localized: "settings.telegram.missing")
            return
        }
        busy = true
        defer { busy = false }
        statusMessage = String(localized: "settings.telegram.checking")
        let health = await health(token)
        if health.ok {
            keyRejected = false
            username = health.username
            statusMessage = String(localized: "settings.telegram.ok \(health.username ?? "")")
            resume()
        } else if health.unauthorized {
            keyRejected = true
            statusMessage = String(localized: "settings.telegram.keyRejected")
            pause()
        } else {
            statusMessage = health.error ?? String(localized: "settings.telegram.invalid")
        }
    }

    /// Delete all data: stop polling, forget the pairing and remove the bot token from the Keychain.
    func forgetEverything() {
        pause()
        prefs.clearPairing()
        try? tokens.delete()
        refreshLocal()
    }

    func unpair() {
        prefs.clearPairing()
        refreshLocal()
        statusMessage = String(localized: "settings.telegram.unpaired")
    }

    func refreshUsername() async {
        guard username == nil || username?.isEmpty == true, let token = try? tokens.read() else { return }
        let health = await health(token)
        if health.ok { username = health.username }
    }

    func openBotURL() -> URL? {
        guard let username, !username.isEmpty else { return nil }
        let code = prefs.ensurePairingCode()
        pairingCode = code
        prefs.notePairingOpened()
        return URL(string: "https://t.me/\(username)?start=\(code)")
    }

    func ensureCode() -> String {
        let code = prefs.ensurePairingCode()
        pairingCode = code
        return code
    }

    private func loop() async {
        guard let token = try? tokens.read() else {
            listening = false
            poll = nil
            return
        }
        let engine = makeEngine()
        await engine.applyBranding(token: token, forceName: false)
        var attempt = 0
        while !Task.isCancelled {
            let outcome = await engine.runOnce(token: token)
            if outcome.stop {
                if outcome.status == 401 {
                    keyRejected = true
                    statusMessage = String(localized: "settings.telegram.keyRejected")
                } else {
                    statusMessage = String(localized: "settings.telegram.invalid")
                }
                break
            }
            if outcome.failed {
                // A 429 names its own pause (`retry_after`); otherwise back off.
                let delay = outcome.status == 429 && outcome.delaySeconds > 0
                    ? outcome.delaySeconds * 1_000
                    : TelegramSyncRules.backoffDelayMs(attemptIndex: attempt)
                attempt += 1
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000)
            } else {
                attempt = 0
                if outcome.delaySeconds > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(outcome.delaySeconds) * 1_000_000_000)
                } else {
                    await Task.yield()
                }
            }
        }
        listening = false
        poll = nil
    }

    private func health(_ token: String) async -> TelegramHealth {
        guard let response = try? await session.send(TelegramBotAPI.getMe(token)) else {
            return TelegramHealth(ok: false, username: nil, unauthorized: false, error: TelegramRedactor.redact("Network error"))
        }
        return TelegramHealth.parse(status: response.status, body: response.body)
    }

    private func makeEngine() -> TelegramEngine {
        let engine = TelegramEngine(database: database, settings: settings, prefs: prefs, session: session)
        engine.onJournalChanged = { [weak self] tables in self?.onJournalChanged?(tables) }
        engine.onStateChanged = { [weak self] in self?.refreshLocal() }
        return engine
    }

    func refresh() { refreshLocal() }

    func noteScheduleFailure(_ message: String) {
        statusMessage = message
    }

    private func refreshLocal() {
        let tokens = tokens
        Task { @MainActor [weak self] in
            let hasToken = await Task.detached(priority: .userInitiated) {
                (try? tokens.read()) != nil
            }.value
            guard let self else { return }
            self.hasToken = hasToken
            self.paired = self.prefs.chatId != nil
            self.pairingCode = self.paired ? "" : self.prefs.ensurePairingCode()
            self.listening = self.poll != nil
            self.lastCheckAt = self.prefs.lastCheckAt
        }
    }
}

enum TelegramBackgroundRegistrar {
    static let identifier = "com.truckorig.telegram-sync"
    private static var registered = false

    static func register() {
        guard !registered else { return }
        registered = true
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let task = task as? BGProcessingTask else { return }
            let once = BackgroundTaskOnce()
            let work = Task { @MainActor in
                let ok = await TelegramRuntime.catchUp()
                once.complete(task, success: ok)
                submit()
            }
            task.expirationHandler = {
                work.cancel()
                once.complete(task, success: false)
            }
        }
    }

    static func submit() {
        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresNetworkConnectivity = true
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            AppLog.persistence.error(
                "Could not schedule Telegram sync: \(error.localizedDescription, privacy: .public)"
            )
            Task { @MainActor in
                TelegramRuntime.coordinator?.noteScheduleFailure(String(localized: "settings.telegram.scheduleFailed"))
            }
        }
    }
}

enum TelegramRuntime {
    @MainActor static weak var coordinator: TelegramCoordinator?

    @MainActor
    static func catchUp() async -> Bool {
        if let coordinator { return await coordinator.catchUpInBackground() }
        return false
    }
}

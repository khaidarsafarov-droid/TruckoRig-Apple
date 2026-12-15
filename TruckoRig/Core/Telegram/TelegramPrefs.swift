import Foundation

struct TelegramReceiptDraft: Codable, Equatable {
    var kind: String
    var amount: Double?
    var text: String
    var awaitingTyped: Bool
    var date: Int64?
    var gallons: Double?
    var pricePerGallon: Double?
    var location: String?
    var driverName: String?
    var weekHint: String?
    var fileName: String?
}

/// What a receipt-draft lookup found for one chat. A missing row is not an expired one:
/// saying so is what repeated «Черновик чека истёк» after a load was confirmed.
enum TelegramReceiptLookup: Equatable {
    case ready(TelegramReceiptDraft)
    /// The saved draft was older than 30 minutes. The row is already removed.
    case expired(savedAtMillis: Int64)
    /// Nothing is waiting: never saved, already confirmed, or already reported expired.
    case missing
}

struct TelegramTeachDraft: Codable, Equatable {
    var phase: String
    var body: String
    var tripLabel: String
}

struct TelegramStash: Codable, Equatable {
    var updateId: Int64
    var chatId: String
    var text: String
    var date: Int64?
}

/// Everything except the bot token. The token stays in the Keychain.
final class TelegramPrefs {
    /// Android `TelegramReceiptConfirmStore.TTL_MS`: a receipt draft older than this is expired.
    static let receiptTTLMillis: Int64 = 30 * 60 * 1000
    /// Android `TelegramHandledUpdateLedger` keeps the last `Byte.MAX_VALUE` update ids.
    static let handledUpdateLimit = 127

    private let defaults: UserDefaults
    private let prefix: String
    private let stateLock = NSLock()

    init(scope: AccountScope = .local, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.prefix = "truckorig.\(scope.storeKey).telegram."
    }

    var chatId: Int64? {
        get {
            let value = defaults.object(forKey: key("chat")) as? NSNumber
            return value?.int64Value
        }
        set {
            if let newValue { defaults.set(NSNumber(value: newValue), forKey: key("chat")) }
            else { defaults.removeObject(forKey: key("chat")) }
        }
    }

    var pairingCode: String {
        get { defaults.string(forKey: key("pair")) ?? "" }
        set { defaults.set(newValue, forKey: key("pair")) }
    }

    /// When the driver last tapped “Open the bot”. A bare `/start` pairs only inside `pairingWindow`.
    var pairingOpenedAt: Date? {
        get {
            let millis = storedMillis(key("pair-opened"))
            guard millis > 0 else { return nil }
            return Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
        }
        set {
            if let newValue {
                let millis = Int64(newValue.timeIntervalSince1970 * 1000)
                defaults.set(NSNumber(value: millis), forKey: key("pair-opened"))
            } else {
                defaults.removeObject(forKey: key("pair-opened"))
            }
        }
    }

    static let pairingWindow: TimeInterval = 10 * 60

    func pairingWindowOpen(now: Date = Date()) -> Bool {
        guard let opened = pairingOpenedAt else { return false }
        return now.timeIntervalSince(opened) >= 0 && now.timeIntervalSince(opened) < Self.pairingWindow
    }

    func notePairingOpened(now: Date = Date()) {
        pairingOpenedAt = now
    }

    var offset: Int64 {
        get { (defaults.object(forKey: key("offset")) as? NSNumber)?.int64Value ?? 0 }
        set { defaults.set(NSNumber(value: newValue), forKey: key("offset")) }
    }

    var hinted: Set<String> {
        get { Set(defaults.stringArray(forKey: key("hinted")) ?? []) }
        set { defaults.set(Array(newValue), forKey: key("hinted")) }
    }

    var importing: Set<String> {
        get { Set(defaults.stringArray(forKey: key("importing")) ?? []) }
        set { defaults.set(Array(newValue), forKey: key("importing")) }
    }

    var nameStamp: String {
        get { defaults.string(forKey: key("nameStamp")) ?? "" }
        set { defaults.set(newValue, forKey: key("nameStamp")) }
    }

    var photoStamp: String {
        get { defaults.string(forKey: key("photoStamp")) ?? "" }
        set { defaults.set(newValue, forKey: key("photoStamp")) }
    }

    var lastLoadId: String? {
        get { defaults.string(forKey: key("lastLoad")) }
        set {
            if let newValue { defaults.set(newValue, forKey: key("lastLoad")) }
            else { defaults.removeObject(forKey: key("lastLoad")) }
        }
    }

    var lastLoadTrip: String? {
        get { defaults.string(forKey: key("lastTrip")) }
        set {
            if let newValue { defaults.set(newValue, forKey: key("lastTrip")) }
            else { defaults.removeObject(forKey: key("lastTrip")) }
        }
    }

    func restoreFlag(_ chatId: String) -> Bool { defaults.bool(forKey: key("restore.\(chatId)")) }

    func setRestore(_ chatId: String, active: Bool, now: Date = Date()) {
        if active {
            defaults.set(true, forKey: key("restore.\(chatId)"))
            defaults.set(now.timeIntervalSince1970, forKey: key("restoreAt.\(chatId)"))
        } else {
            defaults.removeObject(forKey: key("restore.\(chatId)"))
            defaults.removeObject(forKey: key("restoreAt.\(chatId)"))
        }
    }

    func touchRestore(_ chatId: String, now: Date = Date()) {
        defaults.set(now.timeIntervalSince1970, forKey: key("restoreAt.\(chatId)"))
    }

    func restoreIsActive(_ chatId: String, now: Date = Date()) -> Bool {
        let flagged = restoreFlag(chatId)
        let last = defaults.double(forKey: key("restoreAt.\(chatId)"))
        let lastMs = Int64(last * 1000)
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        let active = TelegramSyncRules.restoreIsActive(lastActivityMs: lastMs, nowMs: nowMs, flagged: flagged)
        if flagged && !active { setRestore(chatId, active: false, now: now) }
        return active
    }

    /// The stored row, including one that has aged out. Routing uses this so a late tap still
    /// reaches the handler; only `lookupReceipt` decides expired versus missing.
    func receipt(_ chatId: String) -> TelegramReceiptDraft? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return decode(receiptKey(chatId))
    }

    func setReceipt(_ chatId: String, _ draft: TelegramReceiptDraft?, now: Date = Date()) {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard let draft else {
            clearReceiptUnlocked(chatId)
            return
        }
        encode(receiptKey(chatId), draft)
        defaults.set(NSNumber(value: Self.millis(now)), forKey: receiptTimeKey(chatId))
        defaults.removeObject(forKey: expiredNoticeKey(chatId))
    }

    /// Distinguishes a draft that aged out from one that is simply gone.
    func lookupReceipt(_ chatId: String, now: Date = Date()) -> TelegramReceiptLookup {
        stateLock.lock()
        defer { stateLock.unlock() }
        let savedAt = storedMillis(receiptTimeKey(chatId))
        let draft: TelegramReceiptDraft? = decode(receiptKey(chatId))
        let agedOut = savedAt != 0 && Self.millis(now) - savedAt > Self.receiptTTLMillis
        if agedOut {
            clearReceiptUnlocked(chatId)
            return .expired(savedAtMillis: savedAt)
        }
        if let draft { return .ready(draft) }
        return .missing
    }

    /// True the first time this chat's expired draft (identified by `savedAtMillis`) should be announced.
    func claimExpiredReceiptNotice(chatId: String, savedAtMillis: Int64) -> Bool {
        if savedAtMillis <= 0 { return false }
        stateLock.lock()
        defer { stateLock.unlock() }
        let name = expiredNoticeKey(chatId)
        let already = storedMillis(name) == savedAtMillis
        if !already { defaults.set(NSNumber(value: savedAtMillis), forKey: name) }
        return !already
    }

    /// Moves the draft's clock back past the TTL. Tests use this instead of waiting 30 minutes.
    func expireReceiptDraft(_ chatId: String, now: Date = Date()) {
        stateLock.lock()
        defer { stateLock.unlock() }
        let savedAt = storedMillis(receiptTimeKey(chatId))
        let basis = savedAt > 0 ? savedAt : Self.millis(now)
        let expiredAt = basis - (Self.receiptTTLMillis * 2)
        defaults.set(NSNumber(value: expiredAt), forKey: receiptTimeKey(chatId))
    }

    /// Update ids that already produced their reply. A later sync pass that receives the same
    /// getUpdates row (offset not confirmed yet, or two pollers) must not handle it again.
    func isUpdateHandled(_ updateId: Int64) -> Bool {
        if updateId <= 0 { return false }
        stateLock.lock()
        defer { stateLock.unlock() }
        return handledUpdateIds().contains(updateId)
    }

    func markUpdateHandled(_ updateId: Int64) {
        if updateId <= 0 { return }
        stateLock.lock()
        defer { stateLock.unlock() }
        var ids = handledUpdateIds()
        if ids.contains(updateId) { return }
        ids.append(updateId)
        if ids.count > Self.handledUpdateLimit {
            ids = Array(ids.suffix(Self.handledUpdateLimit))
        }
        defaults.set(ids.map(String.init).joined(separator: ","), forKey: key("handled-updates"))
    }

    func partialLoad(_ chatId: String) -> TelegramPartialDraft? { decode(key("partial-load.\(chatId)")) }
    func setPartialLoad(_ chatId: String, _ draft: TelegramPartialDraft?) {
        encode(key("partial-load.\(chatId)"), draft)
    }

    /// A doubtful load waiting for «Да» / «Править».
    func loadReview(_ chatId: String) -> TelegramLoadReviewDraft? { decode(key("load-review.\(chatId)")) }
    func setLoadReview(_ chatId: String, _ draft: TelegramLoadReviewDraft?) {
        encode(key("load-review.\(chatId)"), draft)
    }

    func replace(_ chatId: String) -> TelegramReplaceDraft? { decode(key("replace.\(chatId)")) }
    func setReplace(_ chatId: String, _ draft: TelegramReplaceDraft?) { encode(key("replace.\(chatId)"), draft) }

    func teach(_ chatId: String) -> TelegramTeachDraft? { decode(key("teach.\(chatId)")) }
    func setTeach(_ chatId: String, _ draft: TelegramTeachDraft?) { encode(key("teach.\(chatId)"), draft) }

    /// Labels remembered by /teach, newest first, at most 20.
    var brokerTemplates: [TaughtBrokerTemplate] {
        get {
            guard let data = defaults.data(forKey: key("brokers")) else { return [] }
            return (try? JSONDecoder().decode([TaughtBrokerTemplate].self, from: data)) ?? []
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: key("brokers"))
        }
    }

    func stash() -> [TelegramStash] { decode(key("stash")) ?? [] }
    /// Messages held until the chat is paired. Only the newest `stashLimit` are kept, so an unpaired
    /// bot cannot grow this without bound.
    func setStash(_ rows: [TelegramStash]) { encode(key("stash"), Array(rows.suffix(Self.stashLimit))) }

    static let stashLimit = 50

    func poison(_ updateId: Int64) -> Int { defaults.integer(forKey: key("poison.\(updateId)")) }
    func setPoison(_ updateId: Int64, _ count: Int) {
        if count <= 0 { defaults.removeObject(forKey: key("poison.\(updateId)")) }
        else { defaults.set(count, forKey: key("poison.\(updateId)")) }
    }

    func ensurePairingCode() -> String {
        if !pairingCode.isEmpty { return pairingCode }
        var bytes = [UInt8](repeating: 0, count: TelegramPairingCode.length)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess { bytes = (0..<TelegramPairingCode.length).map { _ in UInt8.random(in: 0...255) } }
        let code = TelegramPairingCode.make(bytes: bytes)
        pairingCode = code
        return code
    }

    func clearPairing() {
        chatId = nil
        pairingCode = ""
        hinted = []
    }

    private func key(_ name: String) -> String { prefix + name }

    private func receiptKey(_ chatId: String) -> String { key("pending-receipt.\(chatId)") }
    private func receiptTimeKey(_ chatId: String) -> String { key("pending-receipt-at.\(chatId)") }
    private func expiredNoticeKey(_ chatId: String) -> String { key("expired-notice.\(chatId)") }

    private func clearReceiptUnlocked(_ chatId: String) {
        defaults.removeObject(forKey: receiptKey(chatId))
        defaults.removeObject(forKey: receiptTimeKey(chatId))
    }

    private func storedMillis(_ name: String) -> Int64 {
        (defaults.object(forKey: name) as? NSNumber)?.int64Value ?? 0
    }

    private func handledUpdateIds() -> [Int64] {
        let raw = defaults.string(forKey: key("handled-updates")) ?? ""
        if raw.isEmpty { return [] }
        return raw.split(separator: ",").compactMap { Int64($0) }
    }

    private static func millis(_ date: Date) -> Int64 {
        Int64(date.timeIntervalSince1970 * 1000)
    }

    private func decode<T: Decodable>(_ name: String) -> T? {
        guard let data = defaults.data(forKey: name) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func encode<T: Encodable>(_ name: String, _ value: T?) {
        guard let value else {
            defaults.removeObject(forKey: name)
            return
        }
        defaults.set(try? JSONEncoder().encode(value), forKey: name)
    }
}

extension TelegramPrefs {
    /// When getUpdates last answered OK. Nil before the first successful check.
    var lastCheckAt: Date? {
        get {
            let value = defaults.double(forKey: key("lastCheck"))
            return value > 0 ? Date(timeIntervalSince1970: value) : nil
        }
        set { defaults.set(newValue?.timeIntervalSince1970 ?? 0, forKey: key("lastCheck")) }
    }
}

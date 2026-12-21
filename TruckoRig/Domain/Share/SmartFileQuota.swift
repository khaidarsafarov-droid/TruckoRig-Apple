import Foundation

/// Free plan: three smart Auto-fills per calendar month. Preview and Back stay free.
public enum SmartFileQuota {
    public static let freeMonthlyLimit = 3
    public static let premiumActiveKey = "smartImport.premiumActive"
    public static let pendingResumeKey = "smartImport.resumeAfterPremium"

    public static func monthKey(for date: Date = Date(), calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        let year = parts.year ?? 1970
        let month = parts.month ?? 1
        return String(format: "smartImport.quota.%04d-%02d", year, month)
    }

    public static func used(
        defaults: UserDefaults,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        max(0, defaults.integer(forKey: monthKey(for: now, calendar: calendar)))
    }

    public static func remaining(
        defaults: UserDefaults,
        premiumActive: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        if premiumActive { return Int.max }
        return max(0, freeMonthlyLimit - used(defaults: defaults, now: now, calendar: calendar))
    }

    public static func canAutoFill(
        defaults: UserDefaults,
        premiumActive: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        remaining(defaults: defaults, premiumActive: premiumActive, now: now, calendar: calendar) > 0
    }

    /// Call only when the driver taps Auto-fill and the fill is allowed.
    @discardableResult
    public static func consume(
        defaults: UserDefaults,
        premiumActive: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard canAutoFill(
            defaults: defaults,
            premiumActive: premiumActive,
            now: now,
            calendar: calendar
        ) else {
            return false
        }
        if premiumActive { return true }
        let key = monthKey(for: now, calendar: calendar)
        defaults.set(used(defaults: defaults, now: now, calendar: calendar) + 1, forKey: key)
        return true
    }

    public static func publishPremium(_ active: Bool, defaults: UserDefaults) {
        defaults.set(active, forKey: premiumActiveKey)
    }

    public static func premiumActive(defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: premiumActiveKey)
    }

    public static func appGroupDefaults() -> UserDefaults? {
        UserDefaults(suiteName: ShareImportLocation.appGroupIdentifier)
    }
}

/// Staged file kept for 24 hours when Auto-fill hits the paywall.
public struct SmartFilePending: Codable, Equatable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var fileName: String
    public var storedFileName: String
    public var text: String
    public var format: InboundFileFormat
    public var contentHash: String
    public var suggested: InboundFileKind?
    public var confidence: SmartFileConfidence
    public var awaitingPremium: Bool

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        fileName: String,
        storedFileName: String,
        text: String,
        format: InboundFileFormat,
        contentHash: String,
        suggested: InboundFileKind?,
        confidence: SmartFileConfidence,
        awaitingPremium: Bool = false
    ) {
        self.id = id
        self.createdAt = createdAt
        self.fileName = fileName
        self.storedFileName = storedFileName
        self.text = text
        self.format = format
        self.contentHash = contentHash
        self.suggested = suggested
        self.confidence = confidence
        self.awaitingPremium = awaitingPremium
    }
}

/// App Group folder for preview copies. Linux tests pass a temporary directory.
public struct SmartFilePendingStore: Equatable, Sendable {
    public static let ttl: TimeInterval = 24 * 60 * 60
    public static let folderName = "SmartImport"

    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public var filesDirectory: URL {
        root.appendingPathComponent("files", isDirectory: true)
    }

    public var recordURL: URL {
        root.appendingPathComponent("pending.json")
    }

    public func save(_ pending: SmartFilePending, bytes: Data) throws {
        try FileManager.default.createDirectory(at: filesDirectory, withIntermediateDirectories: true)
        let fileURL = filesDirectory.appendingPathComponent(pending.storedFileName)
        try bytes.write(to: fileURL, options: .atomic)
        let data = try JSONEncoder.smartImport.encode(pending)
        try data.write(to: recordURL, options: .atomic)
    }

    public func load(now: Date = Date()) -> SmartFilePending? {
        sweep(now: now)
        guard let data = try? Data(contentsOf: recordURL) else { return nil }
        return try? JSONDecoder.smartImport.decode(SmartFilePending.self, from: data)
    }

    public func fileData(for pending: SmartFilePending) -> Data? {
        let url = filesDirectory.appendingPathComponent(pending.storedFileName)
        return try? Data(contentsOf: url)
    }

    public func fileURL(for pending: SmartFilePending) -> URL {
        filesDirectory.appendingPathComponent(pending.storedFileName)
    }

    public func markAwaitingPremium(_ pending: SmartFilePending) throws {
        var next = pending
        next.awaitingPremium = true
        let bytes = fileData(for: pending) ?? Data()
        try save(next, bytes: bytes)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: root)
    }

    public func sweep(now: Date = Date()) {
        guard let data = try? Data(contentsOf: recordURL),
              let pending = try? JSONDecoder.smartImport.decode(SmartFilePending.self, from: data)
        else {
            return
        }
        if now.timeIntervalSince(pending.createdAt) > Self.ttl {
            clear()
        }
    }
}

private extension JSONEncoder {
    static let smartImport: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
}

private extension JSONDecoder {
    static let smartImport: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

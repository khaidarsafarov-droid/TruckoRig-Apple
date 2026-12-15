import Foundation

/// A load with a Trip ID already in the journal, waiting for Replace / Keep old.
public struct TelegramReplaceDraft: Codable, Equatable, Sendable {
    public var tripId: String
    public var raw: String
    public var date: Int64?
    public var fileName: String?
    public var savedAt: Date

    public init(tripId: String, raw: String, date: Int64?, fileName: String?, savedAt: Date = Date()) {
        self.tripId = tripId
        self.raw = raw
        self.date = date
        self.fileName = fileName
        self.savedAt = savedAt
    }
}

/// Replace / Keep old buttons for a repeated Trip ID with different fields.
public enum TelegramReplaceConfirm {
    /// The `rc:` prefix routes the tap through the existing receipt callback path.
    public static let replace = "rc:rp:yes"
    public static let keep = "rc:rp:keep"
    public static let lifetime: TimeInterval = 30 * 60

    public static func isCallback(_ data: String) -> Bool { data == replace || data == keep }

    public static func isExpired(_ draft: TelegramReplaceDraft, now: Date = Date()) -> Bool {
        now.timeIntervalSince(draft.savedAt) > lifetime
    }

    public struct LoadSnapshot: Equatable, Sendable {
        public var totalRate: Double
        public var totalMiles: Double
        public var pointA: String?
        public var pointB: String?

        public init(totalRate: Double, totalMiles: Double, pointA: String?, pointB: String?) {
            self.totalRate = totalRate
            self.totalMiles = totalMiles
            self.pointA = pointA
            self.pointB = pointB
        }
    }

    /// True when the new reading differs from the saved load in rate, miles, pickup or delivery.
    public static func differs(existing: LoadSnapshot, incoming: ParsedLoad) -> Bool {
        if abs(existing.totalRate - incoming.totalRate) > 0.005 { return true }
        if abs(existing.totalMiles - incoming.totalMiles) > 0.05 { return true }
        if !sameText(existing.pointA, incoming.pointA) { return true }
        if !sameText(existing.pointB, incoming.pointB) { return true }
        return false
    }

    private static func sameText(_ a: String?, _ b: String?) -> Bool {
        (a ?? "").trimmingCharacters(in: .whitespaces).lowercased()
            == (b ?? "").trimmingCharacters(in: .whitespaces).lowercased()
    }

    public static func keyboard(_ language: TelegramLanguage) -> String {
        let yes = button(TelegramCopy.text("sync_replace_btn_replace", language), replace)
        let keep = button(TelegramCopy.text("sync_replace_btn_keep", language), keep)
        return #"{"inline_keyboard":[[\#(yes),\#(keep)]]}"#
    }

    private static func button(_ text: String, _ data: String) -> String {
        #"{"text":\#(TelegramJSON.string(text)),"callback_data":\#(TelegramJSON.string(data))}"#
    }
}

import Foundation

/// A load the bot read only partly, kept per chat until the driver's short replies fill the rest.
public struct TelegramPartialDraft: Codable, Equatable, Sendable {
    public var tripId: String
    public var rate: Double
    public var miles: Double
    public var pointA: String
    public var pointB: String
    public var date: Date?
    public var raw: String

    public init(fields: LoadFields, raw: String) {
        tripId = fields.tripId
        rate = fields.rate
        miles = fields.miles
        pointA = fields.pointA
        pointB = fields.pointB
        date = fields.date
        self.raw = raw
    }

    public var fields: LoadFields {
        LoadFields(tripId: tripId, rate: rate, miles: miles, pointA: pointA, pointB: pointB, date: date)
    }

    public var load: ParsedLoad { fields.parsedLoad(raw: raw) }

    /// Keys (see `TelegramIngest.fieldLabel`) still needed before the load can be saved, in asking order.
    public var missingKeys: [String] {
        var keys: [String] = []
        if !TripID.isValid(tripId) { keys.append("trip") }
        if rate <= 0 { keys.append("rate") }
        if pointA.isEmpty { keys.append("pickup") }
        if pointB.isEmpty { keys.append("delivery") }
        return keys
    }
}

/// Fills the next missing field of a partial load from a short chat reply, like Android `IncompleteLoadFill`.
/// A long paste or a command is a new message, not an answer, and returns `nil`.
public enum IncompleteLoadFill {
    private static let maxReplyCharacters = 180

    public static func apply(_ draft: TelegramPartialDraft, reply: String) -> TelegramPartialDraft? {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        let lineCount = text.split(whereSeparator: \.isNewline).count
        guard !text.isEmpty, text.count <= maxReplyCharacters, lineCount <= 3, !text.hasPrefix("/"),
              let next = draft.missingKeys.first else { return nil }
        var filled = draft
        switch next {
        case "trip":
            guard !text.contains(" "), text.count <= 24 else { return nil }
            filled.tripId = TripID.normalize(text)
        case "rate":
            let amount = NumberParsing.parseMoney(text.filter { $0.isNumber || $0 == "." || $0 == "," })
            guard amount > 0 else { return nil }
            filled.rate = amount
        case "pickup":
            filled.pointA = text
        default:
            filled.pointB = text
        }
        return filled
    }
}

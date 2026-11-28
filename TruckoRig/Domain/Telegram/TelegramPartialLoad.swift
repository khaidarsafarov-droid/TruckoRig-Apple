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
    /// How many short replies in a row did not fit the asked field. `nil` in drafts saved by older builds.
    public var invalidReplies: Int?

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
    /// A one-line reply this short that does not fit the field is a typo, not a new message.
    private static let maxTypoCharacters = 40
    /// After this many typos in a row the draft is dropped and the text is read as a new message.
    public static let maxInvalidReplies = 2

    public enum Outcome: Equatable, Sendable {
        /// The reply filled the next field.
        case filled(TelegramPartialDraft)
        /// A short reply that does not fit the asked field. Keep the draft and ask again.
        case invalid(field: String)
        /// A command, a long paste, or nothing left to ask: not an answer to this draft.
        case notAnswer
    }

    public static func apply(_ draft: TelegramPartialDraft, reply: String) -> TelegramPartialDraft? {
        if case .filled(let filled) = classify(draft, reply: reply) { return filled }
        return nil
    }

    public static func classify(_ draft: TelegramPartialDraft, reply: String) -> Outcome {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        let lineCount = text.split(whereSeparator: \.isNewline).count
        guard !text.isEmpty, text.count <= maxReplyCharacters, lineCount <= 3, !text.hasPrefix("/"),
              let next = draft.missingKeys.first else { return .notAnswer }
        let typoSized = lineCount == 1 && text.count <= maxTypoCharacters
        var filled = draft
        switch next {
        case "trip":
            guard !text.contains(" "), text.count <= 24 else {
                return typoSized ? .invalid(field: next) : .notAnswer
            }
            filled.tripId = TripID.normalize(text)
        case "rate":
            let amount = NumberParsing.parseMoney(text.filter { $0.isNumber || $0 == "." || $0 == "," })
            guard amount > 0 else { return typoSized ? .invalid(field: next) : .notAnswer }
            filled.rate = amount
        case "pickup":
            filled.pointA = text
        default:
            filled.pointB = text
        }
        filled.invalidReplies = nil
        return .filled(filled)
    }
}

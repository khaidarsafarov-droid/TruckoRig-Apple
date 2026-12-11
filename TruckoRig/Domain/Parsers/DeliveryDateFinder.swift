import Foundation

/// The date of the LAST delivery stop (`Delivery window: 2026-12-15`, `Consignee … Date: 12/15/2026`,
/// `DEL 12/15`, `2) Dallas, TX Dec 15 07:30`). Section 0: a load counts on its delivery date, so this beats
/// the pickup date whenever the text has it. Port of Android `DeliveryDateFinder`.
enum DeliveryDateFinder {
    private static let windowLines = 4
    private static let anchor = Rx(
        "\\b(?:deliver(?:y|ies|ed)?|consignee|receiver|drop\\s*-?\\s*off|final\\s+stop|stop\\s*#?\\s*[2-9])\\b"
            + "|^\\s*(?:[2-9]\\)|DEL\\s+\\d)"
    )
    private static let pickupAnchor = Rx(
        "\\b(?:pick\\s*-?\\s*up|shipper|origin|stop\\s*#?\\s*1)\\b|^\\s*(?:1\\)|PU\\s+\\d)"
    )
    private static let instructions = Rx("\\b(?:instructions?|requirements?|policy|appointment\\s+required)\\b")

    static func find(_ text: String, today: ParserDay) -> ParserDay? {
        let lines = text.components(separatedBy: "\n")
        var last: ParserDay?
        for (index, line) in lines.enumerated() {
            guard let hit = anchor.firstMatch(in: line) else { continue }
            let onLine = dateOn(String(line[hit.range.lowerBound...]), today: today, doc: text)
            if instructions.containsMatch(in: line), dateOn(line, today: today, doc: text) == nil { continue }
            if let onLine {
                last = onLine
                continue
            }
            for next in lines[(index + 1)..<min(lines.count, index + 1 + windowLines)] {
                if pickupAnchor.containsMatch(in: next) && !anchor.containsMatch(in: next) { break }
                if let day = dateOn(next, today: today, doc: text) {
                    last = day
                    break
                }
            }
        }
        return last
    }

    private static func dateOn(_ line: String, today: ParserDay, doc: String) -> ParserDay? {
        MultilingualDate.extract(line, today: today, doc: doc, explicitOnly: true)
    }
}

/// The business date of an imported load (Section 0): the delivery date when the document has one, otherwise the
/// parsed (pickup) date with `pickupOnly` set so the review asks the driver to confirm. A delivery before pickup,
/// or more than 30 days after it, is ignored. Port of Android `LoadBusinessDate`.
public enum LoadBusinessDate {
    public struct Result: Equatable, Sendable {
        public var date: Date
        public var pickupOnly: Bool
    }

    private static let maxTransitDays = 30

    public static func resolve(
        text: String,
        draftDate: Date,
        reference: Date = Date(),
        timeZone: TimeZone = .current
    ) -> Result {
        let prepared = StyledTextNormalizer.normalize(ParserInput.prepare(text))
        let today = ParserDay(reference, timeZone: timeZone)
        let pickup = PickupDateFinder.find(prepared, today: today)
        if let delivery = DeliveryDateFinder.find(prepared, today: today),
           pickup.map({ delivery >= $0 && delivery <= $0.adding(days: maxTransitDays) }) ?? true,
           let date = delivery.date(timeZone: timeZone, hour: 12) {
            return Result(date: date, pickupOnly: false)
        }
        let draftDay = ParserDay(draftDate, timeZone: timeZone)
        return Result(date: draftDate, pickupOnly: pickup == draftDay)
    }

    /// ISO day string of the resolved date, for tests and parity vectors.
    public static func resolveISO(
        text: String,
        draftISO: String,
        reference: Date,
        timeZone: TimeZone
    ) -> (String, Bool) {
        let parts = draftISO.split(separator: "-").compactMap { Int($0) }
        let draft = (parts.count == 3 ? ParserDay(year: parts[0], month: parts[1], day: parts[2]) : nil)?
            .date(timeZone: timeZone, hour: 12) ?? reference
        let result = resolve(text: text, draftDate: draft, reference: reference, timeZone: timeZone)
        return (ParserDay(result.date, timeZone: timeZone).iso, result.pickupOnly)
    }
}

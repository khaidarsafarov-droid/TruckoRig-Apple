import Foundation

/// The date of the first pickup stop (`PICKUP … Date: 12/20/2026`, `Shipper Name: … Date: 03/27/2018`,
/// `PU 09/24/18`, `1) Phoenix, AZ Dec 23 07:30`). A rate con's header carries the issue or agreement date; the load
/// moves on the pickup date, so this one wins when the text has it. Port of Android `PickupDateFinder`.
enum PickupDateFinder {
    private static let windowLines = 4
    private static let anchor = Rx("\\b(?:pick\\s*-?\\s*up|shipper|origin|stop\\s*#?\\s*1)\\b|^\\s*(?:1\\)|PU\\s+\\d)")
    private static let stopEnd = Rx("\\b(?:delivery|deliver|consignee|drop|receiver|stop\\s*#?\\s*2)\\b|^\\s*2\\)")

    static func find(_ text: String, today: ParserDay) -> ParserDay? {
        let lines = text.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            guard let hit = anchor.firstMatch(in: line) else { continue }
            if let day = dateOn(String(line[hit.range.lowerBound...]), today: today, doc: text) { return day }
            for next in lines[(index + 1)..<min(lines.count, index + 1 + windowLines)] {
                if stopEnd.containsMatch(in: next) && !anchor.containsMatch(in: next) { break }
                if let day = dateOn(next, today: today, doc: text) { return day }
            }
        }
        return nil
    }

    private static let isoDay = Rx(#"(?<!\d)(20\d{2})-(\d{2})-(\d{2})(?!\d)"#, options: [])

    /// An ISO day (`Delivery window: 2026-12-03 06:00`) or an explicit date the multilingual reader finds.
    /// Same order as Android `PickupDateFinder.dateOn`.
    static func dateOn(_ line: String, today: ParserDay, doc: String) -> ParserDay? {
        if let match = isoDay.firstMatch(in: line),
           let year = Int(match.groupOrEmpty(1)), let month = Int(match.groupOrEmpty(2)),
           let day = Int(match.groupOrEmpty(3)),
           let parsed = ParserDay(year: year, month: month, day: day) {
            return parsed
        }
        return MultilingualDate.extract(line, today: today, doc: doc, explicitOnly: true)
    }
}

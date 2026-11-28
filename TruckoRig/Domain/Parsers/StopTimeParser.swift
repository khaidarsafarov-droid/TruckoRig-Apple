import Foundation

/// Date, clock times and their meaning (exact, window, FCFS, before, after) for one stop's text.
enum StopTimeParser {

    struct Result: Equatable {
        var date: ParserDay?
        var start: StopWindowParser.Clock?
        var end: StopWindowParser.Clock?
        var kind: TimeKind?
    }

    private static let time = "(\\d{1,2}):(\\d{2})(?:\\s*([ap])\\.?m\\b\\.?)?"
    private static let clock = Rx("(?<!\\d)\(time)")
    private static let range = Rx(
        "(?<!\\d)\(time)\\s*(?:-|–|—|\\bto\\b|\\bдо\\b|\\ba\\b|\\bhasta\\b)\\s*(?:\\d{4}-\\d{2}-\\d{2}\\s+)?\(time)"
    )
    private static let fcfs = Rx("\\bFCFS\\b")
    private static let fcfsShort = Rx(
        "\\bFCFS\\b\\s*(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm)?\\s*-\\s*(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm)?"
    )
    private static let before = Rx(
        "(?:antes\\s+de\\s+(?:las?\\s+)?|before\\s+|by\\s+|до\\s+|no\\s+later\\s+than\\s+)\(time)|\(time)\\s*gacha\\b"
    )
    private static let after = Rx(
        "(?:after\\s+|после\\s+|despu[eé]s\\s+de\\s+(?:las?\\s+)?|dan\\s+keyin\\s+)\(time)"
    )
    private static let military = Rx("\\d{1,2}[/.]\\d{1,2}(?:[/.]\\d{2,4})?\\s+(?:в\\s+)?([01]\\d|2[0-3])([0-5]\\d)\\b")
    private static let dotShort = Rx("(?<![\\d.$,])(\\d{1,2})\\.(\\d{1,2})(?![\\d:.]|\\s*(?:am|pm)\\b)")
    private static let money = Rx("\\$\\s*[\\d,.]+|[\\d,.]+\\s*\\$")
    private static let noon = 12

    static func parse(_ raw: String, referenceYear: Int) -> Result {
        let text = money.replacing(in: raw, with: " ")
        var out = Result()
        out.date = StopWindowParser.dateIn(text, year: referenceYear) ?? dotShortDate(text, year: referenceYear)
        if let short = fcfsShort.firstMatch(in: text), !text.contains(":") || range.firstMatch(in: text) == nil {
            out.start = shortClock(short, 1)
            out.end = shortClock(short, 4, startHour: out.start?.hour)
            out.kind = .fcfs
            return out
        }
        let span = range.firstMatch(in: text)
        if let span {
            out.start = clockOf(span, 1)
            out.end = clockOf(span, 4)
            out.kind = fcfs.containsMatch(in: text) ? .fcfs : .window
        } else if let hit = before.firstMatch(in: text) {
            out.end = clockOf(hit, 1) ?? clockOf(hit, 4)
            out.kind = .before
        } else if let hit = after.firstMatch(in: text) {
            out.start = clockOf(hit, 1)
            out.kind = .after
        } else if let hit = clock.firstMatch(in: text) {
            out.start = clockOf(hit, 1)
            out.kind = fcfs.containsMatch(in: text) ? .fcfs : .exact
        } else if let hit = military.firstMatch(in: text) {
            out.start = StopWindowParser.make(Int(hit.groupOrEmpty(1)), Int(hit.groupOrEmpty(2)), "")
            out.kind = .exact
        } else if fcfs.containsMatch(in: text) {
            out.kind = .fcfs
        }
        return out
    }

    private static func dotShortDate(_ text: String, year: Int) -> ParserDay? {
        guard let hit = dotShort.firstMatch(in: text) else { return nil }
        return ParserDay(year: year, month: Int(hit.groupOrEmpty(2)) ?? 0, day: Int(hit.groupOrEmpty(1)) ?? 0)
    }

    private static func clockOf(_ match: RxMatch, _ first: Int) -> StopWindowParser.Clock? {
        guard match.group(first) != nil else { return nil }
        return StopWindowParser.make(Int(match.groupOrEmpty(first)), Int(match.groupOrEmpty(first + 1)),
                                     match.groupOrEmpty(first + 2))
    }

    /// `FCFS 8-3`: hours without minutes; with no am/pm the later hour is taken as the afternoon when it is smaller.
    private static func shortClock(_ match: RxMatch, _ first: Int, startHour: Int? = nil) -> StopWindowParser.Clock? {
        guard var hour = Int(match.groupOrEmpty(first)) else { return nil }
        let minute = Int(match.groupOrEmpty(first + 1)) ?? 0
        let marker = match.groupOrEmpty(first + 2).lowercased()
        if marker == "pm" && hour < noon { hour += noon }
        if marker == "am" && hour == noon { hour = 0 }
        if marker.isEmpty, let startHour, hour <= startHour, hour < noon { hour += noon }
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return StopWindowParser.Clock(hour: hour, minute: minute)
    }
}

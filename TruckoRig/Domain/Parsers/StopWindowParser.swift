import Foundation

/// Pickup/delivery appointment windows, one per stop block, in document order. Port of Android `StopWindowParser`.
enum StopWindowParser {

    enum Role { case pickup, delivery }

    struct Clock: Equatable, Comparable {
        let hour: Int
        let minute: Int
        static func < (lhs: Clock, rhs: Clock) -> Bool { (lhs.hour, lhs.minute) < (rhs.hour, rhs.minute) }
        var text: String { String(format: "%02d:%02d", hour, minute) }
    }

    struct StopWindow: Equatable {
        let role: Role
        let date: ParserDay?
        let start: Clock?
        let end: Clock?

        /// Sortable "date + start time" key; nil when the stop has no date.
        var startKey: [Int]? {
            date.map { [$0.year, $0.month, $0.day, start?.hour ?? 0, start?.minute ?? 0] }
        }
    }

    /// Headers start a line; right-column labels far out ("      Delivery Time:") are not stop headers.
    private static let lead = "^[ \\t]{0,6}[\\p{So}\\d#.:)\\-\\s]{0,6}"
    private static let pickupHeader = Rx(
        lead + "(?:shipper|pick[\\s-]?ups?\\b|pickup|pu\\b|origin|loaded\\b|carga|recoge|загрузка|пикап|yuklash|" +
            "stop\\s*\\d+\\s*[:\\-–—]?\\s*pick)"
    )
    private static let deliveryHeader = Rx(
        lead + "(?:receiver|consignee|deliver(?:y|ies)?\\b|drop\\b|so\\s*\\d|del\\b|destination|empty\\b|descarga|" +
            "S[O0I1]\\S{0,2}\\s+\\d{1,2}/\\d{1,2}|" +
            "entrega|выгрузка|tushirish|stop\\s*\\d+\\s*[:\\-–—]?\\s*(?:drop|deliv))"
    )
    private static let monthNames = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let isoDate = Rx("\\b(\\d{4})-(\\d{2})-(\\d{2})(?!\\d)")
    private static let slashDate = Rx("\\b(\\d{1,2})/(\\d{1,2})(?:/(\\d{2}|\\d{4}))?\\b")
    private static let dotDate = Rx("\\b(\\d{1,2})\\.(\\d{1,2})\\.(\\d{4})\\b")
    private static let namedDate = Rx(
        "\\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\\.?\\s+(\\d{1,2})(?:,?\\s+(\\d{4}))?\\b"
    )

    /// Labels anywhere in a line, for one-line posts and chats ("PU Dallas 12/04 09:30 · Deliver 12/05 14:00").
    private static let inlineLabel = Rx(
        "(?<![\\p{L}])(?:(pick[\\s-]?ups?|pickup|pu|origin|загрузка|забор|пикап|carga|recoge|yuklash)|" +
            "(deliver(?:y|ies)?|drop(?:-off)?|del|destination|доставка|выгрузка|descarga|entrega|tushirish))" +
            "(?![\\p{L}])"
    )
    private static let inlineSpan = 160

    private static let time = "(\\d{1,2}):(\\d{2})(?:\\s*([ap])\\.?m\\b\\.?)?"
    private static let range = Rx(
        "(?<!\\d)\(time)\\s*(?:-|–|—|\\bto\\b|\\bдо\\b|\\ba\\b|\\bhasta\\b)\\s*(?:\\d{4}-\\d{2}-\\d{2}\\s+)?\(time)"
    )
    private static let clock = Rx("(?<!\\d)\(time)")

    /// `07/27/2022 1100`: a 24-hour time written without a colon right after a date.
    private static let military = Rx("\\d{1,2}/\\d{1,2}/\\d{2,4}\\s+([01]\\d|2[0-3])([0-5]\\d)\\b")
    private static let segmentLines = 7
    private static let century = 100
    private static let currentCentury = 2_000
    private static let monthsInYear = 12
    private static let noon = 12

    static func parse(_ text: String, referenceYear: Int) -> [StopWindow] {
        let byLine = byHeaderLines(text, referenceYear: referenceYear)
        if byLine.contains(where: { $0.role == .pickup }) && byLine.contains(where: { $0.role == .delivery }) {
            return byLine
        }
        let found = inline(text, year: referenceYear)
        return found.count > byLine.count ? found : byLine
    }

    private static func inline(_ text: String, year: Int) -> [StopWindow] {
        let labels = inlineLabel.matches(in: text)
        return labels.enumerated().compactMap { index, match in
            let limit = text.index(match.range.lowerBound, offsetBy: inlineSpan, limitedBy: text.endIndex)
                ?? text.endIndex
            let next = index + 1 < labels.count ? labels[index + 1].range.lowerBound : text.endIndex
            let role: Role = match.group(1) != nil ? .pickup : .delivery
            return windowOf(role, [String(text[match.range.lowerBound..<min(next, limit)])], year: year)
        }
    }

    private static func byHeaderLines(_ text: String, referenceYear: Int) -> [StopWindow] {
        var out: [StopWindow] = []
        let lines = text.components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            guard let role = roleOf(lines[i]) else {
                i += 1
                continue
            }
            var segment = [lines[i]]
            var j = i + 1
            while j < lines.count, segment.count < segmentLines, roleOf(lines[j]) == nil {
                segment.append(lines[j])
                j += 1
            }
            if let window = windowOf(role, segment, year: referenceYear) { out.append(window) }
            i = j
        }
        return out
    }

    private static func roleOf(_ line: String) -> Role? {
        if pickupHeader.containsMatch(in: line) { return .pickup }
        if deliveryHeader.containsMatch(in: line) { return .delivery }
        return nil
    }

    private static func windowOf(_ role: Role, _ segment: [String], year: Int) -> StopWindow? {
        let text = segment.joined(separator: "\n")
        let date = dateIn(text, year: year)
        let span = range.firstMatch(in: text)
        let start = span.flatMap { clockOf($0, 1) }
            ?? clock.firstMatch(in: text).flatMap { clockOf($0, 1) }
            ?? military.firstMatch(in: text).flatMap { make(Int($0.groupOrEmpty(1)), Int($0.groupOrEmpty(2)), "") }
        let end = span.flatMap { clockOf($0, 4) }
        return date == nil && start == nil ? nil : StopWindow(role: role, date: date, start: start, end: end)
    }

    private static func clockOf(_ match: RxMatch, _ first: Int) -> Clock? {
        make(Int(match.groupOrEmpty(first)), Int(match.groupOrEmpty(first + 1)), match.groupOrEmpty(first + 2))
    }

    private static func make(_ hour: Int?, _ minute: Int?, _ amPm: String) -> Clock? {
        guard let hour, let minute else { return nil }
        let marker = amPm.lowercased()
        let hour24: Int
        if marker == "p" && hour < noon {
            hour24 = hour + noon
        } else if marker == "a" && hour == noon {
            hour24 = 0
        } else {
            hour24 = hour
        }
        return (0...23).contains(hour24) && (0...59).contains(minute) ? Clock(hour: hour24, minute: minute) : nil
    }

    private static func dateIn(_ text: String, year: Int) -> ParserDay? {
        if let m = isoDate.firstMatch(in: text),
           let day = ParserDay(year: Int(m.groupOrEmpty(1)) ?? 0, month: Int(m.groupOrEmpty(2)) ?? 0,
                               day: Int(m.groupOrEmpty(3)) ?? 0) {
            return day
        }
        if let m = slashDate.firstMatch(in: text), let day = slashDay(m, year: year) { return day }
        if let m = dotDate.firstMatch(in: text),
           let day = ParserDay(year: Int(m.groupOrEmpty(3)) ?? 0, month: Int(m.groupOrEmpty(2)) ?? 0,
                               day: Int(m.groupOrEmpty(1)) ?? 0) {
            return day
        }
        guard let m = namedDate.firstMatch(in: text),
              let month = monthNames.firstIndex(of: m.groupOrEmpty(1).lowercased()) else { return nil }
        return ParserDay(year: Int(m.groupOrEmpty(3)) ?? year, month: month + 1, day: Int(m.groupOrEmpty(2)) ?? 0)
    }

    private static func slashDay(_ m: RxMatch, year: Int) -> ParserDay? {
        let a = Int(m.groupOrEmpty(1)) ?? 0
        let b = Int(m.groupOrEmpty(2)) ?? 0
        let fullYear = Int(m.groupOrEmpty(3)).map { $0 < century ? currentCentury + $0 : $0 } ?? year
        let (month, day) = a > monthsInYear ? (b, a) : (a, b)
        return ParserDay(year: fullYear, month: month, day: day)
    }
}

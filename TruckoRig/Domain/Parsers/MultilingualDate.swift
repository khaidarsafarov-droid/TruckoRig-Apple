import Foundation

/// Dates in dispatcher chat (EN / RU / ES / UZ): today/tomorrow words, weekday names and numeric `MM/DD`, `DD/MM`,
/// `DD.MM` dates without a year. Port of Android `MultilingualDate`.
///
/// Slash order is decided for the whole document: a second part above 12 (`11/30`) forces month-first, a first part
/// above 12 (`29/11`) forces day-first; otherwise US month-first. Dots are always day-month.
enum MultilingualDate {
    private static let staleDays = 45
    private static let letters = "(?<![\\p{L}\\p{N}])"
    private static let end = "(?![\\p{L}\\p{N}])"

    private static let relative: [(String, Int)] = [
        ("послезавтра|pasado mañana|pasado manana|indinga", 2),
        ("сегодня|today|hoy|bugun|bugün", 0),
        ("завтра|tomorrow|mañana|manana|ertaga", 1),
    ]

    private static let weekdays: [(String, Int)] = [
        ("понедельник|monday|mon|lunes|dushanba", 1),
        ("вторник|tuesday|tues?|martes|seshanba", 2),
        ("среда|среду|wednesday|wed|mi[eé]rcoles|chorshanba", 3),
        ("четверг|thursday|thu(?:rs?)?|jueves|payshanba", 4),
        ("пятниц[аyу]|friday|fri|viernes|juma", 5),
        ("суббот[аyу]|saturday|sat|s[aá]bado|shanba", 6),
        ("воскресенье|sunday|sun|domingo|yakshanba", 7),
    ]

    private static let slash = Rx("(?<![\\d/$.])(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d{2}))?(?![\\d/])")
    private static let dot = Rx("(?<![\\d$.,])(\\d{2})\\.(\\d{2})(?:\\.(\\d{4}|\\d{2}))?(?![\\d.])")

    private static func dayFirst(_ doc: String) -> Bool {
        let parts = slash.matches(in: doc).compactMap { m -> (Int, Int)? in
            guard let a = Int(m.groupOrEmpty(1)), let b = Int(m.groupOrEmpty(2)) else { return nil }
            return (a, b)
        }
        if parts.contains(where: { $0.1 > 12 && $0.0 <= 12 }) { return false }
        return parts.contains(where: { $0.0 > 12 && $0.1 <= 12 })
    }

    /// First date in `text`; `doc` (the whole message) decides the slash order.
    static func extract(_ text: String, today: ParserDay, doc: String? = nil) -> ParserDay? {
        let dayFirst = dayFirst(doc ?? text)
        var hits: [(String.Index, ParserDay)] = []
        for (words, offset) in relative {
            for m in Rx("\(letters)(?:\(words))\(end)").matches(in: text) {
                hits.append((m.range.lowerBound, today.adding(days: offset)))
            }
        }
        for (words, weekday) in weekdays {
            for m in Rx("\(letters)(?:\(words))\(end)").matches(in: text) {
                hits.append((m.range.lowerBound, today.adding(days: (weekday - today.isoWeekday + 7) % 7)))
            }
        }
        for m in slash.matches(in: text) where text[m.range] != "24/7" {
            guard let a = Int(m.groupOrEmpty(1)), let b = Int(m.groupOrEmpty(2)) else { continue }
            let (month, day) = dayFirst ? (b, a) : (a, b)
            if let date = dateOf(today, month, day, m.groupOrEmpty(3)) { hits.append((m.range.lowerBound, date)) }
        }
        for m in dot.matches(in: text) {
            guard let day = Int(m.groupOrEmpty(1)), let month = Int(m.groupOrEmpty(2)) else { continue }
            if let date = dateOf(today, month, day, m.groupOrEmpty(3)) { hits.append((m.range.lowerBound, date)) }
        }
        return hits.min(by: { $0.0 < $1.0 })?.1
    }

    private static func dateOf(_ today: ParserDay, _ month: Int, _ day: Int, _ yearText: String) -> ParserDay? {
        if let year = Int(yearText) {
            return ParserDay(year: year < 100 ? year + 2000 : year, month: month, day: day)
        }
        guard let thisYear = ParserDay(year: today.year, month: month, day: day) else { return nil }
        if thisYear < today.adding(days: -staleDays) {
            return ParserDay(year: today.year + 1, month: month, day: day)
        }
        return thisYear
    }
}

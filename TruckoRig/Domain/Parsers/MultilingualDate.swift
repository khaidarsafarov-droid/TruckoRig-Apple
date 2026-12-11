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

    private static let monthNames = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    /// Exact English names. The old `[a-z]*` tail read `janitor` as January.
    private static let monthWord = "(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|" +
        "aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\\.?"
    /// `Dec 3`, `Dec 23, 2026`; a following `10:45` is a time, not a year.
    private static let monthDay = Rx(
        "\(letters)\(monthWord)\\s+(\\d{1,2})(?:st|nd|rd|th)?(?:,?\\s+(\\d{4}))?(?![\\d:])"
    )
    /// `23 Oct 2026`, `3 December`.
    private static let dayMonth = Rx("(?<![\\d$.,])(\\d{1,2})(?:st|nd|rd|th)?\\s+\(monthWord)(?:,?\\s+(\\d{4}))?\(end)")

    /// `tier` 0 is an explicit date or a today/tomorrow word, 1 a bare weekday name.
    private typealias Hit = (tier: Int, at: String.Index, day: ParserDay)

    private static func dayFirst(_ doc: String) -> Bool {
        let parts = slash.matches(in: doc).filter { doc[$0.range] != "24/7" }.compactMap { m -> (Int, Int)? in
            guard let a = Int(m.groupOrEmpty(1)), let b = Int(m.groupOrEmpty(2)) else { return nil }
            return (a, b)
        }
        if parts.contains(where: { $0.1 > 12 && $0.0 <= 12 }) { return false }
        return parts.contains(where: { $0.0 > 12 && $0.1 <= 12 })
    }

    /// First date in `text`; `doc` (the whole message) decides the slash order. An explicit date beats a weekday
    /// name (`Pickup: Mon 12/14` is Dec 14, not the next Monday). `explicitOnly` skips today/tomorrow and weekdays.
    static func extract(_ text: String, today: ParserDay, doc: String? = nil,
                        explicitOnly: Bool = false) -> ParserDay? {
        var hits: [Hit] = []
        if !explicitOnly {
            for (words, offset) in relative {
                for m in Rx("\(letters)(?:\(words))\(end)").matches(in: text) {
                    hits.append((0, m.range.lowerBound, today.adding(days: offset)))
                }
            }
            for (words, weekday) in weekdays {
                for m in Rx("\(letters)(?:\(words))\(end)").matches(in: text) {
                    hits.append((1, m.range.lowerBound, today.adding(days: (weekday - today.isoWeekday + 7) % 7)))
                }
            }
        }
        let dayFirst = dayFirst(doc ?? text)
        for m in slash.matches(in: text) where text[m.range] != "24/7" {
            guard let a = Int(m.groupOrEmpty(1)), let b = Int(m.groupOrEmpty(2)) else { continue }
            let (month, day) = dayFirst ? (b, a) : (a, b)
            if let date = dateOf(today, month, day, m.groupOrEmpty(3)) { hits.append((0, m.range.lowerBound, date)) }
        }
        for m in dot.matches(in: text) {
            guard let day = Int(m.groupOrEmpty(1)), let month = Int(m.groupOrEmpty(2)) else { continue }
            if let date = dateOf(today, month, day, m.groupOrEmpty(3)) { hits.append((0, m.range.lowerBound, date)) }
        }
        hits += monthNameHits(text, today: today)
        return hits.min(by: { ($0.tier, $0.at) < ($1.tier, $1.at) })?.day
    }

    private static func monthNameHits(_ text: String, today: ParserDay) -> [Hit] {
        var hits: [Hit] = []
        for m in monthDay.matches(in: text) {
            guard let month = monthNumber(m.groupOrEmpty(1)),
                  let day = Int(m.groupOrEmpty(2)),
                  let date = dateOf(today, month, day, m.groupOrEmpty(3)) else { continue }
            hits.append((0, m.range.lowerBound, date))
        }
        for m in dayMonth.matches(in: text) {
            guard let month = monthNumber(m.groupOrEmpty(2)),
                  let day = Int(m.groupOrEmpty(1)),
                  let date = dateOf(today, month, day, m.groupOrEmpty(3)) else { continue }
            hits.append((0, m.range.lowerBound, date))
        }
        return hits
    }

    private static func monthNumber(_ word: String) -> Int? {
        let stem = String(word.lowercased().filter(\.isLetter).prefix(3))
        return monthNames.firstIndex(of: stem).map { $0 + 1 }
    }

    private static func dateOf(_ today: ParserDay, _ month: Int, _ day: Int, _ yearText: String) -> ParserDay? {
        // A 4-digit "year" outside 1990...2100 is a clock time (`Dec 23 1430`), so the date has no year.
        if let year = Int(yearText).map({ $0 < 100 ? $0 + 2000 : $0 }), StrictDateCore.yearRange.contains(year) {
            return ParserDay(year: year, month: month, day: day)
        }
        guard let thisYear = ParserDay(year: today.year, month: month, day: day) else {
            // Yearless Feb 29 in a non-leap year is the next leap year's.
            guard month == 2, day == 29 else { return nil }
            return (1...4).lazy.compactMap { ParserDay(year: today.year + $0, month: 2, day: 29) }.first
        }
        // A December date pasted in January is the year that just ended, not next December.
        if today.month == 1, month == 12, thisYear > today {
            return ParserDay(year: today.year - 1, month: month, day: day)
        }
        if thisYear < today.adding(days: -staleDays) {
            return ParserDay(year: today.year + 1, month: month, day: day)
        }
        return thisYear
    }
}

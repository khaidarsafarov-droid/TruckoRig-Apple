import Foundation

/// A calendar date the parsers agree on. Gregorian, `en_US_POSIX`, UTC, so Feb 29 does not
/// depend on the phone's time zone.
public struct ParsedDate: Equatable, Sendable {
    public var iso: String
    public var year: Int
    public var month: Int
    public var day: Int
    public var confidence: Double
    public var warnings: Set<ParseWarning>

    public init(year: Int, month: Int, day: Int, confidence: Double, warnings: Set<ParseWarning>) {
        self.year = year
        self.month = month
        self.day = day
        self.iso = String(format: "%04d-%02d-%02d", year, month, day)
        self.confidence = confidence
        self.warnings = warnings
    }
}

public enum StrictDateCore {
    public static let locale = Locale(identifier: "en_US_POSIX")

    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    /// Same window as Android `CalendarDates`: a clock time (`1430`) is not a year.
    public static let yearRange = 1990...2100

    public static func isValid(year: Int, month: Int, day: Int) -> Bool {
        guard yearRange.contains(year), (1...12).contains(month), (1...31).contains(day) else { return false }
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.timeZone = TimeZone(secondsFromGMT: 0)
        let calendar = calendar
        guard let date = calendar.date(from: parts) else { return false }
        return calendar.component(.year, from: date) == year
            && calendar.component(.month, from: date) == month
            && calendar.component(.day, from: date) == day
    }

    /// December dates pasted in January belong to the year that just ended; January dates
    /// pasted in December belong to the year that is about to start. Feb 29 moves to the
    /// nearest leap year instead of failing.
    public static func inferYear(month: Int, day: Int, reference: Date) -> Int {
        let calendar = calendar
        var year = calendar.component(.year, from: reference)
        let refMonth = calendar.component(.month, from: reference)
        if refMonth == 1, month == 12 {
            year -= 1
        } else if refMonth == 12, month == 1 {
            year += 1
        }
        if month == 2, day == 29, !isValid(year: year, month: 2, day: 29) {
            if let leap = (year...(year + 4)).first(where: { isValid(year: $0, month: 2, day: 29) }) {
                return leap
            }
        }
        return year
    }

    /// Reads one date token. `preferDayFirst` flips an ambiguous `04/03/2026`.
    /// Dotted `15.03.2026` stays day-month, matching the receipts already in the journal.
    /// A time (`10:45`) is not a year. `24/7` and `02/31` are not dates.
    public static func parse(
        _ raw: String?,
        defaultYear: Int,
        preferDayFirst: Bool = false
    ) -> ParsedDate? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        if trimmed == "24/7" || trimmed == "24/7/365" { return nil }
        if let iso = isoDate(trimmed) {
            return finish(iso.year, iso.month, iso.day, confidence: 1, warnings: [])
        }
        if let dotted = dottedDate(trimmed, defaultYear: defaultYear) { return dotted }
        if let numeric = numericDate(trimmed, defaultYear: defaultYear, preferDayFirst: preferDayFirst) {
            return numeric
        }
        return textMonth(trimmed, defaultYear: defaultYear)
    }

    // MARK: - Pieces

    private static func finish(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        confidence: Double,
        warnings: Set<ParseWarning>
    ) -> ParsedDate? {
        guard isValid(year: year, month: month, day: day) else { return nil }
        return ParsedDate(year: year, month: month, day: day, confidence: confidence, warnings: warnings)
    }

    private static func isoDate(_ text: String) -> (year: Int, month: Int, day: Int)? {
        guard let match = match(#"(?<!\d)(\d{4})-(\d{2})-(\d{2})(?!\d)"#, in: text), match.count == 4,
              let year = Int(match[1]), let month = Int(match[2]), let day = Int(match[3]) else { return nil }
        return (year, month, day)
    }

    /// `DD.MM.YYYY`. When the middle number cannot be a month (`03.15.2026`), the sides swap.
    private static func dottedDate(_ text: String, defaultYear: Int) -> ParsedDate? {
        guard let match = match(#"(?<!\d)(\d{2})\.(\d{2})\.(\d{4})(?!\d)"#, in: text),
              let first = Int(match[1]), let second = Int(match[2]), let year = Int(match[3]) else { return nil }
        if isValid(year: year, month: second, day: first) {
            return finish(year, second, first, confidence: 0.95, warnings: [])
        }
        if isValid(year: year, month: first, day: second) {
            return finish(year, first, second, confidence: 0.7, warnings: [.ambiguousDayMonth])
        }
        _ = defaultYear
        return nil
    }

    /// A full date needs the same separator twice and a 2- or 4-digit year. Only `/` may drop the
    /// year (`3/15`), so `$12.05`, `1.2.3`, `12/7/365` and `INV-05-12-12345` are not dates.
    /// Every candidate is tried, so `Ref 02/30/2026 Date: 03/01/2026` still finds March 1.
    private static func numericDate(_ text: String, defaultYear: Int, preferDayFirst: Bool) -> ParsedDate? {
        let full = #"(?<![\d./-])(\d{1,2})([./-])(\d{1,2})\2(\d{2}|\d{4})(?!\d|[./-]\d)"#
        for groups in matches(full, in: text) {
            if let parsed = numericParts(groups, defaultYear: defaultYear, preferDayFirst: preferDayFirst) {
                return parsed
            }
        }
        let yearless = #"(?<![\d/$.,])(\d{1,2})(/)(\d{1,2})(?![\d/]|[.,]\d)"#
        for groups in matches(yearless, in: text) {
            if let parsed = numericParts(groups + [""], defaultYear: defaultYear, preferDayFirst: preferDayFirst) {
                return parsed
            }
        }
        return nil
    }

    private static func numericParts(_ match: [String], defaultYear: Int, preferDayFirst: Bool) -> ParsedDate? {
        guard match.count > 4, let first = Int(match[1]), let second = Int(match[3]) else { return nil }
        let separator = match[2]
        let yearText = match[4]
        let year = year(from: yearText, defaultYear: defaultYear)
        if separator == "." {
            // Dots are day-month like Android (`04.03.26` is 4 March); a middle part above 12
            // is a US date whose slashes OCR read as dots.
            if second > 12, (1...12).contains(first) {
                return finish(year, first, second, confidence: 0.9, warnings: [])
            }
            return finish(year, second, first, confidence: 0.9, warnings: [])
        }
        var month = first
        var day = second
        var warnings = Set<ParseWarning>()
        var confidence = 0.9
        if yearText.isEmpty {
            // `3/15` is March 15. `24/7` and `15/03` are not dates.
            guard (1...12).contains(first), (1...31).contains(second) else { return nil }
        } else if first > 12, (1...12).contains(second) {
            month = second
            day = first
        } else if second > 12, (1...12).contains(first) {
            month = first
            day = second
        } else if (1...12).contains(first), (1...12).contains(second), preferDayFirst {
            month = second
            day = first
            warnings.insert(.ambiguousDayMonth)
            confidence = 0.6
        } else if (1...12).contains(first), (1...12).contains(second) {
            confidence = 0.75
            warnings.insert(.ambiguousDayMonth)
        } else {
            return nil
        }
        if yearText.isEmpty { confidence = min(confidence, 0.8) }
        return finish(year, month, day, confidence: confidence, warnings: warnings)
    }

    private static let months: [(String, Int)] = [
        ("january", 1), ("february", 2), ("march", 3), ("april", 4), ("may", 5),
        ("june", 6), ("july", 7), ("august", 8), ("september", 9), ("october", 10),
        ("november", 11), ("december", 12),
        ("jan", 1), ("feb", 2), ("mar", 3), ("apr", 4), ("jun", 6), ("jul", 7),
        ("aug", 8), ("sept", 9), ("sep", 9), ("oct", 10), ("nov", 11), ("dec", 12),
    ]

    private static let monthPattern = "(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|"
        + "aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\\.?"
    /// A 2- or 4-digit year that is not the hour of a time (`10:45`, `10 AM`).
    private static let yearPattern = "(?:,?\\s+(\\d{4}|\\d{2})(?![\\d:])(?!\\s*[ap]\\.?m\\b))?"
    private static let ordinal = "(?:st|nd|rd|th)?"

    /// `Jul 15, 2026`, `Nov 27th, 2025`, `Pickup: 15 Jul 2026`, `27th Nov 2025` anywhere in the text.
    private static func textMonth(_ text: String, defaultYear: Int) -> ParsedDate? {
        let lower = text.lowercased()
        let monthDay = "(?<![a-z])" + monthPattern + "\\s+(\\d{1,2})" + ordinal + "(?![\\d:a-z])" + yearPattern
        for groups in matches(monthDay, in: lower) {
            guard let month = monthNumber(groups[1]), let day = Int(groups[2]) else { continue }
            if let parsed = textDate(month: month, day: day, yearText: groups[3], defaultYear: defaultYear) {
                return parsed
            }
        }
        let dayMonth = "(?<![\\d.,$])(\\d{1,2})" + ordinal + "\\s+" + monthPattern + "(?![a-z])" + yearPattern
        for groups in matches(dayMonth, in: lower) {
            guard let day = Int(groups[1]), let month = monthNumber(groups[2]) else { continue }
            if let parsed = textDate(month: month, day: day, yearText: groups[3], defaultYear: defaultYear) {
                return parsed
            }
        }
        return nil
    }

    private static func textDate(month: Int, day: Int, yearText: String, defaultYear: Int) -> ParsedDate? {
        if !yearText.isEmpty, let parsed = finish(
            year(from: yearText, defaultYear: defaultYear), month, day, confidence: 0.95, warnings: []
        ) {
            return parsed
        }
        return finish(defaultYear, month, day, confidence: 0.8, warnings: [])
    }

    private static func monthNumber(_ word: String) -> Int? {
        let stem = String(word.filter(\.isLetter).prefix(3))
        return months.first { $0.0 == stem }?.1
    }

    private static func year(from raw: String, defaultYear: Int) -> Int {
        switch raw.count {
        case 4: return Int(raw) ?? defaultYear
        case 2: return 2000 + (Int(raw) ?? (defaultYear % 100))
        default: return defaultYear
        }
    }

    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: range).map { found in
            (0..<found.numberOfRanges).map { index in
                Range(found.range(at: index), in: text).map { String(text[$0]) } ?? ""
            }
        }
    }

    private static func match(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let found = regex.firstMatch(in: text, options: [], range: range) else { return nil }
        var groups: [String] = []
        for index in 0..<found.numberOfRanges {
            guard let group = Range(found.range(at: index), in: text) else {
                groups.append("")
                continue
            }
            groups.append(String(text[group]))
        }
        return groups
    }
}

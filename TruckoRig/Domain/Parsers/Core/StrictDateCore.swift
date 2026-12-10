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

    public static func isValid(year: Int, month: Int, day: Int) -> Bool {
        guard (1...12).contains(month), (1...31).contains(day) else { return false }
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

    /// December dates pasted in January belong to the year that just ended.
    public static func inferYear(month: Int, day: Int, reference: Date) -> Int {
        let calendar = calendar
        let year = calendar.component(.year, from: reference)
        let refMonth = calendar.component(.month, from: reference)
        if refMonth == 1, month == 12 {
            return year - 1
        }
        _ = day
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

    private static func numericDate(_ text: String, defaultYear: Int, preferDayFirst: Bool) -> ParsedDate? {
        guard let match = match(
            #"(?<!\d)(\d{1,2})([./-])(\d{1,2})(?:\2(\d{2}|\d{4}))?(?!\d)"#,
            in: text
        ) else { return nil }
        guard let first = Int(match[1]), let second = Int(match[3]) else { return nil }
        let yearText = match.count > 4 ? match[4] : ""
        if yearText.count == 3 { return nil }
        let year = year(from: yearText, defaultYear: defaultYear)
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

    private static func textMonth(_ text: String, defaultYear: Int) -> ParsedDate? {
        let lower = text.lowercased()
        if let parsed = monthThenDay(lower, defaultYear: defaultYear) { return parsed }
        return dayThenMonth(lower, defaultYear: defaultYear)
    }

    private static func monthThenDay(_ lower: String, defaultYear: Int) -> ParsedDate? {
        for (name, month) in months {
            guard let range = lower.range(of: name) else { continue }
            if range.lowerBound != lower.startIndex, lower[lower.index(before: range.lowerBound)].isLetter {
                continue
            }
            var rest = lower[range.upperBound...]
            if rest.hasPrefix(".") { rest = rest.dropFirst() }
            guard rest.first == " " || rest.first == "\t" else { continue }
            rest = rest.drop { $0 == " " || $0 == "\t" }
            guard let day = leadingInt(String(rest), maxDigits: 2) else { continue }
            let afterDay = rest.drop { $0.isNumber }
            let yearText = yearToken(after: String(afterDay))
            let year = self.year(from: yearText ?? "", defaultYear: defaultYear)
            return finish(year, month, day.value, confidence: yearText == nil ? 0.8 : 0.95, warnings: [])
        }
        return nil
    }

    private static func dayThenMonth(_ lower: String, defaultYear: Int) -> ParsedDate? {
        guard let day = leadingInt(lower, maxDigits: 2) else { return nil }
        var rest = lower.drop { $0.isNumber }
        rest = rest.drop { $0 == " " || $0 == "\t" }
        for (name, month) in months where rest.hasPrefix(name) {
            let after = rest.dropFirst(name.count)
            if let next = after.first, next.isLetter { continue }
            let yearText = yearToken(after: String(after))
            let year = self.year(from: yearText ?? "", defaultYear: defaultYear)
            return finish(year, month, day.value, confidence: yearText == nil ? 0.8 : 0.95, warnings: [])
        }
        return nil
    }

    /// A following `10:45` is a clock time, not the year 2010.
    private static func yearToken(after text: String) -> String? {
        var rest = text.drop { $0 == " " || $0 == "\t" || $0 == "," }
        if rest.hasPrefix(".") { rest = rest.dropFirst() }
        rest = rest.drop { $0 == " " || $0 == "\t" }
        let digits = rest.prefix { $0.isNumber }
        guard digits.count == 2 || digits.count == 4 else { return nil }
        let tail = rest.dropFirst(digits.count)
        if tail.first == ":" { return nil }
        return String(digits)
    }

    private static func leadingInt(_ text: String, maxDigits: Int) -> (value: Int, digits: Int)? {
        let digits = text.prefix { $0.isNumber }
        guard (1...maxDigits).contains(digits.count), let value = Int(digits) else { return nil }
        return (value, digits.count)
    }

    private static func year(from raw: String, defaultYear: Int) -> Int {
        switch raw.count {
        case 4: return Int(raw) ?? defaultYear
        case 2: return 2000 + (Int(raw) ?? (defaultYear % 100))
        default: return defaultYear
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

import Foundation

/// Shop and truck-stop receipts that are not fuel. Port of Android `ServiceReceiptTextParser`
/// (amount, date and vendor): a labeled total beats line items, and the vendor comes from the header.
/// Offsets are UTF-16, like Kotlin strings, so both apps pick the same line for every match.
public enum ServiceReceiptTextParser {
    public struct Result: Equatable, Sendable {
        public var amount: Double?
        public var date: String?
        public var serviceName: String?
    }

    private static let knownServices = [
        "Love's", "Loves", "TA Truck Service", "TA Petro", "TravelCenters of America", "TravelCenters",
        "Travel Centers", "Petro Stopping Centers", "Petro Stopping", "Pilot Flying J", "Flying J", "Pilot",
        "Speedco", "Jiffy Lube", "Firestone", "Goodyear", "Pep Boys", "NAPA", "FleetPride", "Fleet Pride",
        "TruckPro", "Kenworth", "Peterbilt", "Freightliner", "Volvo Trucks", "Interstate Batteries", "Truck Service",
    ]

    private static let amountTail = #"\s*[:\s]*\$?\s*([\d\s,]+\.?\d*)"#
    private static let notACount = #"(?!\s*(?:miles|hours|items|weight|wt)\b)"#
    private static let labeledTotals: [(Int, NSRegularExpression?)] = [
        (110, regex(
            #"(?:Grand\s*Total|Amount\s*Due|Balance\s*Due|Total\s*Due|Total\s*Amount|"#
                + #"Итого\s*к\s*оплате|Всего\s*к\s*оплате)"# + amountTail
        )),
        (90, regex(#"(?:Amount\s*Paid|Amt\s*Paid)"# + amountTail)),
        (80, regex(#"(?:^|\n)\s*(?:TOTAL|ИТОГО|ВСЕГО|СУММА)"# + notACount + amountTail, lines: true)),
        (60, regex(#"(?:Total|Итого|Всего|Сумма)"# + notACount + amountTail)),
    ]
    private static let bareDollar = regex(#"\$\s*([\d,]+\.\d{2})\b"#, caseless: false)
    private static let looseMoney = regex(#"([\d,]+\.\d{2})\b"#, caseless: false)
    private static let finalTotalLine = regex(#"grand\s*total|amount\s*due|balance\s*due"#)
    private static let intermediateLine = regex(
        #"\b(?:sub\s*-?\s*total|subtotal|tax|sales\s*tax|tip|gratuity|discount|deposit|change(?!\s+oil)|"#
            + #"cash\s*tendered|qty|quantity|unit\s*price|each)\b"#
    )
    private static let dateLabeled = regex(
        #"(?:Date|Дата|Invoice\s*Date|Service\s*Date|Trans(?:action)?\s*Date)\s*[:\s]*([^\n]+)"#
    )
    private static let dateIso = regex(#"\b(\d{4}-\d{2}-\d{2})\b"#, caseless: false)
    private static let dateNumeric = regex(#"\b(\d{1,2}[./-]\d{1,2}[./-]\d{2,4})\b"#, caseless: false)
    private static let dateTextMonth = regex(
        #"\b((?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|"#
            + #"Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\.?\s+\d{1,2}(?:,)?"#
            + #"(?:\s+(?:\d{4}|\d{2}(?!\d|:)))?)\b"#
    )
    private static let skipVendorLine = regex(
        #"total|итого|amount|date|дата|invoice|phone|tel|fax|www\.|http|receipt|thank|subtotal|tax|qty|item|"#
            + #"visa|mastercard|cash|balance|miles?|mi\b|gal|gallon|street|road|ave|blvd|suite|ste\b"#
    )
    private static let leadingDigit = regex(#"^\d"#, caseless: false)
    private static let phoneLine = regex(#"^\(?\d{3}\)?[.\-\s]?\d{3}[.\-\s]?\d{4}"#, caseless: false)

    public static func parse(
        _ text: String,
        defaultYear: Int = Calendar.current.component(.year, from: Date())
    ) -> Result {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return Result() }
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return Result(
            amount: labeledTotal(text) ?? unlabeledTotal(text, lines: lines),
            date: date(text, defaultYear: defaultYear),
            serviceName: serviceName(text, lines: lines)
        )
    }

    /// Amount next to a total label (Grand Total, Amount Due, TOTAL…); `nil` when the receipt has none.
    public static func labeledTotal(_ text: String) -> Double? {
        let ns = text as NSString
        var bestScore = -1
        var bestAmount: Double?
        for (score, pattern) in labeledTotals {
            for match in matches(pattern, ns) {
                if let line = line(ns, at: match.range.location),
                   has(intermediateLine, line), !has(finalTotalLine, line) {
                    continue
                }
                let value = NumberParsing.parseMoney(group(match, 1, ns))
                guard value > 0 else { continue }
                if score > bestScore || (score == bestScore && value > (bestAmount ?? 0)) {
                    bestScore = score
                    bestAmount = value
                }
            }
        }
        return bestAmount
    }

    private static func unlabeledTotal(_ text: String, lines: [String]) -> Double? {
        let ns = text as NSString
        let candidates = matches(bareDollar, ns).compactMap { match -> Double? in
            guard let line = line(ns, at: match.range.location), !has(intermediateLine, line) else { return nil }
            let value = NumberParsing.parseMoney(group(match, 1, ns))
            return value > 0 ? value : nil
        }
        if let last = candidates.last { return last }
        for line in lines.reversed() where !has(intermediateLine, line) {
            if let value = firstMoney(bareDollar, line) ?? firstMoney(looseMoney, line) { return value }
        }
        return nil
    }

    private static func firstMoney(_ pattern: NSRegularExpression?, _ line: String) -> Double? {
        let ns = line as NSString
        guard let match = matches(pattern, ns).first else { return nil }
        let value = NumberParsing.parseMoney(group(match, 1, ns))
        return value > 0 ? value : nil
    }

    private static func date(_ text: String, defaultYear: Int) -> String? {
        let ns = text as NSString
        if let raw = firstGroup(dateLabeled, ns) {
            let numeric = ReceiptDateParser.normalize(raw, defaultYear: defaultYear)
            if !numeric.isEmpty { return numeric }
            let worded = ReceiptDateParser.textMonth(raw, defaultYear: defaultYear)
            if !worded.isEmpty { return worded }
        }
        if let raw = firstGroup(dateIso, ns) {
            let iso = ReceiptDateParser.normalize(raw, defaultYear: defaultYear)
            if !iso.isEmpty { return iso }
        }
        if let raw = firstGroup(dateTextMonth, ns) {
            let worded = ReceiptDateParser.textMonth(raw, defaultYear: defaultYear)
            if !worded.isEmpty { return worded }
        }
        if let raw = firstGroup(dateNumeric, ns) {
            let numeric = ReceiptDateParser.normalize(raw, defaultYear: defaultYear)
            if !numeric.isEmpty { return numeric }
        }
        return nil
    }

    private static func serviceName(_ text: String, lines: [String]) -> String? {
        let header = Array(lines.prefix(5))
        if let known = knownServices.first(where: { text.range(of: $0, options: .caseInsensitive) != nil }) {
            let fits: (String) -> Bool = { line in
                line.range(of: known, options: .caseInsensitive) != nil
                    && (known.utf16.count...80).contains(line.utf16.count)
                    && !line.contains("$")
            }
            let line = header.first(where: fits) ?? lines.first(where: fits)
            return line.map { String($0.prefix(80)) } ?? known
        }
        return header.first { line in
            (3...60).contains(line.utf16.count)
                && !line.contains("$")
                && !has(leadingDigit, line)
                && !has(skipVendorLine, line)
                && !has(phoneLine, line)
                && line.filter(\.isLetter).count >= 3
        }
    }

    // MARK: - NSRegularExpression on UTF-16 offsets (same indices as Kotlin)

    private static func regex(_ pattern: String, caseless: Bool = true, lines: Bool = false) -> NSRegularExpression? {
        var options: NSRegularExpression.Options = caseless ? [.caseInsensitive] : []
        if lines { options.insert(.anchorsMatchLines) }
        return try? NSRegularExpression(pattern: pattern, options: options)
    }

    private static func matches(_ pattern: NSRegularExpression?, _ ns: NSString) -> [NSTextCheckingResult] {
        pattern?.matches(in: ns as String, range: NSRange(location: 0, length: ns.length)) ?? []
    }

    private static func has(_ pattern: NSRegularExpression?, _ text: String) -> Bool {
        !matches(pattern, text as NSString).isEmpty
    }

    private static func group(_ match: NSTextCheckingResult, _ index: Int, _ ns: NSString) -> String? {
        let range = match.range(at: index)
        return range.location == NSNotFound ? nil : ns.substring(with: range)
    }

    private static func firstGroup(_ pattern: NSRegularExpression?, _ ns: NSString) -> String? {
        matches(pattern, ns).first.flatMap { group($0, 1, ns) }
    }

    /// The trimmed line around UTF-16 offset `index`; Kotlin `lineContaining`, including its look-back from `index - 1`.
    private static func line(_ ns: NSString, at index: Int) -> String? {
        guard index >= 0, index < ns.length else { return nil }
        let newline = UInt16(UInt8(ascii: "\n"))
        var start = 0
        var cursor = index - 1
        while cursor >= 0 {
            if ns.character(at: cursor) == newline {
                start = cursor + 1
                break
            }
            cursor -= 1
        }
        var end = ns.length
        var forward = index
        while forward < ns.length {
            if ns.character(at: forward) == newline {
                end = forward
                break
            }
            forward += 1
        }
        return ns.substring(with: NSRange(location: start, length: end - start))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

import Foundation

/// Optional fields read from a pump display or paper fuel receipt. Missing values stay nil.
public struct DieselReceiptFields: Equatable, Sendable {
    public var gallons: Double?
    public var pricePerGallon: Double?
    public var discountPricePerGallon: Double?
    public var totalAmount: Double?
    public var location: String?
    public var vendor: String?
    /// The receipt total matches the discounted price, and the list price was left alone.
    public var totalMatchesDiscount: Bool

    public init(
        gallons: Double? = nil,
        pricePerGallon: Double? = nil,
        discountPricePerGallon: Double? = nil,
        totalAmount: Double? = nil,
        location: String? = nil,
        vendor: String? = nil,
        totalMatchesDiscount: Bool = false
    ) {
        self.gallons = gallons
        self.pricePerGallon = pricePerGallon
        self.discountPricePerGallon = discountPricePerGallon
        self.totalAmount = totalAmount
        self.location = location
        self.vendor = vendor
        self.totalMatchesDiscount = totalMatchesDiscount
    }

    public var hasAnyField: Bool {
        gallons != nil || pricePerGallon != nil || discountPricePerGallon != nil ||
            totalAmount != nil || !(location ?? "").isEmpty || !(vendor ?? "").isEmpty
    }
}

/// Best-effort OCR harvest for diesel gallons and price per gallon.
///
/// Unlike `DieselTextParser`, this does not require a fuel keyword plus a labeled total —
/// pump screens often show only gallons and price.
public enum DieselReceiptExtractor {

    private static let fuelProduct = Rx(#"diesel|ulsd|#2|fuel|топлив|дизел|reefer"#)
    private static let gallonsInline = [
        Rx(#"([\d]{1,3}(?:[.,]\d{1,4})?)[ \t]*(?:gal(?:lons?)?|gals?|гл)\b"#),
        Rx(
            #"(?:^|[\n\s])(?:gallons?|gals?|sale\s*gals?|volume|объем|галлоны?)\s*[:\-]?\s*\$?\s*([\d]{1,3}(?:[.,]\d{1,4})?)"#,
            options: [.caseInsensitive, .anchorsMatchLines]
        ),
        Rx(#"([\d]{1,3}(?:[.,]\d{1,4})?)[ \t]+G(?:AL)?S?\b"#),
    ]
    private static let qtyInline = [
        Rx(#"(?:qty|quantity)\s*[:\-]?\s*([\d]{1,3}(?:[.,]\d{1,4})?)"#),
    ]
    private static let ppgInline = [
        Rx(#"(?:price\s*/?\s*gal(?:lon)?s?|price\s*per\s*gal(?:lon)?s?|ppg|ppu|unit\s*price|\$\s*/\s*gal|цена\s*за\s*гал(?:лон)?)\s*[:\-]?\s*\$?\s*([\d]{1,2}(?:[.,]\d{1,4})?)"#),
        Rx(#"(?:Price|PPG|PPU|@\s*)\$?\s*([\d.]+)\s*(?:/|\s*per\s*)?\s*g(?:al)?"#),
        Rx(#"\$\s*([\d]{1,2}\.\d{2,3})\s*/\s*g(?:al)?"#),
    ]
    private static let discountInline = [
        Rx(#"(?:disc(?:ount)?(?:ed)?\s*(?:price|ppg)|fleet\s*price|cash\s*price|цена\s*со\s*скидкой)\s*[:\-]?\s*\$?\s*([\d]{1,2}(?:[.,]\d{1,4})?)"#),
    ]
    private static let totalInline = [
        Rx(#"(?:Total\s*Amount|Amount\s*Due|Fuel\s*Total|Diesel\s*Total|Pump\s*Total|Fuel\s*(?:Sale|Amount)|Sale\s*(?:Amount|Total)|Итого)\s*[:\s]*\$?\s*([\d,]+\.?\d*)"#),
        Rx(
            #"^\s*(?:Total|SALE|AMT|AMOUNT)\s*[:\s]*\$?\s*([\d,]+\.?\d*)\s*$"#,
            options: [.caseInsensitive, .anchorsMatchLines]
        ),
    ]
    private static let locationInline = [
        Rx(#"(?:Location|Store|Station|АЗС)\s*[:\s]*([^\n]+)"#),
        Rx(#"(?:Merchant|Vendor)\s*[:\s]*([^\n]+)"#),
    ]
    private static let cityState = Rx(
        #"\b([A-Z][A-Za-z]+(?:[\s\-'][A-Z][A-Za-z]+)*)\,\s*([A-Z]{2})(?:\s+\d{5}(?:-\d{4})?)?\b"#,
        options: []
    )
    private static let explicitGallonsCue = Rx(#"gallons?|gals?|sale\s*gals?|volume|объем|галлон"#)
    private static let qtyCue = Rx(#"\bqty\b|quantity"#)
    private static let ppgCue = Rx(#"price\s*/?\s*gal|price\s*per\s*gal|ppg|ppu|unit\s*price|\$\s*/\s*g|цена\s*за\s*гал"#)
    private static let discountCue = Rx(#"disc(?:ount)?|fleet\s*price|cash\s*price|скидк"#)
    private static let totalCue = Rx(#"total|amount\s*due|итого|pump\s*total|fuel\s*sale|fuel\s*amount|sale\s*amount|\bsale\b|\bamt\b"#)
    private static let numberToken = Rx(#"(?<![\d.,])(\d[\d.,]*\d|\d)(?![\d.,])"#)
    /// `#2` counts as a fuel grade only next to the diesel words. `STORE #420` does not.
    private static let fuelGrade = Rx(#"(?:diesel|ulsd)\s*#\s*[12]|#\s*[12]\s*(?:diesel|ulsd)"#)
    private static let dieselProductLine = Rx(
        #"\bulsd\b|diesel\s*#\s*[12]|#\s*[12]\s*diesel|"#
            + #"(?<!def\s)(?<!def\sfor\s)\bdiesel\b(?!\s*(?:exh|def\b))"#
    )
    private static let defItemLine = Rx(#"\bdef\b|ad[\s\-]?blue|blue[\s\-]?def|exhaust\s*fluid|exh\.?\s*fl|мочевин"#)
    private static let metaNumberLine = Rx(
        #"\b(?:pump|lane|store|card|auth|tran(?:s(?:action)?)?|invoice|terminal|seq|receipt|ticket|truck|"#
            + #"unit(?!\s*price)|odo(?:meter)?|hub)\b"#
    )
    /// A DEF item's own quantity or price line, such as `8.500 GAL @ $3.499` under a bare `DEF` line.
    private static let itemDetailLine = Rx(#"\bgal|@|ppg|ppu|price|qty"#)
    /// `-$45.00` and `($45.00)` are refunds or discounts, not a gallon count, price or total.
    private static let negativeLead = Rx(#"(?:-|\()\s*\$?\s*$"#)

    private static let knownStops: [(Rx, String)] = [
        (Rx(#"love'?s"#), "Love's Travel Stop"),
        (Rx(#"flying\s*j"#), "Flying J"),
        (Rx(#"\bpilot\b"#), "Pilot"),
        (Rx(#"travelcenters|\bta\s*express\b|\bta\b"#), "TA"),
        (Rx(#"\bpetro\b"#), "Petro"),
        (Rx(#"speedway"#), "Speedway"),
        (Rx(#"maverik"#), "Maverik"),
        (Rx(#"quik\s*trip|\bqt\b"#), "QuikTrip"),
        (Rx(#"race\s*trac"#), "RaceTrac"),
        (Rx(#"circle\s*k"#), "Circle K"),
        (Rx(#"sheetz"#), "Sheetz"),
        (Rx(#"wawa"#), "Wawa"),
        (Rx(#"thornton"#), "Thorntons"),
        (Rx(#"kum\s*[&n]\s*go"#), "Kum & Go"),
        (Rx(#"sapp\s*bros"#), "Sapp Bros"),
        (Rx(#"ambest"#), "Ambest"),
    ]

    /// Only `#1` and `#2` are diesel grades, so only a 1 or 2 "gallon" reading can be the grade.
    private static let gradeGallonsMax = 2.0
    private static let gallonsRange = 0.1...400.0
    private static let ppgRange = 0.5...12.0
    private static let totalRange = 1.0...8_000.0

    public static func extract(_ text: String) -> DieselReceiptFields {
        let raw = OcrHomoglyphs.fold(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !raw.isEmpty else { return DieselReceiptFields() }
        let allLines = raw.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        // DEF items never feed the diesel gallons, price or discount.
        let lines = withoutDefItems(allLines)
        let fuelText = lines.joined(separator: "\n")

        var gallons = gallonsFromDieselLine(lines) ?? firstPositive(fuelText, gallonsInline, asGallons)
        if gallons == nil && fuelProduct.containsMatch(in: fuelText) {
            gallons = firstPositive(fuelText, qtyInline, asGallons)
        }
        var ppg = firstPositive(fuelText, ppgInline, asPpg)
        var discount = firstPositive(fuelText, discountInline, asPpg)
        var total = firstPositive(fuelText, totalInline) { asTotal(DecimalInput.parse($0) ?? 0) }

        let adjacent = harvestAdjacent(lines)
        if gallons == nil { gallons = adjacent.gallons }
        if ppg == nil { ppg = adjacent.ppg }
        if discount == nil { discount = adjacent.discount }
        if total == nil { total = adjacent.total }

        if gallons == nil, let total, let ppg, ppg > 0 {
            gallons = asGallons(total / ppg)
        }
        if ppg == nil, let total, let gallons, gallons > 0 {
            ppg = asPpg(total / gallons)
        }

        let vendor = findVendor(raw)
        let labeledLocation = Rx.firstCapture(in: raw, patterns: locationInline)?.trimmingCharacters(in: .whitespaces)
        let cityStateLine = cityState.firstMatch(in: raw)?.groupOrEmpty(0).trimmingCharacters(in: .whitespaces)
        let location = buildLocation(labeled: labeledLocation, vendor: vendor, cityStateLine: cityStateLine)

        return reconcile(
            DieselReceiptFields(
                gallons: gallons,
                pricePerGallon: ppg,
                discountPricePerGallon: discount,
                totalAmount: total,
                location: location?.isEmpty == false ? location : nil,
                vendor: vendor
            ),
            text: raw
        )
    }

    /// Gallons times price must land on the total. A grade such as diesel #2 is not a gallon count.
    public static func reconcile(_ fields: DieselReceiptFields, text: String) -> DieselReceiptFields {
        guard let gallons = fields.gallons else { return fields }
        guard let price = fields.pricePerGallon ?? fields.discountPricePerGallon else { return fields }
        guard let total = fields.totalAmount else { return fields }
        var copy = fields
        if close(gallons * price, total) {
            if copy.pricePerGallon == nil { copy.pricePerGallon = price }
            return copy
        }
        if let discount = fields.discountPricePerGallon, fields.pricePerGallon != nil, close(gallons * discount, total) {
            // The total is already the discounted amount. Keep the list price so savings stay visible.
            copy.totalMatchesDiscount = true
            return copy
        }
        let grade = gallons <= gradeGallonsMax && fuelGrade.containsMatch(in: text)
        guard grade else { return fields }
        copy.gallons = asGallons(total / price)
        return copy
    }

    public static func formatField(_ value: Double, maxDecimals: Int = 3) -> String {
        let text = String(format: "%.\(maxDecimals)f", value)
        var trimmed = text
        while trimmed.contains(".") && (trimmed.hasSuffix("0") || trimmed.hasSuffix(".")) {
            trimmed.removeLast()
        }
        return trimmed
    }

    private static func close(_ product: Double, _ total: Double) -> Bool {
        let gap = abs(product - total)
        return gap <= 0.75 || gap <= total * 0.02
    }

    private static func harvestAdjacent(_ lines: [String]) -> (gallons: Double?, ppg: Double?, discount: Double?, total: Double?) {
        var gallons: Double?
        var ppg: Double?
        var discount: Double?
        var total: Double?
        for index in lines.indices {
            let line = lines[index]
            let next = index + 1 < lines.count ? lines[index + 1] : ""
            let previous = index > 0 ? lines[index - 1] : ""
            let afterNext = index + 2 < lines.count ? lines[index + 2] : ""
            let hereGallons = firstNumber(line, kind: .quantity)
            let belowGallons = firstNumber(next, kind: .quantity)
            let herePrice = firstNumber(line, kind: .unitPrice)
            let belowPrice = firstNumber(next, kind: .unitPrice)
            let belowTotal = firstNumber(next, kind: .amount)
            let hereUsable = !metaNumberLine.containsMatch(in: line)
            if isGallonsLine(line, previous: previous, next: next), let below = belowGallons, gallons == nil {
                gallons = asGallons(below)
            } else if isGallonsLine(next, previous: line, next: afterNext),
                      let here = hereGallons, hereUsable, gallons == nil {
                gallons = asGallons(here)
            }
            if isPpgLine(line), let below = belowPrice, ppg == nil { ppg = asPpg(below) }
            if isPpgLine(next), let here = herePrice, hereUsable, ppg == nil { ppg = asPpg(here) }
            if isDiscountLine(line), let below = belowPrice, discount == nil { discount = asPpg(below) }
            if isTotalLine(line), let below = belowTotal, total == nil { total = asTotal(below) }
        }
        return (gallons, ppg, discount, total)
    }

    private static func findVendor(_ text: String) -> String? {
        for (pattern, label) in knownStops where pattern.containsMatch(in: text) {
            return label
        }
        let labeled = Rx.firstCapture(in: text, patterns: locationInline)?.trimmingCharacters(in: .whitespaces)
        if let labeled, !labeled.isEmpty, !labeled.lowercased().contains("location") {
            return labeled
        }
        return nil
    }

    private static func buildLocation(labeled: String?, vendor: String?, cityStateLine: String?) -> String? {
        var parts: [String] = []
        if let vendor, !vendor.isEmpty { parts.append(vendor) }
        if let labeled {
            let trimmed = labeled.trimmingCharacters(in: .whitespaces)
            let repeatsVendor = vendor != nil && trimmed.range(of: vendor ?? "", options: .caseInsensitive) != nil
            if !trimmed.isEmpty && !repeatsVendor { parts.append(trimmed) }
        }
        if let cityStateLine, !cityStateLine.isEmpty { parts.append(cityStateLine) }
        var seen = Set<String>()
        let unique = parts.filter { seen.insert($0).inserted }
        let joined = unique.joined(separator: ", ")
        return joined.isEmpty ? nil : joined
    }

    private static func firstPositive(_ text: String, _ patterns: [Rx], _ convert: (String) -> Double?) -> Double? {
        guard let raw = Rx.firstCapture(in: text, patterns: patterns) else { return nil }
        return convert(raw)
    }

    /// Gallons on the diesel line itself, or on the line right under `DIESEL #2`.
    private static func gallonsFromDieselLine(_ lines: [String]) -> Double? {
        for index in lines.indices where dieselProductLine.containsMatch(in: lines[index]) {
            if let value = firstPositive(lines[index], gallonsInline, asGallons) { return value }
            if index + 1 < lines.count, !dieselProductLine.containsMatch(in: lines[index + 1]),
               let value = firstPositive(lines[index + 1], gallonsInline, asGallons) {
                return value
            }
        }
        return nil
    }

    /// Drops DEF lines and, under a bare `DEF` line, the item's own quantity and price lines.
    private static func withoutDefItems(_ lines: [String]) -> [String] {
        var kept: [String] = []
        var inDefItem = false
        for line in lines {
            if defItemLine.containsMatch(in: line) {
                inDefItem = !line.contains(where: \.isNumber)
                continue
            }
            if inDefItem, itemDetailLine.containsMatch(in: line), !dieselProductLine.containsMatch(in: line),
               !totalCue.containsMatch(in: line) {
                continue
            }
            inDefItem = false
            kept.append(line)
        }
        return kept
    }

    private static func firstNumber(_ line: String, kind: NumberKind) -> Double? {
        guard let match = numberToken.firstMatch(in: line), let raw = match.group(1) else { return nil }
        let before = String(line[..<match.range.lowerBound])
        if negativeLead.containsMatch(in: before) { return nil }
        return DecimalInput.parse(raw, kind: kind).flatMap { $0 > 0 ? $0 : nil }
    }

    private static func isGallonsLine(_ line: String, previous: String, next: String) -> Bool {
        if ppgCue.containsMatch(in: line) { return false }
        if explicitGallonsCue.containsMatch(in: line) { return true }
        if !qtyCue.containsMatch(in: line) { return false }
        return fuelProduct.containsMatch(in: line) || fuelProduct.containsMatch(in: previous) || fuelProduct.containsMatch(in: next)
    }

    private static func isPpgLine(_ line: String) -> Bool { ppgCue.containsMatch(in: line) }

    private static func isDiscountLine(_ line: String) -> Bool {
        discountCue.containsMatch(in: line) && !isPpgLine(line) && !explicitGallonsCue.containsMatch(in: line)
    }

    private static func isTotalLine(_ line: String) -> Bool {
        totalCue.containsMatch(in: line) && !explicitGallonsCue.containsMatch(in: line) && !isPpgLine(line)
    }

    private static func asGallons(_ value: Double) -> Double? { gallonsRange.contains(value) ? value : nil }
    private static func asGallons(_ raw: String) -> Double? {
        guard let value = DecimalInput.parse(raw, kind: .quantity) else { return nil }
        return asGallons(value)
    }
    private static func asPpg(_ value: Double) -> Double? { ppgRange.contains(value) ? value : nil }
    private static func asPpg(_ raw: String) -> Double? {
        guard let value = DecimalInput.parse(raw, kind: .unitPrice) else { return nil }
        return asPpg(value)
    }
    private static func asTotal(_ value: Double) -> Double? { totalRange.contains(value) ? value : nil }
}

import Foundation

/// Fields one text scheme found; every value is optional so unknown ones stay empty for the driver.
struct ExtractedLoadFields: Equatable, Sendable {
    var rate: Double?
    var miles: Double?
    var loadId: String?
    var pickup: String?
    var delivery: String?
    var date: ParserDay?
}

/// Layout-tolerant extraction for rate confirmations and load-board text (pdftotext -layout, OCR, chat). Port of
/// Android `RateConTextExtractor`: money by label tier, never from penalty/insurance/per-mile/fee lines; miles
/// ignore deadhead and per-mile rates; the load id must contain a digit; stops come from section headers.
enum RateConTextExtractor {

    private static let perMile = Rx(
        "\\(?\\$?\\s*\\d+(?:\\.\\d+)?\\s*(?:/\\s*mi(?:les?)?|per\\s*mile)(?:\\s*loaded)?\\)?"
    )

    static func extract(_ raw: String) -> ExtractedLoadFields {
        let lines = repairOcrMoney(raw).components(separatedBy: "\n").map { trimEnd($0) }
        let places = firstAndLastPlace(raw)
        return ExtractedLoadFields(
            rate: findRate(lines.map { perMile.replacing(in: $0, with: " ") }),
            miles: findMiles(lines),
            loadId: findLoadId(raw),
            pickup: findStop(lines, pickup: true) ?? places.first,
            delivery: findStop(lines, pickup: false) ?? places.last
        )
    }

    private static func trimEnd(_ line: String) -> String {
        var line = line
        while let last = line.last, last.isWhitespace { line.removeLast() }
        return line
    }

    // MARK: - Money

    private static let amount = Rx("\\$?\\s*(\\d{1,3}(?:,\\d{3})+(?:\\.\\d{1,2})?|\\d+(?:\\.\\d{1,2})?)")
    private static let badMoneyLine = Rx(
        "no\\s+update|photo|chargeback|cancel|lumper|штраф|multa|shtraf|jarima|insurance|liabil|cargo|\\bvalue\\b|" +
            "\\bfine[ds]?\\b|penalt|\\blate\\b|deduct|reduc|\\bfee\\b|advance|" +
            "quick\\s*pay|detention|tonu|\\bper\\s*(?:hour|hr|day|occurrence|every|stop)|/\\s*(?:hr|day)|deadhead|" +
            "incentive|bonus|reserve|balance|discount|factor|\\bmax|\\bcap\\b|limit|up to|\\beach\\b|\\bnet\\s*\\d|" +
            "subtotal|weight|wgt|phone|\\bfax\\b|\\bmc\\b|\\bdot\\b|zip|\\bpo\\b|\\bbol\\b|\\bpage\\b|" +
            "pallet|pieces|count|previous\\s+rate|prior\\s+rate|original\\s+rate|old\\s+rate|superseded"
    )
    private static let totalLabel = Rx(
        "(?<![a-z])t[o0]ta[li1|](?!\\s*(?:weight|wt|wgt|mi\\b|miles|stops|pieces|pallets|count|distance))|" +
            "carrier\\s*(?:freight\\s*)?(?:pay|total)|agreed|all[\\s-]?in|payout|net\\s*pay|estimated\\s*rate|" +
            "gross\\s*pay|\\bstavka|ставка|рейт|цена"
    )
    private static let rateLabel = Rx(
        "\\brates?\\b|line\\s*-?\\s*haul|flat\\s*rate|base\\s*rate|freight\\s*(?:charges|pay)|\\bpay\\b|" +
            "\\bamount\\b|\\$\\s*\\d[\\d,]*\\.?\\d*\\s*(?:usd|dollars)"
    )
    private static let moneyWord = Rx("rate|total|pay|amount")
    private static let itemLabel = Rx(
        "line\\s*-?\\s*haul|flat\\s*rate|base\\s*rate|fuel|\\bfsc\\b|surcharge|accessorial"
    )
    private static let minRate = 100.0
    private static let maxRate = 35_000.0
    private static let fiveThousands = 50_000.0

    private static func number(_ text: String) -> Double? { Double(text.replacingOccurrences(of: ",", with: "")) }

    private static func amountsOn(_ line: String, itemSum: Double = 0) -> [Double] {
        let hits = amount.matches(in: line).compactMap { m -> (value: Double, dollar: Bool)? in
            guard let parsed = number(m.groupOrEmpty(1)) else { return nil }
            let whole = String(line[m.range])
            // OCR reads "$" as "5" ("51,850" for "$1,850"): checked against the itemised lines before the cap.
            let value = leadingFiveFix(parsed, itemSum: itemSum)
            let ok = whole.contains("$") || m.groupOrEmpty(1).contains(".") || moneyWord.containsMatch(in: line)
            return (minRate...maxRate).contains(value) && ok ? (value, whole.contains("$")) : nil
        }
        // "Total Rate: $1,275.00   Miles: 360": a dollar amount beats bare numbers from the other column.
        let dollars = hits.filter(\.dollar)
        return (dollars.isEmpty ? hits : dollars).map(\.value)
    }

    private static let previousLabel = Rx("previous\\s+rate|prior\\s+rate|original\\s+rate|old\\s+rate|superseded")
    private static let revisedLabel = Rx("(?:revised|amended|updated|new)\\s+(?:total\\s+)?(?:rate|pay|amount)")

    /// The explicit total, the itemised amounts (linehaul, fuel, ...), and the old/new pair of a revised confirmation.
    static func rateBreakdown(_ raw: String)
        -> (total: Double?, items: [Double], previous: [Double], revised: Double?) {
        let lines = repairOcrMoney(raw).components(separatedBy: "\n").map { trimEnd($0) }
            .map { perMile.replacing(in: $0, with: " ") }
        let good = lines.filter { !badMoneyLine.containsMatch(in: $0) }
        let itemSum = itemisedSum(lines)
        let totals = good.filter { totalLabel.containsMatch(in: $0) }
            .compactMap { amountsOn($0, itemSum: itemSum).last }
        let items = good.filter { itemLabel.containsMatch(in: $0) && !totalLabel.containsMatch(in: $0) }
            .compactMap { amountsOn($0).last }
        let previous = lines.filter { previousLabel.containsMatch(in: $0) }.compactMap { amountsOn($0).last }
        let revised = lines.filter { revisedLabel.containsMatch(in: $0) && !previousLabel.containsMatch(in: $0) }
            .compactMap { amountsOn($0).last }.last
        return (totals.isEmpty ? nil : mostCommonThenMax(totals), items, previous, revised)
    }

    private static func leadingFiveFix(_ value: Double, itemSum: Double) -> Double {
        let without = value - fiveThousands
        let looksFive = (fiveThousands...(fiveThousands + maxRate)).contains(value) && without >= minRate
        return looksFive && itemSum > 0 && abs(without - itemSum) <= 0.5 ? without : value
    }

    private static func itemisedSum(_ lines: [String]) -> Double {
        lines.filter {
            itemLabel.containsMatch(in: $0) && !totalLabel.containsMatch(in: $0) && !badMoneyLine.containsMatch(in: $0)
        }.reduce(0) { sum, line in
            sum + (amount.matches(in: line).compactMap { number($0.groupOrEmpty(1)) }.last ?? 0)
        }
    }

    private static let ocrMoneyToken = Rx("(?<![A-Za-z0-9])[S§$]\\s?[0-9OolIBZ][0-9OolIBZ,.]*", options: [])
    private static let ocrDigits: [Character: Character] = ["O": "0", "o": "0", "l": "1", "I": "1", "B": "8", "Z": "2"]

    /// `S1,75O.OO` -> `$1,750.00`: a leading S/§ and look-alike letters inside an amount token.
    static func repairOcrMoney(_ raw: String) -> String {
        var out = raw
        for m in ocrMoneyToken.matches(in: raw).reversed() {
            let token = String(raw[m.range])
            let body = String(token.dropFirst()).trimmingCharacters(in: .whitespaces)
            let fixed = String(body.map { ocrDigits[$0] ?? $0 })
            let digitsBefore = body.filter(\.isNumber).count
            guard fixed.contains(where: \.isNumber), fixed.filter(\.isNumber).count >= digitsBefore,
                  let range = out.range(of: token, options: .backwards, range: out.startIndex..<out.endIndex)
            else { continue }
            out.replaceSubrange(range, with: "$" + fixed)
        }
        return out
    }

    private static func findRate(_ lines: [String]) -> Double? {
        let good = lines.filter { !badMoneyLine.containsMatch(in: $0) }
        let itemSum = itemisedSum(lines)
        let totals = good.filter { totalLabel.containsMatch(in: $0) }
            .compactMap { amountsOn($0, itemSum: itemSum).last }
        if !totals.isEmpty { return mostCommonThenMax(totals) }
        let labeled = good.filter { rateLabel.containsMatch(in: $0) }.compactMap { amountsOn($0).last }
        if let first = labeled.first { return first }
        return good.flatMap { line in
            amount.matches(in: line).filter { line[$0.range].contains("$") }.compactMap { number($0.groupOrEmpty(1)) }
        }.filter { (minRate...maxRate).contains($0) }.max()
    }

    private static func mostCommonThenMax(_ values: [Double]) -> Double {
        let counts = Dictionary(grouping: values, by: { $0 }).mapValues(\.count)
        return counts.max { lhs, rhs in lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value < rhs.value }?.key ?? 0
    }

    // MARK: - Miles

    private static let badMilesLine = Rx("deadhead|total\\s*mi\\b|empty|per\\s*mile|/\\s*mi\\b|\\bx\\s*\\.?\\d")
    private static let milesLabeled = Rx(
        "(?:loaded\\s*mi(?:les)?|distance|mileage|miles?)\\s*[:\\-]?\\s*(\\d[\\d,]*\\.?\\d*)"
    )
    private static let milesSuffix = Rx("(?<![\\d$.,/])(\\d[\\d,]*\\.?\\d*)\\s*(?:loaded\\s*)?mi(?:les)?\\b")

    private static func findMiles(_ lines: [String]) -> Double? {
        let good = lines.filter { !badMilesLine.containsMatch(in: $0) }
        for regex in [milesLabeled, milesSuffix] {
            for line in good {
                if let hit = regex.matches(in: line).compactMap({ number($0.groupOrEmpty(1)) })
                    .first(where: { (20...5_000).contains($0) }) {
                    return hit
                }
            }
        }
        return nil
    }

    // MARK: - Load id

    private static let idGroup = "([A-Z0-9][A-Z0-9\\-]{3,19})"
    private static let idPatterns = [
        Rx("Trip\\s*ID\\s*[:\\s]*(T-[A-Z0-9]+)"),
        Rx("load\\s*(?:confirmation\\s*)?(?:number|no\\.?|#|id)?[\\s:#\\-]*\(idGroup)"),
        Rx("(?:trip|tour|order|confirmation|shipment|pro|movement)\\s*(?:id|number|no\\.?|#)?[\\s:#\\-]*\(idGroup)"),
        Rx("(?:VRID|PO|BOL|ref(?:erence)?)\\s*(?:number|no\\.?|#)?[\\s:#\\-]*\(idGroup)"),
    ]
    private static let idAbove = Rx(
        "(?m)^\\s*([A-Z0-9][A-Z0-9\\-]{3,19})\\s*\\n\\s*(?:trip|load|order)\\s*(?:number|no\\.?|#|id)\\b"
    )

    private static func findLoadId(_ text: String) -> String? {
        if let above = idAbove.firstMatch(in: text)?.group(1), above.contains(where: \.isNumber) {
            return above.uppercased()
        }
        for pattern in idPatterns {
            let hit = pattern.matches(in: text).compactMap { $0.group(1)?.uppercased() }
                .first { id in id.filter(\.isNumber).count >= 3 }
            if let hit { return hit }
        }
        return nil
    }

    // MARK: - Stops

    private static let pickupHeader = Rx(
        "^\\W*(?:\\d+\\W+)?(?:shipper|pick[\\s-]*ups?\\b|pu\\b|p/u|pick\\b|origin|loading|" +
            "stop\\s*\\d+\\s*[:\\-]?\\s*pick)"
    )
    private static let deliveryHeader = Rx(
        "^\\W*(?:\\d+\\W+)?(?:consignee|receiver|deliver(?:y|ies)|drop\\b|del\\b|destination|unloading|" +
            "final\\W*deliv|" +
            "stop\\s*\\d+\\s*[:\\-]?\\s*deliv)"
    )
    private static let cityStateZip = Rx(
        "(\(CityLetters.anyWord)(?: \(CityLetters.anyWord)){0,2}),? ([A-Z]{2})\\s+" +
            "(\\d{5}(?:-\\d{4})?|[A-Z]\\d[A-Z]\\s?\\d[A-Z]\\d)\\b",
        options: []
    )
    private static let cityComma = Rx(
        "(\(CityLetters.anyWord)(?: \(CityLetters.anyWord)){0,2}), ?([A-Z]{2})\\b", options: []
    )
    private static let window = 14

    private static func cityStateOn(_ line: String) -> String? {
        for regex in [cityStateZip, cityComma] {
            if let m = regex.matches(in: line).first(where: { StateCodes.all.contains($0.groupOrEmpty(2)) }) {
                return "\(m.groupOrEmpty(1)), \(m.groupOrEmpty(2))"
            }
        }
        return nil
    }

    private static func findStop(_ lines: [String], pickup: Bool) -> String? {
        let header = pickup ? pickupHeader : deliveryHeader
        let other = pickup ? deliveryHeader : pickupHeader
        let starts = lines.indices.filter { header.containsMatch(in: lines[$0]) || other.containsMatch(in: lines[$0]) }
        let rows = starts.filter { header.containsMatch(in: lines[$0]) }.map { i -> [String] in
            let next = starts.first(where: { $0 > i }) ?? lines.count
            let end = min(lines.count, i + window, next)
            return (i..<end).compactMap { cityStateOn(lines[$0]) }
        }.filter { !$0.isEmpty }
        return pickup ? rows.first?.first : rows.last?.last
    }

    /// First and last `City, ST ZIP` in reading order: the fallback when no section header exists. The broker's
    /// own header/footer address is skipped when two other cities remain.
    static func firstAndLastPlace(_ raw: String) -> (first: String?, last: String?) {
        let places = BrokerAddressLines.preferNonBroker(raw, placesInOrder)
        return (places.first, places.count > 1 ? places.last : nil)
    }

    private static func placesInOrder(_ raw: String) -> [String] {
        var places: [String] = []
        for line in raw.components(separatedBy: "\n") {
            for m in cityStateZip.matches(in: line) where StateCodes.all.contains(m.groupOrEmpty(2)) {
                let place = "\(m.groupOrEmpty(1)), \(m.groupOrEmpty(2))"
                if !places.contains(place) { places.append(place) }
            }
        }
        return places
    }
}

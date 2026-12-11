import Foundation

/// Short dispatcher chat messages (EN / RU / ES / UZ): "PU: Laredo TX ... DEL: Memphis TN ... 2400 all in (~990 mi)".
/// Port of Android `ChatLoadParser`. Penalty/fine/lumper amounts and deadline clauses are removed before reading;
/// `nil` when the text does not look like a chat load.
enum ChatLoadParser {
    private static let maxChatLength = 1500

    private static func words(_ list: [String]) -> String { list.joined(separator: "|") }

    private static let pickupKey = "(?:\(words(LoadSynonyms.pickup))|de(?=\\s*:))"
    private static let deliveryKey = "(?:\(words(LoadSynonyms.delivery))|para(?=\\s*:))"
    private static let anyKey = Rx("(?<![\\p{L}\\p{N}])(?:(\(pickupKey))|(\(deliveryKey)))(?![\\p{L}])")
    private static let money = "(?:\\$\\s*)?\\d[\\d,]*(?:\\.\\d{1,2})?(?:\\s*\\$)?"
    private static let penaltyClause = Rx(
        "(?:(?:\(words(LoadSynonyms.penalty)))\\W{0,3}\(money)|\(money)\\s*(?:\(words(LoadSynonyms.penalty))))"
    )
    private static let deadlineClause = Rx(
        "(?:(?<![\\p{L}])(?:\(words(LoadSynonyms.deadline)))\\s*\\d{1,2}(?::\\d{2})?\\s*(?:am|pm)?|" +
            "\\d{1,2}:\\d{2}\\s*gacha)"
    )
    private static let documentMarkers = Rx(
        "confirmation|\\bcharges\\b|line\\s*haul|surcharge|special instructions|\\bcarrier\\b|dispatch sheet|" +
            "consignee|shipper|invoice|terms"
    )

    /// Short and free of rate-confirmation vocabulary: a dispatcher message, not a document.
    static func looksLikeChat(_ raw: String) -> Bool {
        raw.count <= maxChatLength && !documentMarkers.containsMatch(in: raw)
    }

    static func extract(_ raw: String, today: ParserDay? = nil) -> ExtractedLoadFields? {
        guard looksLikeChat(raw) else { return nil }
        let latin = CyrillicCities.toLatin(raw)
        let text = deadlineClause.replacing(in: penaltyClause.replacing(in: latin, with: " "), with: " ")
        let (pickup, delivery) = stops(text)
        let fields = ExtractedLoadFields(
            rate: findRate(text), miles: findMiles(text), loadId: findLoadId(text),
            pickup: pickup, delivery: delivery, date: today.flatMap { findDate(text, today: $0) }
        )
        let found = [fields.rate != nil, fields.miles != nil, fields.loadId != nil, pickup != nil, delivery != nil]
        return found.filter { $0 }.count >= 2 ? fields : nil
    }

    // MARK: - Money

    private static let labelThenAmount = Rx(
        "(?<![\\p{L}])(?:\(words(LoadSynonyms.rate)))[\\t :=\\-]{0,3}" +
            "(?:(?:\\$\\s*)(\\d[\\d,]*(?:\\.\\d{1,2})?)|(\\d[\\d,]*(?:\\.\\d{1,2})?)\\s*\\$)"
    )
    private static let amountThenLabel = Rx(
        "(?:\\$\\s*)?(\\d[\\d,]*(?:\\.\\d{1,2})?)\\s*\\$?\\s*" +
            "(?:all[\\s-]?in|алл\\s*ин|flat|флэт|флет|баксов|total|todo incluido|rate|usd)(?![\\p{L}])"
    )

    private static func amountOrNil(_ value: String?) -> Double? {
        guard let value, let number = Double(value.replacingOccurrences(of: ",", with: "")) else { return nil }
        return (100...35_000).contains(number) ? number : nil
    }

    /// `рейт 3370`, `narx 2100`: a rate label straight before a number with no `$`, on the same line.
    private static let labelThenBareAmount = Rx(
        "(?<![\\p{L}])(?:\(words(LoadSynonyms.rate)))[\\t :=\\-]{0,3}(\\d[\\d,]*(?:\\.\\d{1,2})?)" +
            "(?![\\d,./:]|\\s*(?:mi|mil|miles?|миль|мил|lbs?|k\\b|%))"
    )
    /// `SAV GA > KIN TN 12/18 2250 1506mi`: one bare amount on a route line that also states miles.
    private static let bareAmount = Rx(
        "(?<![\\d/.:$#,\\-])(\\d{3,5}(?:\\.\\d{2})?)(?![\\d/:.,]|\\s*(?:mi|mil|miles?|миль|мил|lbs?|k\\b|%|am|pm))"
    )

    private static func bareRouteRate(_ text: String) -> Double? {
        let routeLines = text.components(separatedBy: "\n")
            .filter { milesRegex.containsMatch(in: $0) && placesIn($0).count >= 2 }
        for line in routeLines {
            let amounts = bareAmount.matches(in: line).compactMap { amountOrNil($0.group(1)) }
            if amounts.count == 1 { return amounts[0] }
        }
        return nil
    }

    private static func findRate(_ text: String) -> Double? {
        labelThenAmount.matches(in: text).lazy.compactMap { amountOrNil($0.group(1) ?? $0.group(2)) }.first
            ?? amountThenLabel.matches(in: text).lazy.compactMap { amountOrNil($0.group(1)) }.first
            ?? labelThenBareAmount.matches(in: text).lazy.compactMap { amountOrNil($0.group(1)) }.first
            ?? bareRouteRate(text)
    }

    // MARK: - Miles

    private static let milesRegex = Rx(
        "(\\d[\\d,]*(?:\\.\\d+)?)\\s*(?:mill?as|miles?|mil|mi|миль|мили|мил)(?![\\p{L}])"
    )
    private static let deadhead = Rx("(?<![\\p{L}\\p{N}])(?:\(words(LoadSynonyms.deadhead)))(?![\\p{L}])")

    private static func findMiles(_ text: String) -> Double? {
        for m in milesRegex.matches(in: text) {
            let start = text.index(m.range.lowerBound, offsetBy: -24, limitedBy: text.startIndex) ?? text.startIndex
            let before = String(text[start..<m.range.lowerBound])
            guard let miles = Double(m.groupOrEmpty(1).replacingOccurrences(of: ",", with: "")),
                  (20...5_000).contains(miles), !deadhead.containsMatch(in: before) else { continue }
            return miles
        }
        return nil
    }

    // MARK: - Load id

    private static let idGroup = "([A-Z0-9][A-Z0-9\\-]{3,19})"
    private static let idPatterns = [
        Rx("VRID\\s*[:#]?\\s*\(idGroup)"),
        Rx("(?<![\\p{L}])(?:load|груз|carga|yuk|trip)\\s*#\\s*\(idGroup)"),
        Rx("(?<![\\p{L}])PU\\s*#\\s*\(idGroup)"),
    ]

    private static func findLoadId(_ text: String) -> String? {
        for regex in idPatterns {
            if let id = regex.matches(in: text).compactMap({ $0.group(1)?.uppercased() })
                .first(where: { $0.contains(where: \.isNumber) }) {
                return id
            }
        }
        return nil
    }

    // MARK: - Date and stops

    /// Text after each label up to the next label or line end.
    private static func segments(_ text: String) -> [(pickup: Bool, label: Range<String.Index>, body: String)] {
        let keys = anyKey.matches(in: text)
        return keys.enumerated().map { index, key in
            let lineEnd = text[key.range.upperBound...].firstIndex(of: "\n") ?? text.endIndex
            let nextKey = index + 1 < keys.count ? keys[index + 1].range.lowerBound : lineEnd
            let end = min(lineEnd, nextKey)
            let body = key.range.upperBound < end ? String(text[key.range.upperBound..<end]) : ""
            return (key.groups.count > 1 && key.groups[1] != nil, key.range, body)
        }
    }

    private static func findDate(_ text: String, today: ParserDay) -> ParserDay? {
        for segment in segments(text) where segment.pickup {
            let labelled = String(text[segment.label]) + segment.body
            if let date = MultilingualDate.extract(labelled, today: today, doc: text) { return date }
        }
        return MultilingualDate.extract(text, today: today)
    }

    private static let place = Rx(
        "(?<![\(CityLetters.lo)0-9])((?:\(CityLetters.capWord) +){0,3}?\(CityLetters.capWord))(?:, ?| +)([A-Z]{2})" +
            "(?![\(CityLetters.lo)])",
        options: []
    )
    private static let arrow = Rx("\\s*(?:->|→|—>|=>|➡️?)\\s*")

    /// "Load ID", "Trip OK", "Tour ID", "All IN": a label followed by a word that happens to be a
    /// state or province code. Port of Android #651.
    private static let labelWords: Set<String> = [
        "load", "trip", "rate", "order", "ref", "reply", "pickup", "delivery",
        "cargo", "total", "per", "net", "gross", "pay", "miles", "eta", "apt", "bol", "pod", "id",
        "tour", "block", "stop", "driver", "truck", "trailer", "unit", "all", "check", "status", "docs",
        "weight", "deliver", "arrive", "drop", "call", "text", "send", "pu", "del", "flat",
        "груз", "рейс", "ставка", "заказ", "оплата", "загрузка", "выгрузка", "погрузка", "доставка",
        "номер", "стоп", "трак",
    ]

    /// A label in front of a city (`Pickup Dallas TX`, `Load Chicago IL`) is dropped and the city kept.
    /// A place whose last word is a label (`Total Miles OR`) is not a place. `Miles City, MT` is.
    private static func cityWithoutLabels(_ raw: String) -> String? {
        var words = raw.split(separator: " ").map(String.init)
        while let first = words.first, words.count > 1, letters(first) != "miles", labelWords.contains(letters(first)) {
            words.removeFirst()
        }
        guard let last = words.last, !letters(last).isEmpty, !labelWords.contains(letters(last)) else { return nil }
        return words.joined(separator: " ")
    }

    /// Lowercased letters only, in any script: `Montréal` stays one word and `Даллас` is not empty.
    private static func letters(_ word: String) -> String {
        String(word.lowercased().filter(\.isLetter))
    }

    private static func placesIn(_ segment: String) -> [String] {
        place.matches(in: segment).compactMap { match in
            guard StateCodes.all.contains(match.groupOrEmpty(2)),
                  let city = cityWithoutLabels(match.groupOrEmpty(1)) else { return nil }
            return "\(city), \(match.groupOrEmpty(2))"
        }
    }

    private static func stops(_ text: String) -> (String?, String?) {
        var pickups: [String] = []
        var deliveries: [String] = []
        for segment in segments(text) {
            if segment.pickup { pickups += placesIn(segment.body) } else { deliveries += placesIn(segment.body) }
        }
        var pickup = pickups.first
        var delivery = deliveries.last
        if pickup == nil || delivery == nil {
            var all: [String] = []
            for item in placesIn(text) where !all.contains(item) { all.append(item) }
            let arrowPair = text.components(separatedBy: "\n").lazy.compactMap { line -> (String, String)? in
                let marked = arrow.replacing(in: line, with: "\u{1F}")
                let sides = marked.components(separatedBy: "\u{1F}")
                guard sides.count >= 2, let from = placesIn(sides[0]).last, let to = placesIn(sides[1]).first
                else { return nil }
                return (from, to)
            }.first
            pickup = pickup ?? arrowPair?.0 ?? all.first
            delivery = delivery ?? arrowPair?.1 ?? all.last.flatMap { $0 == pickup ? nil : $0 }
        }
        return (pickup, delivery)
    }
}

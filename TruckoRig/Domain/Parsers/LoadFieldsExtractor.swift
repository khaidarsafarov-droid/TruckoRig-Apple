import Foundation

/// The best field-by-field reading of a pasted load, for forms and bot replies that must work with partial data.
public struct LoadFields: Equatable, Sendable {
    public var tripId: String = ""
    public var rate: Double = 0
    public var miles: Double = 0
    public var pointA: String = ""
    public var pointB: String = ""
    public var date: Date?

    public init(tripId: String = "", rate: Double = 0, miles: Double = 0, pointA: String = "", pointB: String = "",
                date: Date? = nil) {
        self.tripId = tripId
        self.rate = rate
        self.miles = miles
        self.pointA = pointA
        self.pointB = pointB
        self.date = date
    }

    /// A usable rate plus both ends of the trip: nothing left to ask the driver for.
    public var isComplete: Bool { rate > 0 && !pointA.isEmpty && !pointB.isEmpty }
    public var isEmpty: Bool { tripId.isEmpty && rate <= 0 && miles <= 0 && pointA.isEmpty && pointB.isEmpty }
    var hasValidPlaces: Bool { LoadFields.isPlace(pointA) && LoadFields.isPlace(pointB) }

    /// Keeps this draft's values and takes `other`'s only where this one is blank.
    func fillingBlanks(from other: LoadFields) -> LoadFields {
        LoadFields(
            tripId: tripId.isEmpty ? other.tripId : tripId,
            rate: rate > 0 ? rate : other.rate,
            miles: miles > 0 ? miles : other.miles,
            pointA: pointA.isEmpty ? other.pointA : pointA,
            pointB: pointB.isEmpty ? other.pointB : pointB,
            date: date ?? other.date
        )
    }

    /// Blanks values that are clearly not what the field means (a time as a city, $2 as a rate, a made-up id).
    func droppingImplausible() -> LoadFields {
        var copy = self
        let madeUp = !tripId.contains(where: \.isNumber) || LoadFields.generatedId.containsMatch(in: tripId)
        if !tripId.isEmpty && madeUp {
            copy.tripId = ""
        }
        if rate < 50 { copy.rate = 0 }
        if LoadFields.timeLike.containsMatch(in: pointA) { copy.pointA = "" }
        if LoadFields.timeLike.containsMatch(in: pointB) { copy.pointB = "" }
        return copy
    }

    /// The fields as a load the form and the repository understand.
    public func parsedLoad(raw: String) -> ParsedLoad {
        var stops: [StopDraft] = []
        if !pointA.isEmpty { stops.append(LoadFields.stop(.pickup, pointA, number: 1)) }
        if !pointB.isEmpty { stops.append(LoadFields.stop(.delivery, pointB, number: stops.count + 1)) }
        return ParsedLoad(tripId: tripId, totalRate: rate, totalMiles: miles, date: date, stops: stops, rawMessage: raw)
    }

    public init(_ load: ParsedLoad) {
        self.init(tripId: load.tripId, rate: load.totalRate, miles: load.totalMiles, pointA: load.pointA,
                  pointB: load.pointB, date: load.date)
    }

    init(_ fields: ExtractedLoadFields, timeZone: TimeZone = .current) {
        self.init(tripId: fields.loadId ?? "", rate: fields.rate ?? 0, miles: fields.miles ?? 0,
                  pointA: fields.pickup ?? "", pointB: fields.delivery ?? "",
                  date: fields.date?.date(timeZone: timeZone))
    }

    private static func stop(_ type: StopType, _ place: String, number: Int) -> StopDraft {
        let parts = place.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let state = parts.count > 1 ? String(parts[1].prefix(2)).uppercased() : ""
        return StopDraft(type: type, stopNumber: number, fullAddress: place, city: parts.first ?? place, state: state)
    }

    // MARK: - Place checks (same rules as Android LoadDraftFields)

    private static let generatedId = Rx("^(?:M-\\d{8}-[A-F0-9]{6}|T-1\\d{9})$")
    private static let timeLike = Rx("\\d{1,2}:\\d{2}|^\\d+\\s|\\s{3,}|\\*|@", options: [])
    private static let cityState = Rx(
        "[\(CityLetters.lo)][\(CityLetters.lo).'\\- ]*,?\\s+([A-Z]{2})\\b(?:\\s+\\d{5}(?:-\\d{4})?)?\\s*$", options: []
    )
    private static let plainPlace = Rx("^\(CityLetters.capWord)(?: \(CityLetters.capWord)){0,2}$", options: [])
    private static let facilityWord = Rx(
        "billing|facility|plant|distribution|warehouse|reduced|center|\\binc\\b|llc|logistics|broker|sees|" +
            "storage|grocer|\\bfoods?\\b"
    )

    /// True when `value` looks like a city (optionally with state/ZIP), not a facility or label.
    static func isPlace(_ value: String) -> Bool {
        let v = value.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty else { return false }
        // "Prairie Grain Co, SA" is a facility cut at its first comma: SA is no state or province.
        let cityShaped = cityState.firstMatch(in: v).map { StateCodes.all.contains($0.groupOrEmpty(1)) } ?? false
        let shaped = cityShaped || plainPlace.containsMatch(in: v)
        return shaped && !facilityWord.containsMatch(in: v)
    }
}

/// Runs the existing parsers AND the newer text schemes, like Android `MessageParseService.extractLoadFields`:
/// a complete, valid answer from the existing parsers is kept as is (others only fill blanks); otherwise the most
/// complete valid value per field wins, and a real "City, ST" beats a facility/billing name.
public enum LoadFieldsExtractor {
    public static func extract(_ text: String, reference: Date = Date(), timeZone: TimeZone = .current) -> LoadFields {
        let text = ParserInput.prepare(text)
        let normalized = StyledTextNormalizer.normalize(text)
        let ranked = InboundLoadParser.parseAll(text, reference: reference).first.map(LoadFields.init)
        // A Relay "draft" with neither a trip id nor a stop is only a stray number, not a Relay text.
        let relay = LoadMessageParser.parseDrafts(text, reference: reference).first.map(LoadFields.init)
            .flatMap { $0.tripId.isEmpty && $0.pointA.isEmpty && $0.pointB.isEmpty ? nil : $0 }
        let today = ParserDay(reference, timeZone: timeZone)
        let pickupDay = PickupDateFinder.find(normalized, today: today)
        let chat = relay == nil
            ? ChatLoadParser.extract(normalized, today: today).map { LoadFields($0, timeZone: timeZone) } : nil
        let generic = LoadFields(RateConTextExtractor.extract(normalized), timeZone: timeZone)
        let stops = StopBlockExtractor.extract(normalized)
            .map { LoadFields(pointA: $0.pickup ?? "", pointB: $0.delivery ?? "") }
        // A ranked draft with no real pickup/delivery was read from a damaged text: its numbers rank after the
        // generic reader's, which weighs the labelled totals.
        let rankedFirst = ranked.map { $0.droppingImplausible().hasValidPlaces } ?? false
        let structured = StructuredLoadParser.extract(text).map { LoadFields($0, timeZone: timeZone) }
        let ordered = rankedFirst
            ? [structured, relay, chat, ranked, stops, generic] : [structured, relay, chat, stops, generic, ranked]
        let others = ordered.compactMap { $0?.droppingImplausible() }
        if var existing = ranked?.droppingImplausible(), existing.isComplete, existing.hasValidPlaces {
            // The existing reader took one line item (linehaul) while the text states a larger explicit total.
            let money = RateConTextExtractor.rateBreakdown(normalized)
            if let total = money.total, total > existing.rate, money.items.contains(existing.rate) {
                existing.rate = total
            }
            // A revised confirmation lists the old rate too: the revised one is what the driver is paid.
            if let revised = money.revised, money.previous.contains(existing.rate) { existing.rate = revised }
            var filled = others.reduce(existing) { $0.fillingBlanks(from: $1) }
            // The first pickup stop's date beats a header / issue / agreement date.
            if let day = pickupDay?.date(timeZone: timeZone) ?? chat?.date { filled.date = day }
            return withSignals(filled, normalized)
        }
        guard var best = others.first else { return LoadFields() }
        for next in others.dropFirst() { best = best.fillingBlanks(from: next) }
        let placeOrder = [structured, relay, chat, stops].compactMap { $0?.droppingImplausible() } + others
        if let a = placeOrder.first(where: { LoadFields.isPlace($0.pointA) })?.pointA { best.pointA = a }
        if let b = placeOrder.first(where: { LoadFields.isPlace($0.pointB) })?.pointB { best.pointB = b }
        if let day = pickupDay?.date(timeZone: timeZone) ?? chat?.date { best.date = day }
        return withSignals(best, normalized)
    }

    /// Unambiguous signals on top of the merged draft (Android `MessageParseService.withSignals`): a revised /
    /// explicit total / currency-labelled rate, a missing id, miles that are really the rate or include deadhead, and
    /// the last delivery stop of a multi-stop rate con.
    private static func withSignals(_ draft: LoadFields, _ text: String) -> LoadFields {
        var out = draft
        if let rate = RateSignals.explicitRate(text) { out.rate = rate }
        if out.tripId.isEmpty, let id = IdMilesSignals.loadId(text) { out.tripId = id }
        if let miles = IdMilesSignals.miles(text), out.miles <= 0 || out.miles == out.rate || miles.loaded {
            out.miles = miles.value
        }
        if let last = LastDeliveryFinder.find(text) { out.pointB = last }
        if let first = LastDeliveryFinder.firstPickup(text) { out.pointA = first }
        return out
    }
}

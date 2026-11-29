import Foundation

/// Reads the parts of a load text that the flat form fields cannot hold: the full stop list (with Relay hub codes,
/// street, zip, date and time window per stop), reference numbers (PU#/BOL#/PO#/Appt#), weight and equipment.
public enum LoadDetailsExtractor {

    public static func extract(_ text: String, fields: LoadFields = LoadFields(), reference: Date = Date(),
                               timeZone: TimeZone = .current) -> LoadDetails {
        var details = LoadDetails()
        let year = ParserDay(reference, timeZone: timeZone).year
        details.references = references(in: text)
        details.weightLbs = weight(in: text)
        details.equipment = equipment(in: text)
        let listed = stops(in: text, year: year)
        details.stops = listed.stops
        if listed.deliveryBeforePickup { details.warnings.insert(.deliveryBeforePickup) }
        if details.stops.isEmpty { details.stops = fallbackStops(text, fields, year: year) }
        if let pu = details.references.pickupNumber, !pu.isEmpty, fields.tripId.uppercased() == pu {
            details.warnings.insert(.pickupNumberUsedAsId)
        }
        return details
    }

    // MARK: - References

    private static let idGroup = "([A-Z0-9][A-Z0-9\\-]{2,19})"
    private static let pickupNumber = Rx(
        "(?<![\\p{L}])(?:PU|P/U|pick[\\s-]?up)\\s*(?:#|no\\.?|number)\\s*:?\\s*\(idGroup)"
    )
    private static let bolNumber = Rx("(?<![\\p{L}])BOL\\s*(?:#|no\\.?|number)?\\s*:?\\s*\(idGroup)")
    private static let poNumber = Rx("(?<![\\p{L}])PO\\s*(?:#|no\\.?|number)?\\s*:?\\s*\(idGroup)")
    private static let apptNumber = Rx(
        "(?<![\\p{L}])(?:appt|appointment)\\s*(?:#|no\\.?|number|id)\\s*:?\\s*\(idGroup)"
    )

    private static func reference(_ regex: Rx, in text: String) -> String? {
        regex.matches(in: text).compactMap { $0.group(1)?.uppercased() }.first { $0.contains(where: \.isNumber) }
    }

    static func references(in text: String) -> LoadReferences {
        LoadReferences(pickupNumber: reference(pickupNumber, in: text), bolNumber: reference(bolNumber, in: text),
                       poNumber: reference(poNumber, in: text), apptNumber: reference(apptNumber, in: text))
    }

    // MARK: - Weight and equipment

    private static let weightLbs = Rx("(?<![\\d.,$])(\\d{1,3}(?:,\\d{3})+|\\d{4,6})\\s*(?:lbs?\\b|pounds?\\b)")
    private static let weightLabel = Rx("(?:weight|вес|peso|og'irligi)\\s*:?\\s*(\\d{1,3}(?:,\\d{3})+|\\d{3,6})\\b")
    private static let weightK = Rx("(?<![\\d.,$])(\\d{2})\\s*[kк](?![\\p{L}])")

    static func weight(in text: String) -> Int? {
        for regex in [weightLbs, weightLabel] {
            if let hit = regex.firstMatch(in: text)?.groupOrEmpty(1).replacingOccurrences(of: ",", with: ""),
               let value = Int(hit), (500...150_000).contains(value) { return value }
        }
        if let hit = weightK.firstMatch(in: text), let thousands = Int(hit.groupOrEmpty(1)),
           (10...80).contains(thousands) {
            return thousands * 1_000
        }
        return nil
    }

    private static let reefer = Rx("reefer\\s*(-?\\d{1,2})\\s*°?\\s*F\\b")
    private static let equipmentList: [(Rx, String)] = [
        (Rx("\\breefer\\b|refrigerat|\\bреф(?:рижератор)?\\b"), "Reefer"),
        (Rx("power\\s*only"), "Power Only"),
        (Rx("flat\\s*bed"), "Flatbed"),
        (Rx("step\\s*deck"), "Step Deck"),
        (Rx("hot\\s*shot"), "Hotshot"),
        (Rx("(\\d{2})\\s*(?:ft|foot|feet|')\\s*(?:dry\\s*)?van"), "Van"),
        (Rx("dry\\s*van|драй\\s*ван"), "Dry Van"),
        (Rx("\\bvan\\b"), "Van"),
    ]

    static func equipment(in text: String) -> String? {
        if let temp = reefer.firstMatch(in: text)?.group(1) { return "Reefer \(temp)F" }
        for (regex, name) in equipmentList {
            guard let hit = regex.firstMatch(in: text) else { continue }
            if name == "Van", let feet = hit.group(1) { return "\(feet) ft Van" }
            return name
        }
        return nil
    }

    // MARK: - Stops

    private enum Header { case pickup, delivery, other }

    private static let pickupHeader = Rx(
        "^\\W*(?:\\d+\\W+)?(?:pu(?!\\s*#)\\b|p/u\\b|pick[\\s-]?ups?\\b(?!\\s*#)|origin\\b|shipper\\b|loading\\b|" +
            "carga\\b|recoge\\b|загрузка|забор|пикап|yuklash\\b|stop\\s*\\d+\\s*[:\\-]?\\s*pick)"
    )
    private static let deliveryHeader = Rx(
        "^\\W*(?:\\d+\\W+)?(?:del(?:ivery)?\\b(?!\\s*#)|drops?\\b|entregas?\\b|consignee\\b|receiver\\b|" +
            "destination\\b|" +
            "unloading\\b|выгрузка|доставка|tushirish\\b|stop\\s*\\d+\\s*[:\\-]?\\s*(?:drop|deliv))"
    )
    private static let otherHeader = Rx("^\\W*stop\\s*\\d+\\s*[:\\-]")
    /// `Pick-up Date:` / `Delivery Time:` lines carry the schedule of a stop listed elsewhere (DAT layout).
    private static let attribute = Rx(
        "^\\W*(?:pick[\\s-]?up|pu|origin|delivery|del|drop|destination)\\s*(?:date|time|window|appt)"
    )
    private static let labelStrip = Rx(
        "^\\W*(?:\\d+\\W+)?[\\p{L}/]+(?:\\s*\\d+)?(?:\\s*\\([A-Za-z]+\\))?\\s*[:\\-]\\s*"
    )
    private static let facility = Rx("(?<![A-Z0-9])([A-Z]{3}\\d{1,2})(?![A-Z0-9])", options: [])
    private static let place = Rx(
        "\\b(\(CityLetters.capWordOpt)(?: \(CityLetters.capWordOpt)){0,2}),?\\s+([A-Z]{2})\\b" +
            "(?:\\s*,?\\s*\\(?(\\d{5})(?:-\\d{4})?\\)?)?",
        options: []
    )
    private static let street = Rx(
        "\\b(\\d{1,6}\\s+[A-Za-z0-9.' ]+?\\s(?:St|Street|Rd|Road|Ave|Avenue|Blvd|Dr|Drive|Ln|Lane|Way|Hwy|" +
            "Pkwy|Ct|Court|Pl|Cir)\\b\\.?)",
        options: []
    )
    private static let facilityWord = Rx(
        "billing|facility|plant|distribution|warehouse|center|\\binc\\b|llc|logistics|broker|foods|grocers|parts|solar"
    )
    private static let segmentLimit = 6
    private static let stopLimit = 12

    private static func header(_ line: String) -> Header? {
        if attribute.containsMatch(in: line) { return nil }
        if pickupHeader.containsMatch(in: line) { return .pickup }
        if deliveryHeader.containsMatch(in: line) { return .delivery }
        return otherHeader.containsMatch(in: line) ? .other : nil
    }

    private struct Segment {
        let header: Header
        var lines: [String]
    }

    private static func segments(_ lines: [String]) -> [Segment] {
        var out: [Segment] = []
        for line in lines {
            if let kind = header(line) {
                out.append(Segment(header: kind, lines: [line]))
            } else if !out.isEmpty, out[out.count - 1].lines.count < segmentLimit,
                      !line.trimmingCharacters(in: .whitespaces).isEmpty, !attribute.containsMatch(in: line) {
                out[out.count - 1].lines.append(line)
            }
        }
        return out
    }

    private typealias CityHit = (city: String, state: String, zip: String?, range: Range<String.Index>)

    private static func cityOf(_ text: String) -> CityHit? {
        for hit in place.matches(in: text) {
            let state = hit.groupOrEmpty(2)
            guard StateCodes.all.contains(state) else { continue }
            var words = hit.groupOrEmpty(1).split(separator: " ").map(String.init)
            if let last = words.lastIndex(where: { facilityWord.containsMatch(in: $0) }), last < words.count - 1 {
                words = Array(words[(last + 1)...])
            }
            guard !words.isEmpty, !facilityWord.containsMatch(in: words.joined(separator: " ")) else { continue }
            return (words.joined(separator: " "), state, hit.group(3), hit.range)
        }
        return nil
    }

    private static func detail(_ segment: Segment, year: Int) -> StopDetail? {
        let joined = segment.lines.joined(separator: " ")
        let body = labelStrip.replacing(in: segment.lines[0], with: "")
            + " " + segment.lines.dropFirst().joined(separator: " ")
        guard let found = cityOf(body) else { return nil }
        var stop = StopDetail(city: found.city, state: found.state, zip: found.zip)
        let before = String(body[..<found.range.lowerBound])
        stop.facilityCode = facility.firstMatch(in: before)?.group(1)
        stop.street = street.firstMatch(in: body)?.group(1)
        let schedule = body[found.range.upperBound...]
        applyTime(StopTimeParser.parse(String(schedule), referenceYear: year), to: &stop)
        if stop.date == nil, stop.timeKind == nil {
            applyTime(StopTimeParser.parse(joined, referenceYear: year), to: &stop)
        }
        return stop
    }

    private static func applyTime(_ time: StopTimeParser.Result, to stop: inout StopDetail) {
        stop.date = time.date?.iso ?? stop.date
        stop.timeStart = time.start?.text ?? stop.timeStart
        stop.timeEnd = time.end?.text ?? stop.timeEnd
        stop.timeKind = time.kind ?? stop.timeKind
    }

    private static func stops(in text: String, year: Int) -> (stops: [StopDetail], deliveryBeforePickup: Bool) {
        let lines = text.components(separatedBy: "\n")
        var found: [(header: Header, stop: StopDetail)] = []
        for segment in segments(lines) {
            guard var stop = detail(segment, year: year) else { continue }
            if let previous = found.last, previous.stop.city == stop.city, previous.stop.state == stop.state,
               previous.stop.date == stop.date { continue }
            if stop.facilityCode == nil, segment.header == .other { stop.facilityCode = nil }
            found.append((segment.header, stop))
        }
        guard !found.isEmpty, found.count <= stopLimit else { return ([], false) }
        let firstDelivery = found.firstIndex { $0.header == .delivery }
        let firstPickup = found.firstIndex { $0.header == .pickup }
        var reordered = false
        if let d = firstDelivery, let p = firstPickup, d < p {
            found = found.filter { $0.header == .pickup } + found.filter { $0.header != .pickup }
            reordered = true
        }
        var stops = found.map(\.stop)
        applyAttributes(lines, to: &stops, headers: found.map(\.header), year: year)
        assignRoles(&stops, headers: found.map(\.header))
        return (stops, reordered)
    }

    private static func applyAttributes(_ lines: [String], to stops: inout [StopDetail], headers: [Header], year: Int) {
        for line in lines where attribute.containsMatch(in: line) {
            let isPickup = pickupHeader.containsMatch(in: line)
            let index = isPickup ? headers.firstIndex(of: .pickup) : headers.lastIndex(of: .delivery)
            guard let index else { continue }
            let value = labelStrip.replacing(in: line, with: "")
            var time = StopTimeParser.parse(value, referenceYear: year)
            if stops[index].date != nil { time.date = nil }
            if stops[index].timeKind != nil { time.kind = nil; time.start = nil; time.end = nil }
            applyTime(time, to: &stops[index])
        }
    }

    private static func assignRoles(_ stops: inout [StopDetail], headers: [Header]) {
        guard stops.count > 1 else {
            if let only = stops.first { stops[0].role = headers[0] == .delivery ? .delivery : .pickup; _ = only }
            return
        }
        for index in stops.indices { stops[index].role = .intermediate }
        stops[0].role = .pickup
        stops[stops.count - 1].role = .delivery
    }

    /// No stop headers in the text: build the two ends from the flat fields, with the windows the older reader finds.
    private static func fallbackStops(_ text: String, _ fields: LoadFields, year: Int) -> [StopDetail] {
        let windows = StopWindowParser.parse(text, referenceYear: year)
        func stop(_ role: StopRole, _ value: String, _ window: StopWindowParser.StopWindow?) -> StopDetail? {
            guard !value.isEmpty else { return nil }
            let parts = value.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            let state = parts.count > 1 ? String(parts[1].prefix(2)) : ""
            var out = StopDetail(role: role, city: parts.first ?? value, state: state)
            out.date = window?.date?.iso
            out.timeStart = window?.start?.text
            out.timeEnd = window?.end?.text
            out.timeKind = window.flatMap { $0.end != nil ? TimeKind.window : ($0.start != nil ? .exact : nil) }
            return out
        }
        let pickup = stop(.pickup, fields.pointA, windows.first { $0.role == .pickup })
        let delivery = stop(.delivery, fields.pointB, windows.last { $0.role == .delivery })
        return [pickup, delivery].compactMap { $0 }
    }
}

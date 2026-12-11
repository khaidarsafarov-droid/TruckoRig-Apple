import Foundation

/// One journal row in a spreadsheet export.
public struct LoadCSVRecord: Equatable, Sendable {
    public var tripId: String
    /// `YYYY-MM-DD`.
    public var date: String
    public var pointA: String
    public var pointB: String
    public var totalRate: Double
    public var totalMiles: Double
    public var stopCount: Int
    public var weekNumber: Int
    public var year: Int
    /// Cancelled (TONU) loads export an RPM of 0: TONU over deadhead is not a rate per mile.
    public var isCancelled: Bool

    public init(
        tripId: String,
        date: String,
        pointA: String,
        pointB: String,
        totalRate: Double,
        totalMiles: Double,
        stopCount: Int = 0,
        weekNumber: Int = 0,
        year: Int = 0,
        isCancelled: Bool = false
    ) {
        self.tripId = tripId
        self.date = date
        self.pointA = pointA
        self.pointB = pointB
        self.totalRate = totalRate
        self.totalMiles = totalMiles
        self.stopCount = stopCount
        self.weekNumber = weekNumber
        self.year = year
        self.isCancelled = isCancelled
    }

    public var ratePerMile: Double {
        guard !isCancelled else { return 0 }
        return RPMCalculator.ratePerMile(rate: totalRate, miles: totalMiles)
    }
}

/// RFC 4180 CSV round-trip for the journal.
///
/// Accountants open these in Excel and send them back edited, so parsing has to tolerate quoted
/// commas, embedded newlines and a reordered header row.
public enum CSVExportParser {

    public static let header = [
        "trip_id", "date", "point_a", "point_b", "total_rate", "total_miles", "rpm",
        "stops", "week", "year",
    ]

    // MARK: - Export

    public static func csv(from records: [LoadCSVRecord]) -> String {
        var lines = [header.joined(separator: ",")]
        for record in records {
            lines.append([
                escape(record.tripId),
                escape(record.date),
                escape(record.pointA),
                escape(record.pointB),
                format(record.totalRate),
                format(record.totalMiles),
                format(record.ratePerMile),
                String(record.stopCount),
                String(record.weekNumber),
                String(record.year),
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    private static func escape(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: - Import

    public static func parse(_ csv: String) -> [LoadCSVRecord] {
        var text = csv
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        // Excel and some exporters put blank lines above the header.
        let rows = tokenize(text, delimiter: delimiter(of: text)).drop { row in
            row.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
        }
        guard let headerRow = rows.first else { return [] }
        let columns = headerRow.map { normalizeHeader($0) }
        let headers = headerRow.map {
            $0.replacingOccurrences(of: "\u{FEFF}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
        }
        let ranked = ColumnRanking(headers: headers)

        func value(_ row: [String], _ names: [String]) -> String {
            for name in names {
                if let index = columns.firstIndex(of: name), index < row.count {
                    return row[index].trimmingCharacters(in: .whitespaces)
                }
            }
            return ""
        }
        func value(_ row: [String], at index: Int?) -> String {
            guard let index, index < row.count else { return "" }
            return row[index].trimmingCharacters(in: .whitespaces)
        }

        return rows.dropFirst().compactMap { row in
            guard row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
            let tripId = TripID.normalize(value(row, at: ranked.trip))
            guard !tripId.isEmpty else { return nil }
            // Android parity (CsvLoadParser): a row without a readable date or without a positive rate is skipped,
            // instead of landing in the current week or importing as $0.
            let rate = NumberParsing.parseMoney(value(row, at: ranked.rate))
            guard rate > 0, let date = Self.importDate(value(row, at: ranked.date)) else { return nil }
            return LoadCSVRecord(
                tripId: tripId,
                date: date,
                pointA: value(row, at: ranked.origin),
                pointB: value(row, at: ranked.destination),
                totalRate: rate,
                totalMiles: NumberParsing.parseMiles(value(row, at: ranked.miles)),
                stopCount: Int(value(row, ["stops", "stop_count"])) ?? 0,
                weekNumber: Int(value(row, ["week", "week_number"])) ?? 0,
                year: Int(value(row, ["year"])) ?? 0
            )
        }
    }

    /// `YYYY-MM-DD` when the cell holds a date Android's `normalizeDate` would accept, else nil.
    static func importDate(_ raw: String) -> String? {
        let year = Calendar.current.component(.year, from: Date())
        return StrictDateCore.parse(raw, defaultYear: year)?.iso
    }

    private static func normalizeHeader(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
    }

    /// The separator used most often on the header line, counting only characters outside
    /// quotes, so `"Total Rate, USD";"Дата"` is a semicolon export. Ties go to the comma.
    static func delimiter(of csv: String) -> Character {
        let head = csv.split(whereSeparator: \.isNewline)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map(String.init) ?? csv
        var counts: [Character: Int] = [",": 0, ";": 0, "\t": 0]
        var inQuotes = false
        for character in head {
            if character == "\"" {
                inQuotes.toggle()
            } else if !inQuotes, counts[character] != nil {
                counts[character, default: 0] += 1
            }
        }
        let best = [Character(","), ";", "\t"].max { (counts[$0] ?? 0) < (counts[$1] ?? 0) } ?? ","
        return (counts[best] ?? 0) > (counts[","] ?? 0) ? best : ","
    }

    /// Splits CSV text into rows of fields, honouring quotes and doubled escapes.
    static func tokenize(_ csv: String, delimiter: Character = ",") -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = csv.makeIterator()
        var pending: Character?

        func endField() {
            row.append(field)
            field = ""
        }
        func endRow() {
            endField()
            rows.append(row)
            row = []
        }

        while let character = pending ?? iterator.next() {
            pending = nil
            if inQuotes {
                if character == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" {
                            field.append("\"")
                        } else {
                            inQuotes = false
                            pending = next
                        }
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
                continue
            }

            switch character {
            case "\"": inQuotes = true
            case delimiter: endField()
            case "\n", "\r\n": endRow()
            case "\r": break
            default: field.append(character)
            }
        }

        if !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }
}

/// Picks the journal columns in a spreadsheet the way Android `CsvLoadParser` does, so a
/// Relay or broker sheet maps the same on both phones: `total_rate` and `linehaul` beat
/// `rate_per_mile`, `total_miles` beats `deadhead_miles`, and `trip_date` is not the trip id.
struct ColumnRanking {
    let trip: Int?
    let rate: Int?
    let miles: Int?
    let origin: Int?
    let destination: Int?
    let date: Int?

    private static let tripBlocked: Set<String> = [
        "date", "rate", "mile", "miles", "mileage", "status", "type", "notes", "cost", "pay", "total",
    ]
    private static let rateBlocked: Set<String> = [
        "per", "rpm", "hour", "hourly", "deadhead", "empty", "date", "mi", "mile", "miles", "km",
        "tax", "gst", "hst", "fuel", "fsc", "detention", "layover", "commission", "discount",
    ]
    private static let milesBlocked: Set<String> = [
        "deadhead", "empty", "per", "rate", "rpm", "cpm", "cost", "pay", "price", "dollar", "dh", "mt",
        "unloaded",
    ]

    init(headers: [String]) {
        trip = Self.best(headers) { header in
            guard Self.has(header, ["trip", "tripid"]), !Self.has(header, Self.tripBlocked) else { return nil }
            return ["tripid", "trip", "tripno", "tripnumber"].contains(Self.compact(header)) ? 0 : 1
        }
        rate = Self.best(headers) { header in
            let compact = Self.compact(header)
            if compact == "gross" { return 2 }
            let isRate = Self.has(header, ["rate", "linehaul"]) || compact.contains("linehaul")
            guard isRate, !Self.has(header, Self.rateBlocked) else { return nil }
            if compact == "totalrate" || compact == "linehaul" { return 0 }
            if compact.contains("total") { return 1 }
            return compact == "rate" ? 2 : 3
        }
        miles = Self.best(headers) { header in
            guard Self.has(header, ["mile", "miles", "mileage"]), !Self.has(header, Self.milesBlocked) else {
                return nil
            }
            let compact = Self.compact(header)
            if compact.contains("total") { return 0 }
            return ["miles", "mileage", "mile"].contains(compact) ? 1 : 2
        }
        origin = Self.best(headers) { header in
            guard Self.has(header, ["origin", "from", "pickup", "pointa"]), !Self.has(header, ["date"]) else {
                return nil
            }
            return Self.has(header, ["origin", "pointa"]) ? 0 : 1
        }
        destination = Self.best(headers) { header in
            guard Self.has(header, ["dest", "destination", "to", "delivery", "pointb"]),
                  !Self.has(header, ["date"]) else { return nil }
            return Self.has(header, ["destination", "pointb"]) ? 0 : 1
        }
        date = Self.best(headers) { header in
            if header == "date" || header == "pickup date" || header.contains("pickup_date") { return 0 }
            if header.contains("pu"), header.contains("date") { return 1 }
            return Self.has(header, ["date"]) ? 2 : nil
        }
    }

    /// Lowest score wins; the first column wins a tie.
    private static func best(_ headers: [String], score: (String) -> Int?) -> Int? {
        var winner: (index: Int, score: Int)?
        for (index, header) in headers.enumerated() {
            guard let value = score(header) else { continue }
            if winner == nil || value < (winner?.score ?? .max) { winner = (index, value) }
        }
        return winner?.index
    }

    private static func parts(_ header: String) -> [String] {
        header.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init)
    }

    private static func compact(_ header: String) -> String { parts(header).joined() }

    private static func has(_ header: String, _ tokens: Set<String>) -> Bool {
        let pieces = parts(header)
        if pieces.contains(where: tokens.contains) { return true }
        let joined = pieces.joined()
        return tokens.contains { $0.replacingOccurrences(of: " ", with: "") == joined }
    }
}

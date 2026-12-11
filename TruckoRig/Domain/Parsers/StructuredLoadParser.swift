import Foundation

/// Machine-made load texts: a JSON object, a delimited table (tab, pipe or comma with a header row), an X12 204 tender
/// and a factoring schedule row. Returns nil for anything else, so free text keeps going to the other readers.
enum StructuredLoadParser {

    static func extract(_ raw: String) -> ExtractedLoadFields? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("{") || text.hasPrefix("[") { return fromJSON(text) }
        if text.contains("ST*204") || (text.contains("N4*") && text.contains("S5*")) { return fromEDI(text) }
        return fromTable(text) ?? fromSchedule(text)
    }

    // MARK: - Shared

    private static func number(_ value: String) -> Double? {
        let cleaned = value.filter { $0.isNumber || $0 == "." }
        return cleaned.isEmpty ? nil : Double(cleaned)
    }

    private static func place(_ city: String?, _ state: String?) -> String? {
        let name = (city ?? "").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let code = (state ?? "").trimmingCharacters(in: .whitespaces)
        return code.isEmpty ? name : "\(name), \(code)"
    }

    private static func norm(_ header: String) -> String { header.lowercased().filter { $0.isLetter || $0.isNumber } }

    // MARK: - JSON

    private static let idKeys = ["loadnumber", "loadid", "loadno", "load", "tripid", "ordernumber", "id"]
    private static let rateKeys = ["carrierpay", "totalrate", "totalpay", "rate", "amount", "total", "linehaul"]
    private static let mileKeys = ["miles", "totalmiles", "distance", "loadedmiles"]

    private static func fromJSON(_ text: String) -> ExtractedLoadFields? {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        var scalars: [String: Any] = [:]
        var stops: [[String: Any]] = []
        collect(root, into: &scalars, stops: &stops)
        func first(_ keys: [String]) -> Any? { keys.lazy.compactMap { scalars[$0] }.first }
        var out = ExtractedLoadFields()
        out.loadId = first(idKeys).map { "\($0)" }
        out.rate = first(rateKeys).flatMap { number("\($0)") }
        out.miles = first(mileKeys).flatMap { number("\($0)") }
        func isType(_ stop: [String: Any], _ words: [String]) -> Bool {
            let type = "\(stop["type"] ?? "")".lowercased()
            return words.contains { type.contains($0) }
        }
        func label(_ stop: [String: Any]) -> String? { place(stop["city"] as? String, stop["state"] as? String) }
        let pickups = stops.filter { isType($0, ["pick", "origin", "load"]) }
        let drops = stops.filter { isType($0, ["deliver", "drop", "dest", "unload"]) }
        out.pickup = (pickups.first ?? stops.first).flatMap(label)
        out.delivery = (drops.last ?? (stops.count > 1 ? stops.last : nil)).flatMap(label)
        return out.loadId == nil && out.rate == nil && out.pickup == nil ? nil : out
    }

    private static func collect(_ node: Any, into scalars: inout [String: Any], stops: inout [[String: Any]]) {
        if let dict = node as? [String: Any] {
            for (key, value) in dict {
                let name = norm(key)
                if let list = value as? [[String: Any]] {
                    if stops.isEmpty, list.contains(where: { $0["city"] != nil }) { stops = list }
                    for item in list { collect(item, into: &scalars, stops: &stops) }
                } else if value is [String: Any] || value is [Any] {
                    collect(value, into: &scalars, stops: &stops)
                } else if scalars[name] == nil {
                    scalars[name] = value
                }
            }
        } else if let list = node as? [Any] {
            for item in list { collect(item, into: &scalars, stops: &stops) }
        }
    }

    // MARK: - X12 204

    private static func fromEDI(_ text: String) -> ExtractedLoadFields? {
        let segments = text.components(separatedBy: CharacterSet(charactersIn: "\n~"))
            .map { $0.trimmingCharacters(in: .whitespaces).components(separatedBy: "*") }
            .filter { $0.count > 1 }
        var out = ExtractedLoadFields()
        var stopKinds: [String] = []
        var cities: [(kind: String, place: String)] = []
        for seg in segments {
            switch seg[0] {
            case "B2" where seg.count > 4:
                out.loadId = seg[4].isEmpty ? seg.dropFirst().last { !$0.isEmpty } : seg[4]
            case "S5" where seg.count > 2: stopKinds.append(seg[2])
            case "N4" where seg.count > 2:
                if let city = place(seg[1], seg[2]) { cities.append((stopKinds.last ?? "", city)) }
            case "L3":
                let charge = seg.dropFirst(3).compactMap { Double($0) }.first { $0 >= 1_000 }
                out.rate = charge.map { $0 / 100 }
            default: break
            }
        }
        out.pickup = cities.first?.place
        out.delivery = cities.count > 1 ? cities.last?.place : nil
        return out.loadId == nil && out.pickup == nil ? nil : out
    }

    // MARK: - Delimited table

    private static let rateColumns = ["grosspay", "totalpay", "carrierpay", "estpay", "total", "totalrate", "rate",
                                      "amount", "gross", "linehaul"]
    private static let mileColumns = ["totalmi", "totalmiles", "miles", "distance", "loadedmi", "loadedmiles", "mi"]
    private static let idColumns = ["loadid", "load", "loadnumber", "loadno", "loadnum"]
    private static let pickupCity = ["pucity", "pickupcity", "origincity", "shippercity", "fromcity"]
    private static let pickupState = ["pust", "pustate", "pickupstate", "originstate", "shipperstate", "fromstate"]
    private static let pickupWhole = ["origin", "pickup", "from", "pu"]
    private static let deliveryCity = ["delcity", "deliverycity", "destcity", "destinationcity", "consigneecity",
                                        "tocity"]
    private static let deliveryState = ["delst", "delstate", "deliverystate", "deststate", "destinationstate",
                                        "tostate"]
    private static let deliveryWhole = ["destination", "dest", "delivery", "to", "del", "drop"]

    private static func cells(_ line: String, delimiter: Character) -> [String] {
        var out: [String] = []
        var current = ""
        var quoted = false
        for ch in line {
            if ch == "\"" { quoted.toggle() } else if ch == delimiter && !quoted {
                out.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            } else { current.append(ch) }
        }
        out.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
        return out
    }

    private static func delimiter(of line: String) -> Character? {
        if line.contains("\t") { return "\t" }
        if line.contains("|") { return "|" }
        return line.filter { $0 == "," }.count >= 3 ? "," : nil
    }

    private static func fromTable(_ text: String) -> ExtractedLoadFields? {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let headerAt = lines.firstIndex(where: { delimiter(of: $0) != nil }),
              let sep = delimiter(of: lines[headerAt]) else { return nil }
        let header = cells(lines[headerAt], delimiter: sep).map(norm)
        let rows = lines.dropFirst(headerAt + 1).map { cells($0, delimiter: sep) }.filter { $0.count == header.count }
        guard header.count >= 3, !rows.isEmpty else { return nil }
        func column(_ names: [String]) -> Int? { names.lazy.compactMap { header.firstIndex(of: $0) }.first }
        func values(_ index: Int?) -> [String] { index.map { i in rows.map { $0[i] } } ?? [] }
        func firstValue(_ index: Int?) -> String? { values(index).first { !$0.isEmpty } }
        var out = ExtractedLoadFields()
        let rateAt = column(rateColumns)
        let ids = [column(["tripid"]), column(idColumns)].compactMap(firstValue)
        out.loadId = ids.first { $0.contains(where: \.isNumber) }
        // Lines of one trip add up. A later trip is not folded into that total.
        out.rate = summedRate(rows: Array(rows), idColumns: [column(["tripid"]), column(idColumns)].compactMap { $0 },
                              rateAt: rateAt)
        out.miles = values(column(mileColumns)).compactMap(number).first
        out.pickup = place(firstValue(column(pickupCity)), firstValue(column(pickupState)))
            ?? firstValue(column(pickupWhole)).flatMap { $0.contains(",") ? $0 : nil }
        out.delivery = place(firstValue(column(deliveryCity)), firstValue(column(deliveryState)))
            ?? firstValue(column(deliveryWhole)).flatMap { $0.contains(",") ? $0 : nil }
        let known = [out.rate, out.miles].compactMap { $0 }.count + [out.loadId, out.pickup, out.delivery]
            .compactMap { $0 }.count
        return rateAt != nil && known >= 2 ? out : nil
    }

    /// Gross lines for one trip are added. A sheet of unrelated loads keeps the first trip only. Rows with a
    /// blank ID belong to the trip above them; total/summary rows are never added. Without a usable ID column only
    /// the first row's rate is taken.
    private static func summedRate(rows: [[String]], idColumns: [Int], rateAt: Int?) -> Double? {
        guard let rateAt else { return nil }
        let rateRows = rows.filter { rateAt < $0.count && !isSummaryRow($0) }
        func hasDigits(_ id: String?) -> Bool { id?.contains(where: \.isNumber) == true }
        let idAt = idColumns.first { index in rateRows.contains { hasDigits(tripId($0, index)) } }
        guard let idAt, let firstId = rateRows.lazy.compactMap({ tripId($0, idAt) }).first(where: hasDigits)
        else { return rateRows.lazy.compactMap { rateNumber($0[rateAt]) }.first }
        var activeId: String?
        var amounts: [Double] = []
        for row in rateRows {
            if let id = tripId(row, idAt) { activeId = id }
            guard activeId == firstId, let amount = rateNumber(row[rateAt]) else { continue }
            amounts.append(amount)
        }
        return amounts.isEmpty ? nil : amounts.reduce(0, +)
    }

    private static func tripId(_ row: [String], _ index: Int) -> String? {
        guard index < row.count else { return nil }
        let value = row[index].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value.isEmpty ? nil : value
    }

    private static let summaryWords: Set<String> = ["total", "subtotal", "grand total", "sum", "totals", "итого",
                                                    "всего", "сумма"]

    private static func isSummaryRow(_ row: [String]) -> Bool {
        row.contains { cell in
            let word = cell.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).lowercased()
            return summaryWords.contains(word)
        }
    }

    /// Settlement amounts: "-150.00" and "($150.00)" are deductions, "1250,50" uses a decimal comma.
    private static func rateNumber(_ raw: String) -> Double? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let negative = value.hasPrefix("-") || value.hasPrefix("(") || value.hasPrefix("$-") || value.hasSuffix("-")
        var digits = value.filter { $0.isNumber || $0 == "." || $0 == "," }
        if digits.range(of: "^\\d+,\\d{2}$", options: .regularExpression) != nil {
            digits = digits.replacingOccurrences(of: ",", with: ".")
        } else {
            digits = digits.replacingOccurrences(of: ",", with: "")
        }
        guard let amount = Double(digits) else { return nil }
        return negative ? -amount : amount
    }

    // MARK: - Factoring schedule ("Invoice Load# Debtor Origin Dest Gross ...")

    private static let cityPrefix: Set<String> = ["San", "Los", "Las", "Fort", "Ft.", "St.", "Saint", "New", "El",
                                                  "Mount", "Mt.", "Salt", "Baton", "Santa", "Des", "Grand", "Green"]
    private static let stateAfter = Rx(",\\s*([A-Z]{2})\\b", options: [])
    private static let dollars = Rx("\\$\\s*(\\d[\\d,]*\\.?\\d*)")

    private static func fromSchedule(_ text: String) -> ExtractedLoadFields? {
        let lines = text.components(separatedBy: "\n")
        guard let at = lines.firstIndex(where: {
            let lower = $0.lowercased()
            return lower.contains("load#") && lower.contains("origin") && lower.contains("dest")
        }), at + 1 < lines.count else { return nil }
        let row = lines[at + 1]
        let states = stateAfter.matches(in: row)
        guard states.count >= 2 else { return nil }
        var out = ExtractedLoadFields()
        let tokens = row.split(separator: " ").map(String.init)
        out.loadId = tokens.first { $0.count >= 6 && $0.allSatisfy(\.isNumber) }
        out.rate = dollars.firstMatch(in: row).flatMap { number($0.groupOrEmpty(1)) }
        let words = row[..<states[0].range.lowerBound].split(separator: " ").map(String.init)
        var city = words.last ?? ""
        if words.count > 1, cityPrefix.contains(words[words.count - 2]) { city = words[words.count - 2] + " " + city }
        let firstState = states[0].groupOrEmpty(1)
        let between = String(row[states[0].range.upperBound..<states[1].range.lowerBound])
        out.pickup = place(city, firstState)
        out.delivery = place(between.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ", ", with: ""),
                             states[1].groupOrEmpty(1))
        return out
    }
}

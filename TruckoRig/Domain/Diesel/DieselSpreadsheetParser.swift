import Foundation

/// One fuel row parsed from a spreadsheet before it is saved.
public struct ParsedDieselFill: Equatable, Sendable {
    public var transactionDate: String?
    public var location: String?
    public var gallons: Double?
    public var pricePerGallon: Double?
    /// Fleet price actually paid per gallon, when the sheet has a discount column.
    public var discountPricePerGallon: Double?
    public var totalAmount: Double
    public var productLabel: String?
    public var rawLine: String

    public init(
        transactionDate: String?,
        location: String?,
        gallons: Double?,
        pricePerGallon: Double?,
        discountPricePerGallon: Double? = nil,
        totalAmount: Double,
        productLabel: String? = nil,
        rawLine: String = ""
    ) {
        self.transactionDate = transactionDate
        self.location = location
        self.gallons = gallons
        self.pricePerGallon = pricePerGallon
        self.discountPricePerGallon = discountPricePerGallon
        self.totalAmount = totalAmount
        self.productLabel = productLabel
        self.rawLine = rawLine
    }
}

/// Parsed spreadsheet ready to import. Week bounds follow the diesel week start.
public struct DieselSpreadsheetImport: Equatable, Sendable {
    public var fileName: String
    public var driverName: String?
    public var weekStartDate: String
    public var weekEndDate: String
    public var weekNumber: Int
    public var year: Int
    public var fills: [ParsedDieselFill]

    public init(
        fileName: String,
        driverName: String?,
        weekStartDate: String,
        weekEndDate: String,
        weekNumber: Int,
        year: Int,
        fills: [ParsedDieselFill]
    ) {
        self.fileName = fileName
        self.driverName = driverName
        self.weekStartDate = weekStartDate
        self.weekEndDate = weekEndDate
        self.weekNumber = weekNumber
        self.year = year
        self.fills = fills
    }
}

public struct DieselImportComparison: Equatable, Sendable {
    public var existingCount: Int
    public var importedCount: Int
    public var existingTotal: Double
    public var importedTotal: Double
    public var existingGallons: Double
    public var importedGallons: Double

    public var deltaTotal: Double { importedTotal - existingTotal }
    public var deltaGallons: Double { importedGallons - existingGallons }

    public init(
        existingCount: Int,
        importedCount: Int,
        existingTotal: Double,
        importedTotal: Double,
        existingGallons: Double,
        importedGallons: Double
    ) {
        self.existingCount = existingCount
        self.importedCount = importedCount
        self.existingTotal = existingTotal
        self.importedTotal = importedTotal
        self.existingGallons = existingGallons
        self.importedGallons = importedGallons
    }
}

public enum DieselImportAction: Equatable, Sendable {
    case addFromFile
    case replaceWeek
}

/// Why a workbook could not become fuel rows.
public enum DieselSpreadsheetError: Error, Equatable, Sendable {
    case emptyWorkbook
    case headerNotFound
    case noFuelRows
    case weekUnknown
}

/// Parses fleet diesel exports such as `Khaidar-Safarov_2026-08-17-2026-08-23.xlsx`.
///
/// Port of Android `DieselSpreadsheetParser`. Stored gallons and prices stay US units.
public enum DieselSpreadsheetParser {

    public static func parse(
        rows: [[String]],
        fileName: String,
        week: TruckingWeek,
        metricFallback: Bool
    ) throws -> DieselSpreadsheetImport {
        guard !rows.isEmpty else { throw DieselSpreadsheetError.emptyWorkbook }
        guard let headerIndex = findHeaderRowIndex(rows) else { throw DieselSpreadsheetError.headerNotFound }
        let columns = mapColumns(rows[headerIndex], metricFallback: metricFallback)
        var driverFromSheet: String?
        let fills = rows.dropFirst(headerIndex + 1).compactMap { row -> ParsedDieselFill? in
            if driverFromSheet == nil {
                driverFromSheet = columns.driver.flatMap { cellAt(row, $0) }
            }
            return parseDataRow(row, columns: columns)
        }
        guard !fills.isEmpty else { throw DieselSpreadsheetError.noFuelRows }
        let anchor = parseFileName(fileName)?.start
            ?? fills.compactMap(\.transactionDate).min()
        guard let anchor, let anchorDate = date(fromISO: anchor, week: week) else {
            throw DieselSpreadsheetError.weekUnknown
        }
        let ref = week.week(for: anchorDate)
        guard let start = week.startDate(of: ref), let end = week.endDate(of: ref) else {
            throw DieselSpreadsheetError.weekUnknown
        }
        let meta = parseFileName(fileName)
        return DieselSpreadsheetImport(
            fileName: fileName,
            driverName: meta?.driver ?? driverFromSheet,
            weekStartDate: isoDay(start, week: week),
            weekEndDate: isoDay(end, week: week),
            weekNumber: ref.weekNumber,
            year: ref.year,
            fills: fills
        )
    }

    /// Noon on the transaction day in the diesel week's calendar. Noon keeps the day stable.
    public static func transactionDate(_ iso: String?, week: TruckingWeek, fallback: Date) -> Date {
        guard let iso, let date = date(fromISO: iso, week: week, hour: 12) else { return fallback }
        return date
    }

    /// How many fuel columns the best header row recognises. Zero when there is no header.
    public static func headerQuality(_ rows: [[String]]) -> Int {
        let best = rows.prefix(headerSearchRows).map(headerScore).max() ?? 0
        return best >= minimumHeaderScore ? best : 0
    }

    static func parseFileName(_ fileName: String) -> (driver: String, start: String, end: String)? {
        var base = fileName.split(separator: "/").last.map(String.init) ?? fileName
        base = base.split(separator: "\\").last.map(String.init) ?? base
        while base.lowercased().hasSuffix(".xlsx") {
            base.removeLast(5)
        }
        guard let separator = base.lastIndex(of: "_") else { return nil }
        let driver = String(base[..<separator]).replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let dates = String(base[base.index(after: separator)...])
        guard dates.count == 21 else { return nil }
        let start = String(dates.prefix(10))
        let end = String(dates.suffix(10))
        guard dates[dates.index(dates.startIndex, offsetBy: 10)] == "-", isISODate(start), isISODate(end) else {
            return nil
        }
        guard !driver.isEmpty else { return nil }
        return (driver, start, end)
    }

    static func parseDateCell(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        if let iso = firstISODate(in: trimmed) { return iso }
        if let us = firstUSDate(in: trimmed) { return us }
        return parseExcelSerial(trimmed)
    }

    /// Whole days of an Excel 1900 serial. The time-of-day fraction is ignored.
    static func parseExcelSerial(_ raw: String) -> String? {
        guard let serial = Double(raw), serial >= minimumExcelSerial, serial <= maximumExcelSerial else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        var epoch = DateComponents()
        epoch.year = 1899
        epoch.month = 12
        epoch.day = 30
        guard let origin = calendar.date(from: epoch),
              let day = calendar.date(byAdding: .day, value: Int(serial), to: origin) else { return nil }
        return isoDay(day, calendar: calendar)
    }

    static func joinLocation(name: String?, city: String?, state: String?) -> String? {
        var parts: [String] = []
        func add(_ value: String?) {
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return }
            if parts.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) { return }
            parts.append(trimmed)
        }
        add(name)
        add(city)
        add(state)
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // MARK: - Headers

    private static let headerSearchRows = 20
    private static let minimumHeaderScore = 2
    private static let minimumExcelSerial = 20_000.0
    private static let maximumExcelSerial = 80_000.0
    private static let posix = Locale(identifier: "en_US_POSIX")

    private static let dateHeaders: Set<String> = [
        "date", "transaction date", "trans date", "trx date", "post date", "purchase date", "дата",
    ]
    private static let gallonsExact: Set<String> = [
        "gallons", "qty", "quantity", "volume", "галлоны", "гал",
    ]
    private static let litersHeaders: Set<String> = [
        "liters", "litres", "liter", "litre", "литры", "литр", "л",
        "fuel liters", "volume l", "volume (l)", "qty (l)",
    ]
    private static let listPriceHeaders: Set<String> = [
        "ppg", "price per gallon", "unit price", "price/gal", "avg ppg", "price / gal",
        "цена / гал", "цена за галлон",
        "price per liter", "price per litre", "price/l", "price / l", "цена / л", "цена за литр",
    ]
    private static let discountPriceHeaders: Set<String> = [
        "disc ppu", "discount ppu", "disc ppg", "discount ppg", "discount price", "disc price",
    ]
    private static let amountExact: Set<String> = [
        "amt", "amount", "net amount", "total amount", "fuel cost", "сумма",
    ]
    private static let amountLoose: Set<String> = ["gross", "spend", "итого", "total"]
    private static let locationHeaders: Set<String> = [
        "location", "merchant", "site", "station", "merchant name", "stop",
        "место", "локация", "маршрут",
    ]
    private static let cityHeaders: Set<String> = ["city", "город"]
    private static let stateHeaders: Set<String> = ["state", "state/prov", "province", "штат"]
    private static let productHeaders: Set<String> = [
        "product", "fuel type", "fuel", "product description", "type", "item",
    ]
    private static let driverHeaders: Set<String> = ["driver", "driver name", "driver's name", "водитель"]

    private struct ColumnMap {
        var date: Int?
        var gallons: Int?
        var listPrice: Int?
        var discountPrice: Int?
        var amount: Int?
        var location: Int?
        var city: Int?
        var state: Int?
        var product: Int?
        var driver: Int?
        var volumeMetric = false
        var priceMetric = false
    }

    private static func findHeaderRowIndex(_ rows: [[String]]) -> Int? {
        let limit = min(rows.count, headerSearchRows)
        var bestIndex: Int?
        var bestScore = 0
        for index in 0..<limit {
            let score = headerScore(rows[index])
            if score > bestScore {
                bestScore = score
                bestIndex = index
            }
        }
        return bestScore >= minimumHeaderScore ? bestIndex : nil
    }

    private static func headerScore(_ row: [String]) -> Int {
        let normalized = row.map(normalizeHeader)
        var score = 0
        if pick(normalized, dateHeaders) != nil { score += 1 }
        if pickGallons(normalized) != nil { score += 1 }
        if pickAmount(normalized) != nil { score += 1 }
        if pick(normalized, locationHeaders) != nil || pick(normalized, cityHeaders) != nil { score += 1 }
        if pickListPrice(normalized) != nil || pick(normalized, discountPriceHeaders) != nil { score += 1 }
        return score
    }

    private static func mapColumns(_ header: [String], metricFallback: Bool) -> ColumnMap {
        let normalized = header.map(normalizeHeader)
        let gallons = pickGallons(normalized)
        let listPrice = pickListPrice(normalized)
        let volumeHeader = gallons.flatMap { index in
            normalized.indices.contains(index) ? normalized[index] : nil
        }
        let volumeMetric = volumeLooksMetric(volumeHeader, fallback: metricFallback)
        let date = pick(normalized, dateHeaders)
        let discountPrice = pick(normalized, discountPriceHeaders)
        let amount = pickAmount(normalized)
        let location = pick(normalized, locationHeaders)
        let city = pick(normalized, cityHeaders)
        let state = pick(normalized, stateHeaders)
        let driver = pick(normalized, driverHeaders)
        let claimed = Set(
            [date, gallons, listPrice, discountPrice, amount, location, city, state, driver].compactMap { $0 }
        )
        return ColumnMap(
            date: date,
            gallons: gallons,
            listPrice: listPrice,
            discountPrice: discountPrice,
            amount: amount,
            location: location,
            city: city,
            state: state,
            product: pickProduct(normalized, claimed: claimed),
            driver: driver,
            volumeMetric: volumeMetric,
            priceMetric: priceLooksMetric(
                listPrice.flatMap { normalized.indices.contains($0) ? normalized[$0] : nil },
                volumeMetric: volumeMetric
            )
        )
    }

    /// Exact paid-amount headers beat sheet totals and discount columns such as "Disc Amt".
    private static func pickAmount(_ normalized: [String]) -> Int? {
        if let exact = normalized.firstIndex(where: { amountExact.contains($0) }) { return exact }
        return normalized.firstIndex { cell in
            headerHit(cell, amountLoose) && !isRollupAmount(cell)
        }
    }

    private static func isRollupAmount(_ cell: String) -> Bool {
        cell.contains("disc") || cell.contains("payable") || cell.contains("fee") ||
            cell.contains("qty") || cell.contains("adjustment") || cell.contains("discount")
    }

    /// Product is the fuel name. "Fuel Qty" and "Fuel Cost" contain the word fuel, but they are
    /// the volume and the amount. An exact product header wins over a looser one.
    /// A column another field already uses is never the product, and a loose `Fuel ...` header
    /// such as Fuel Card, Fuel Discount or Fuel Tax is not the fuel name.
    private static func pickProduct(_ normalized: [String], claimed: Set<Int> = []) -> Int? {
        let open = normalized.indices.filter { !claimed.contains($0) }
        let exact = open.first { index in
            productHeaders.contains(normalized[index]) && !isQuantityOrMoneyHeader(normalized[index])
        }
        if let exact { return exact }
        return open.first { index in
            let cell = normalized[index]
            return headerHit(cell, productHeaders) && !isQuantityOrMoneyHeader(cell) && !isNonProductHeader(cell)
        }
    }

    private static let nonProductWords: Set<String> = [
        "card", "date", "time", "stop", "station", "location", "discount", "disc", "adjustment", "adj",
        "rebate", "saving", "savings", "credit", "tax", "taxes", "surcharge", "fee", "fees", "deduction",
        "advance", "total", "net", "gross", "quantity", "unit", "units", "vol", "volume", "invoice", "id",
        "code", "num", "no", "number", "#", "liters", "litres", "gallons", "gal",
    ]

    private static func isNonProductHeader(_ cell: String) -> Bool {
        let words = cell.split { !($0.isLetter || $0.isNumber || $0 == "#") }.map(String.init)
        return words.contains(where: nonProductWords.contains) || cell.contains("#")
    }

    private static func isQuantityOrMoneyHeader(_ cell: String) -> Bool {
        headerHit(cell, gallonsExact.union(litersHeaders)) ||
            headerHit(cell, listPriceHeaders) ||
            headerHit(cell, discountPriceHeaders) ||
            amountExact.contains(cell) ||
            headerHit(cell, amountLoose) ||
            cell.contains("qty") ||
            cell.contains("price") ||
            cell.contains("cost") ||
            cell.contains("amount")
    }

    private static func pickGallons(_ normalized: [String]) -> Int? {
        if let exact = normalized.firstIndex(where: { gallonsExact.contains($0) }) { return exact }
        return pick(normalized, gallonsExact.union(litersHeaders).union(["fuel qty", "product qty", "total qty"]))
    }

    private static func pickListPrice(_ normalized: [String]) -> Int? {
        normalized.firstIndex { cell in
            headerHit(cell, listPriceHeaders) && !cell.contains("disc")
        }
    }

    private static func pick(_ normalized: [String], _ candidates: Set<String>) -> Int? {
        normalized.firstIndex { headerHit($0, candidates) }
    }

    private static func headerHit(_ cell: String, _ candidates: Set<String>) -> Bool {
        if cell.isEmpty { return false }
        if candidates.contains(cell) { return true }
        let words = cell.split { $0 == " " || $0 == "/" || $0 == "-" }.map(String.init)
        return candidates.contains { candidate in
            if candidate.count <= 3 {
                return words.contains(candidate)
            }
            return cell.contains(candidate)
        }
    }

    private static func parseDataRow(_ row: [String], columns: ColumnMap) -> ParsedDieselFill? {
        let rawLine = row
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: " | ")
        if rawLine.isEmpty { return nil }
        let lower = rawLine.lowercased(with: posix)
        let dateText = columns.date.flatMap { cellAt(row, $0) }
        let dated = dateText.flatMap { parseDateCell($0) } != nil
        // A footer says Total and has no date. A station or product that contains "total" does not.
        if !dated && (lower.contains("total") || lower == "итого" || lower.hasPrefix("итого")) {
            return nil
        }

        let product = columns.product.flatMap { index in
            row.indices.contains(index) ? row[index].trimmingCharacters(in: .whitespaces) : nil
        }
        let productLabel = product?.isEmpty == false ? product : nil
        if let productLabel, !isDieselProduct(productLabel) { return nil }

        let date = columns.date.flatMap { parseDateCell(row.indices.contains($0) ? row[$0] : nil) }
        // A sheet that has a date column does not import a row that left it blank.
        if columns.date != nil && date == nil { return nil }
        let location = joinLocation(
            name: columns.location.flatMap { cellAt(row, $0) },
            city: columns.city.flatMap { cellAt(row, $0) },
            state: columns.state.flatMap { cellAt(row, $0) }
        )
        let rawVolume = columns.gallons.flatMap { parseNumber(row.indices.contains($0) ? row[$0] : nil) }
        let gallons = rawVolume.map { volume in
            columns.volumeMetric ? MeasurementUnits.storageVolume(volume, system: .kilometers) : volume
        }
        let rawList = columns.listPrice.flatMap { parseNumber(row.indices.contains($0) ? row[$0] : nil) }
        let listPrice = rawList.map { price in
            columns.priceMetric ? MeasurementUnits.storageUnitPrice(price, system: .kilometers) : price
        }
        let rawDiscount = columns.discountPrice.flatMap { parseNumber(row.indices.contains($0) ? row[$0] : nil) }
        let discountPrice = rawDiscount.map { price in
            columns.priceMetric ? MeasurementUnits.storageUnitPrice(price, system: .kilometers) : price
        }
        let paid = discountPrice ?? listPrice
        var amount = columns.amount.flatMap { parseNumber(row.indices.contains($0) ? row[$0] : nil) }
        if amount == nil, let gallons, let paid {
            amount = gallons * paid
        }
        guard let amount, amount > 0 else { return nil }
        return ParsedDieselFill(
            transactionDate: date,
            location: location,
            gallons: gallons,
            pricePerGallon: listPrice,
            discountPricePerGallon: discountPrice,
            totalAmount: amount,
            productLabel: productLabel,
            rawLine: rawLine
        )
    }

    private static func cellAt(_ row: [String], _ index: Int) -> String? {
        guard row.indices.contains(index) else { return nil }
        let trimmed = row[index].trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func volumeLooksMetric(_ header: String?, fallback: Bool) -> Bool {
        guard let header, !header.isEmpty else { return fallback }
        if headerHit(header, litersHeaders) || header.contains("liter") || header.contains("литр") { return true }
        if header.contains("gal") || header.contains("гал") { return false }
        return fallback
    }

    private static func priceLooksMetric(_ header: String?, volumeMetric: Bool) -> Bool {
        guard let header, !header.isEmpty else { return volumeMetric }
        if header.contains("liter") || header.contains("litre") || header.contains("литр") { return true }
        if header.hasSuffix("/l") || header.hasSuffix("/ л") || header.contains(" / l") { return true }
        if header.contains("gal") || header.contains("ppg") || header.contains("гал") { return false }
        return volumeMetric
    }

    private static func isDieselProduct(_ label: String) -> Bool {
        let lower = label.lowercased(with: posix)
        if lower.contains("def") || lower.contains("reefer") || lower.contains("unleaded") ||
            lower.contains("gasoline") || lower.contains("cash advance") {
            return false
        }
        return lower.contains("diesel") || lower.contains("d2") || lower.contains("ulsd") ||
            lower.contains("fuel") || lower.isEmpty
    }

    private static func normalizeHeader(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(with: posix)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func parseNumber(_ raw: String?) -> Double? {
        DecimalInput.parse(raw)
    }

    private static func isISODate(_ value: String) -> Bool {
        firstISODate(in: value) == value
    }

    private static func firstISODate(in text: String) -> String? {
        let scalars = Array(text)
        guard scalars.count >= 10 else { return nil }
        for index in 0...(scalars.count - 10) {
            if index > 0, scalars[index - 1].isNumber { continue }
            if index + 10 < scalars.count, scalars[index + 10].isNumber { continue }
            let slice = scalars[index..<(index + 10)]
            let year = slice.prefix(4)
            let month = slice.dropFirst(5).prefix(2)
            let day = slice.suffix(2)
            let sep1 = slice[slice.index(slice.startIndex, offsetBy: 4)]
            let sep2 = slice[slice.index(slice.startIndex, offsetBy: 7)]
            guard (sep1 == "-" || sep1 == "/" || sep1 == "."), sep1 == sep2,
                  year.allSatisfy(\.isNumber), month.allSatisfy(\.isNumber), day.allSatisfy(\.isNumber),
                  let y = Int(String(year)), let m = Int(String(month)), let d = Int(String(day)),
                  (1...12).contains(m), (1...31).contains(d) else { continue }
            return String(format: "%04d-%02d-%02d", y, m, d)
        }
        return nil
    }

    private static func firstUSDate(in text: String) -> String? {
        let scalars = Array(text)
        var index = 0
        while index < scalars.count {
            guard scalars[index].isNumber, index == 0 || !scalars[index - 1].isNumber else {
                index += 1
                continue
            }
            var cursor = index
            var groups: [Int] = []
            while groups.count < 3, cursor < scalars.count, scalars[cursor].isNumber {
                var value = 0
                var digits = 0
                while cursor < scalars.count, scalars[cursor].isNumber, digits < 4 {
                    guard let digit = scalars[cursor].wholeNumberValue else { break }
                    value = value * 10 + digit
                    digits += 1
                    cursor += 1
                }
                groups.append(value)
                if groups.count == 3 { break }
                let separator = cursor < scalars.count ? scalars[cursor] : nil
                guard separator == "." || separator == "/" || separator == "-" else { break }
                cursor += 1
                guard cursor < scalars.count, scalars[cursor].isNumber else { break }
            }
            if groups.count == 3, groups[0] <= 31, groups[1] <= 31, groups[2] > 0 {
                var year = groups[2]
                if year < 100 { year += 2000 }
                let month: Int
                let day: Int
                if groups[0] > 12 {
                    month = groups[1]
                    day = groups[0]
                } else {
                    month = groups[0]
                    day = groups[1]
                }
                if (1...12).contains(month), (1...31).contains(day) {
                    return String(format: "%04d-%02d-%02d", year, month, day)
                }
            }
            index += 1
        }
        return nil
    }

    private static func date(fromISO iso: String, week: TruckingWeek, hour: Int = 0) -> Date? {
        let pieces = iso.split(separator: "-").compactMap { Int($0) }
        guard pieces.count == 3 else { return nil }
        var components = DateComponents()
        components.year = pieces[0]
        components.month = pieces[1]
        components.day = pieces[2]
        components.hour = hour
        return week.calendar.date(from: components)
    }

    private static func isoDay(_ date: Date, week: TruckingWeek) -> String {
        isoDay(date, calendar: week.calendar)
    }

    private static func isoDay(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Comma-separated fuel exports. Quoted commas stay in the field. There is no `.xls` BIFF reader.
    public static func csvTable(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let characters = Array(text)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if inQuotes {
                if character == "\"" {
                    if index + 1 < characters.count, characters[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else if character == "\"" {
                inQuotes = true
            } else if character == "," {
                row.append(field)
                field = ""
            } else if character == "\n" || character == "\r" {
                if character == "\r", index + 1 < characters.count, characters[index + 1] == "\n" {
                    index += 1
                }
                row.append(field)
                field = ""
                if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                    rows.append(row)
                }
                row = []
            } else {
                field.append(character)
            }
            index += 1
        }
        row.append(field)
        if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            rows.append(row)
        }
        return rows
    }
}

public enum DieselImportMath {
    public static func comparison(
        existingTotals: [Double],
        existingGallons: [Double],
        imported: [ParsedDieselFill]
    ) -> DieselImportComparison {
        DieselImportComparison(
            existingCount: existingTotals.count,
            importedCount: imported.count,
            existingTotal: existingTotals.reduce(0, +),
            importedTotal: imported.reduce(0) { $0 + $1.totalAmount },
            existingGallons: existingGallons.reduce(0, +),
            importedGallons: imported.reduce(0) { $0 + ($1.gallons ?? 0) }
        )
    }
}

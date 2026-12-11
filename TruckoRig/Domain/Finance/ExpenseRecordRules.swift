import Foundation

/// Backup read rules and file helpers for other expenses (spec section 2-3).
public enum ExpenseRecordRules {

    /// Bare receipt file name: strips every `/` or `\` directory and `file://`. Blank -> nil.
    public static func receiptName(_ path: String?) -> String? {
        guard var value = path?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        if value.lowercased().hasPrefix("file://") {
            value = String(value.dropFirst("file://".count))
        }
        let normalized = value.replacingOccurrences(of: "\\", with: "/")
        let last = normalized.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        let name = last.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    /// `receiptFileName` wins when present and non-blank, else the basename of `receiptPhotoPath`.
    public static func receiptName(fileName: String?, photoPath: String?) -> String? {
        receiptName(fileName) ?? receiptName(photoPath)
    }

    /// Backup `date`: plain `yyyy-MM-dd` (trimmed) -> a `yyyy-MM-dd[T ]...` prefix taken literally
    /// -> epoch ms in the device zone -> local date of `createdAt` -> nil.
    public static func parseBackupDate(
        rawString: String?,
        rawEpochMillis: Int64?,
        zone: TimeZone,
        createdAtMillis: Int64?
    ) -> FinanceDate? {
        if let raw = rawString?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            if let plain = FinanceDate(iso: raw) { return plain }
            if raw.count > 10 {
                let prefix = String(raw.prefix(10))
                let separator = raw[raw.index(raw.startIndex, offsetBy: 10)]
                if separator == "T" || separator == " ", let date = FinanceDate(iso: prefix) { return date }
            }
            if raw.allSatisfy(\.isNumber), let millis = Int64(raw) {
                return FinanceDate.of(epochMillis: millis, zone: zone)
            }
        }
        if let millis = rawEpochMillis {
            return FinanceDate.of(epochMillis: millis, zone: zone)
        }
        if let created = createdAtMillis {
            return FinanceDate.of(epochMillis: created, zone: zone)
        }
        return nil
    }

    // MARK: - CSV

    public struct CsvRow: Equatable, Sendable {
        public var date: FinanceDate
        public var createdAtMillis: Int64
        public var category: ExpenseCategory
        public var description: String
        public var amountCents: Int64
        public var reimbStatus: ReimbursementStatus
        public var loadRef: String?
        public var receiptFileName: String?

        public init(
            date: FinanceDate,
            createdAtMillis: Int64,
            category: ExpenseCategory,
            description: String,
            amountCents: Int64,
            reimbStatus: ReimbursementStatus,
            loadRef: String?,
            receiptFileName: String?
        ) {
            self.date = date
            self.createdAtMillis = createdAtMillis
            self.category = category
            self.description = description
            self.amountCents = amountCents
            self.reimbStatus = reimbStatus
            self.loadRef = loadRef
            self.receiptFileName = receiptFileName
        }
    }

    public static let csvHeader =
        "date,category,description,amount_usd,reimbursement_status,load_ref,receipt_attached,receipt_file"

    /// RFC 4180 field: quoted when it holds a comma, quote, CR or LF.
    public static func csvField(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\r" || $0 == "\n" || $0 == "\r\n" }) else {
            return value
        }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// CSV text (no BOM): CRLF after every line, sorted by date then createdAt.
    public static func csvText(_ rows: [CsvRow]) -> String {
        let sorted = rows.sorted { ($0.date, $0.createdAtMillis) < ($1.date, $1.createdAtMillis) }
        var lines = [csvHeader]
        for row in sorted {
            lines.append([
                row.date.iso,
                row.category.rawValue,
                csvField(row.description),
                MoneyCents(cents: row.amountCents).formatPlain(),
                row.reimbStatus.rawValue,
                csvField(row.loadRef ?? ""),
                row.receiptFileName == nil ? "no" : "yes",
                csvField(row.receiptFileName ?? ""),
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// UTF-8 bytes with a BOM (EF BB BF).
    public static func csvData(_ rows: [CsvRow]) -> Data {
        Data([0xEF, 0xBB, 0xBF]) + Data(csvText(rows).utf8)
    }

    /// Period token: month `2026-12`, week `start_end`, YTD `2026-YTD` (past year `2025`), all `all`.
    public static func periodToken(kind: FinancePeriodKind, window: FinanceWindow, today: FinanceDate) -> String {
        switch kind {
        case .month: return String(window.start.iso.prefix(7))
        case .ytd: return window.start.year < today.year ? String(window.start.year) : "\(window.start.year)-YTD"
        case .all: return "all"
        case .quarter: return "\(window.start.year)-Q\((window.start.month - 1) / 3 + 1)"
        case .week, .twelveWeeks: return "\(window.start.iso)_\(window.end.iso)"
        }
    }

    public static func csvFileName(kind: FinancePeriodKind, window: FinanceWindow, today: FinanceDate) -> String {
        let stamp = today.iso.replacingOccurrences(of: "-", with: "")
        return "TruckoRig_OtherExpenses_\(periodToken(kind: kind, window: window, today: today))_\(stamp).csv"
    }

    /// ZIP entry for a receipt: `receipts/<date>_<category>_<cents>_<n>.jpg`.
    public static func receiptZipEntry(
        date: FinanceDate, category: ExpenseCategory, amountCents: Int64, index: Int
    ) -> String {
        "receipts/\(date.iso)_\(category.rawValue)_\(amountCents)_\(index).jpg"
    }

    /// Soft delete: the row hides at once and is removed (with its receipt file) only when the
    /// Undo toast expires. A killed app keeps the row.
    public static let undoWindowSeconds: Double = 6

    // MARK: - Form

    public static let maxAmountCents: Int64 = 99_999_999

    /// Amount text with `.` or `,` as the decimal mark. `nil` unless 0 < amount <= 999,999.99.
    public static func parseAmountCents(_ raw: String) -> Int64? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        let parts = normalized.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, parts.allSatisfy({ $0.allSatisfy(\.isASCIIDigit) }) else { return nil }
        let whole = parts.first.map(String.init) ?? ""
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard !(whole.isEmpty && fraction.isEmpty), fraction.count <= 2, whole.count <= 6 else { return nil }
        let dollars = Int64(whole.isEmpty ? "0" : whole) ?? 0
        let cents = Int64((fraction + "00").prefix(2)) ?? 0
        let value = dollars * 100 + cents
        guard value > 0, value <= maxAmountCents else { return nil }
        return value
    }

    public enum FormError: Equatable, Sendable {
        case amount
        case description
    }

    /// Description is required only for `other`.
    public static func validate(amountText: String, category: ExpenseCategory, description: String) -> FormError? {
        if parseAmountCents(amountText) == nil { return .amount }
        if category == .other && description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .description
        }
        return nil
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}

import Foundation

/// Other expenses list filters (Android `ExpenseListFilter`): the period window, one category chip,
/// the amber Pending pill, and a search over description, category, load ref and amount.
public struct ExpenseListFilter: Equatable, Sendable {
    /// `nil` = All.
    public var window: FinanceWindow?
    public var category: ExpenseCategory?
    public var pendingOnly: Bool
    public var search: String

    public init(
        window: FinanceWindow? = nil,
        category: ExpenseCategory? = nil,
        pendingOnly: Bool = false,
        search: String = ""
    ) {
        self.window = window
        self.category = category
        self.pendingOnly = pendingOnly
        self.search = search
    }

    /// Chips, pill or search narrow the list (the period alone does not).
    public var narrowsList: Bool {
        category != nil || pendingOnly || !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public struct Row: Equatable, Sendable {
        public var date: FinanceDate
        public var category: ExpenseCategory
        public var reimbStatus: ReimbursementStatus
        public var description: String
        /// Localized category name, so "Péage" finds tolls in French.
        public var categoryLabel: String
        public var loadRef: String?
        public var amountCents: Int64

        public init(
            date: FinanceDate,
            category: ExpenseCategory,
            reimbStatus: ReimbursementStatus,
            description: String,
            categoryLabel: String,
            loadRef: String?,
            amountCents: Int64
        ) {
            self.date = date
            self.category = category
            self.reimbStatus = reimbStatus
            self.description = description
            self.categoryLabel = categoryLabel
            self.loadRef = loadRef
            self.amountCents = amountCents
        }
    }

    public func matches(_ row: Row) -> Bool {
        if let window, !window.contains(row.date) { return false }
        if let category, row.category != category { return false }
        if pendingOnly && row.reimbStatus != .pending { return false }
        return Self.searchMatches(search, row)
    }

    /// Every word of the query must hit the description, category (code or label), load ref or
    /// amount. Amounts match `15.50`, `15,50`, `$15.50` and `15`.
    public static func searchMatches(_ query: String, _ row: Row) -> Bool {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return true }
        let amount = MoneyCents(cents: row.amountCents).formatPlain()
        let haystack = [
            row.description,
            row.category.rawValue,
            row.categoryLabel,
            row.loadRef ?? "",
        ].joined(separator: " ").lowercased()
        return words.allSatisfy { word in
            if haystack.contains(word) { return true }
            let money = word.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: ".")
            return !money.isEmpty && amount.contains(money)
        }
    }
}

/// The Premium receipts ZIP: the period CSV at the root plus
/// `receipts/<date>_<category>_<cents>_<n>.jpg` for every row whose file is on this device.
public enum ExpenseExportArchive {
    public struct Receipt: Sendable {
        public var row: ExpenseRecordRules.CsvRow
        public var data: Data

        public init(row: ExpenseRecordRules.CsvRow, data: Data) {
            self.row = row
            self.data = data
        }
    }

    public static func zip(csvName: String, rows: [ExpenseRecordRules.CsvRow], receipts: [Receipt]) -> Data {
        var files: [(String, Data)] = [(csvName, ExpenseRecordRules.csvData(rows))]
        let sorted = receipts.sorted {
            ($0.row.date, $0.row.createdAtMillis) < ($1.row.date, $1.row.createdAtMillis)
        }
        var counts: [String: Int] = [:]
        for receipt in sorted {
            let key = "\(receipt.row.date.iso)_\(receipt.row.category.rawValue)_\(receipt.row.amountCents)"
            let index = (counts[key] ?? 0) + 1
            counts[key] = index
            let name = ExpenseRecordRules.receiptZipEntry(
                date: receipt.row.date,
                category: receipt.row.category,
                amountCents: receipt.row.amountCents,
                index: index
            )
            files.append((name, receipt.data))
        }
        return ZipStore.archive(files)
    }
}

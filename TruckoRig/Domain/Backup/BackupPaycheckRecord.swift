import Foundation

/// Android `Paycheck` in the backup file.
///
/// The redesign fields (`company` … `settlementDate`) are optional and omitted when empty, so an
/// older file from either platform still round-trips byte for byte and an older app ignores them.
public struct BackupPaycheck: Equatable, Sendable {
    public var id: Int
    public var weekNumber: Int
    public var year: Int
    public var weekLabel: String
    public var weekStartDate: String
    public var weekEndDate: String
    public var driverName: String?
    /// Nullable `Money` is boxed. Gson writes `{"cents":…}`.
    public var grossAmountCents: Int64?
    public var netAmountCents: Int64
    public var rawExtractedText: String
    public var sourceFileName: String?
    /// Sync timestamp (epoch ms). Not the pay date: see `depositDate`.
    public var addedAt: Int64
    public var sourceFilePath: String?
    /// Carrier or company that paid.
    public var company: String?
    public var notes: String?
    /// The day the money arrived (epoch ms). Never rewritten by an edit or a sync.
    public var depositDate: Int64?
    /// Total deductions in dollars.
    public var deductions: Double?
    /// Paid miles on the statement.
    public var miles: Double?
    /// Settlement date printed on the statement (epoch ms).
    public var settlementDate: Int64?

    public init(
        id: Int = 0,
        weekNumber: Int = 0,
        year: Int = 0,
        weekLabel: String = "",
        weekStartDate: String = "",
        weekEndDate: String = "",
        driverName: String? = nil,
        grossAmountCents: Int64? = nil,
        netAmountCents: Int64 = 0,
        rawExtractedText: String = "",
        sourceFileName: String? = nil,
        addedAt: Int64 = 0,
        sourceFilePath: String? = nil,
        company: String? = nil,
        notes: String? = nil,
        depositDate: Int64? = nil,
        deductions: Double? = nil,
        miles: Double? = nil,
        settlementDate: Int64? = nil
    ) {
        self.id = id
        self.weekNumber = weekNumber
        self.year = year
        self.weekLabel = weekLabel
        self.weekStartDate = weekStartDate
        self.weekEndDate = weekEndDate
        self.driverName = driverName
        self.grossAmountCents = grossAmountCents
        self.netAmountCents = netAmountCents
        self.rawExtractedText = rawExtractedText
        self.sourceFileName = sourceFileName
        self.addedAt = addedAt
        self.sourceFilePath = sourceFilePath
        self.company = company
        self.notes = notes
        self.depositDate = depositDate
        self.deductions = deductions
        self.miles = miles
        self.settlementDate = settlementDate
    }
}

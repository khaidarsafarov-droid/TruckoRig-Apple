import Foundation

/// Other-expense category (backup key `category`). Unknown or missing values read as `other`.
public enum ExpenseCategory: String, CaseIterable, Sendable, Codable {
    case tolls, scales, parking, lumper, wash, supplies, showers, other

    public init(raw: String?) {
        self = raw.flatMap { ExpenseCategory(rawValue: $0.trimmingCharacters(in: .whitespaces).lowercased()) } ?? .other
    }
}

/// Reimbursement status (backup key `reimbStatus`). Only `none` is an out-of-pocket cost.
public enum ReimbursementStatus: String, CaseIterable, Sendable, Codable {
    case none, pending, reimbursed

    public init(raw: String?) {
        self = raw.flatMap { ReimbursementStatus(rawValue: $0.trimmingCharacters(in: .whitespaces).lowercased()) }
            ?? .none
    }

    public var isOutOfPocket: Bool { self == .none }
}

/// One load as the finance engine sees it. `businessDate` is the load's OWN date:
/// actual finish, else last delivery, else load date.
public struct FinanceLoad: Equatable, Sendable {
    public var id: String
    public var tripId: String
    public var loadDate: FinanceDate
    public var deliveryDate: FinanceDate?
    public var rateCents: Int64
    public var loadedMiles: Double
    public var deadheadMiles: Double
    public var penaltiesCents: Int64

    public init(
        id: String,
        tripId: String,
        loadDate: FinanceDate,
        deliveryDate: FinanceDate? = nil,
        rateCents: Int64,
        loadedMiles: Double,
        deadheadMiles: Double = 0,
        penaltiesCents: Int64 = 0
    ) {
        self.id = id
        self.tripId = tripId
        self.loadDate = loadDate
        self.deliveryDate = deliveryDate
        self.rateCents = rateCents
        self.loadedMiles = loadedMiles
        self.deadheadMiles = deadheadMiles
        self.penaltiesCents = penaltiesCents
    }

    public var businessDate: FinanceDate { deliveryDate ?? loadDate }
    public var miles: Double { loadedMiles + deadheadMiles }
}

public struct FinanceFuel: Equatable, Sendable {
    public var id: String
    public var fillDate: FinanceDate
    public var totalCents: Int64
    public var gallons: Double?

    public init(id: String, fillDate: FinanceDate, totalCents: Int64, gallons: Double? = nil) {
        self.id = id
        self.fillDate = fillDate
        self.totalCents = totalCents
        self.gallons = gallons
    }
}

public struct FinanceExpense: Equatable, Sendable {
    public var id: String
    public var date: FinanceDate
    public var amountCents: Int64
    public var category: ExpenseCategory
    public var reimbStatus: ReimbursementStatus
    public var loadId: String?

    public init(
        id: String,
        date: FinanceDate,
        amountCents: Int64,
        category: ExpenseCategory = .other,
        reimbStatus: ReimbursementStatus = .none,
        loadId: String? = nil
    ) {
        self.id = id
        self.date = date
        self.amountCents = amountCents
        self.category = category
        self.reimbStatus = reimbStatus
        self.loadId = loadId
    }
}

public struct FinanceMaintenance: Equatable, Sendable {
    public var id: String
    public var serviceDate: FinanceDate
    public var amountCents: Int64

    public init(id: String, serviceDate: FinanceDate, amountCents: Int64) {
        self.id = id
        self.serviceDate = serviceDate
        self.amountCents = amountCents
    }
}

/// Paychecks are placed by the work-week END date (salary spec) and never subtracted from net.
/// `depositDate` / `settlementDate` are optional. Taxes put a paycheck in the year of deposit, else
/// settlement, else `weekEndDate` (cash basis); Salary and My numbers keep `weekEndDate`.
public struct FinancePaycheck: Equatable, Sendable {
    public var id: String
    public var weekEndDate: FinanceDate
    public var netCents: Int64
    public var grossCents: Int64?
    public var depositDate: FinanceDate?
    public var settlementDate: FinanceDate?

    public init(
        id: String,
        weekEndDate: FinanceDate,
        netCents: Int64,
        grossCents: Int64? = nil,
        depositDate: FinanceDate? = nil,
        settlementDate: FinanceDate? = nil
    ) {
        self.id = id
        self.weekEndDate = weekEndDate
        self.netCents = netCents
        self.grossCents = grossCents
        self.depositDate = depositDate
        self.settlementDate = settlementDate
    }

    /// Android `FinPaycheck.taxDate`: deposit, else settlement, else work-week end.
    public var taxDate: FinanceDate { depositDate ?? settlementDate ?? weekEndDate }
}

/// Everything the engine reads. Built once per screen from the journal.
public struct FinanceRecords: Equatable, Sendable {
    public var loads: [FinanceLoad]
    public var fuel: [FinanceFuel]
    public var expenses: [FinanceExpense]
    public var maintenance: [FinanceMaintenance]
    public var paychecks: [FinancePaycheck]

    public init(
        loads: [FinanceLoad] = [],
        fuel: [FinanceFuel] = [],
        expenses: [FinanceExpense] = [],
        maintenance: [FinanceMaintenance] = [],
        paychecks: [FinancePaycheck] = []
    ) {
        self.loads = loads
        self.fuel = fuel
        self.expenses = expenses
        self.maintenance = maintenance
        self.paychecks = paychecks
    }

    public static let empty = FinanceRecords()

    /// True when the journal has any cost record at all (fuel, expense or maintenance).
    public var hasCostRecords: Bool { !fuel.isEmpty || !expenses.isEmpty || !maintenance.isEmpty }

    public var earliestDate: FinanceDate? {
        (loads.map(\.businessDate) + fuel.map(\.fillDate) + expenses.map(\.date)
            + maintenance.map(\.serviceDate) + paychecks.map(\.weekEndDate)).min()
    }

    public var latestDate: FinanceDate? {
        (loads.map(\.businessDate) + fuel.map(\.fillDate) + expenses.map(\.date)
            + maintenance.map(\.serviceDate) + paychecks.map(\.weekEndDate)).max()
    }
}

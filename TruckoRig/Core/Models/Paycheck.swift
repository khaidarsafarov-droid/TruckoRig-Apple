import Foundation
import Observation

/// A settlement payment received from the carrier.
@Observable
final class Paycheck: Identifiable {
    var id: UUID
    var amount: Double
    var date: Date
    var company: String?
    var notes: String?
    var weekNumber: Int
    var year: Int
    /// Settlement gross when the statement prints one. `amount` is the net the driver takes home.
    var grossAmount: Double?
    var driverName: String?
    var rawText: String?
    var sourceFileName: String?
    var updatedAt: Date
    /// Total deductions printed on the statement or typed by the driver.
    var deductions: Double?
    /// Paid miles on the statement.
    var miles: Double?
    /// Settlement date printed on the statement.
    var settlementDate: Date?

    init(
        id: UUID = UUID(),
        amount: Double,
        date: Date = Date(),
        company: String? = nil,
        notes: String? = nil,
        weekNumber: Int = 0,
        year: Int = 0,
        grossAmount: Double? = nil,
        driverName: String? = nil,
        rawText: String? = nil,
        sourceFileName: String? = nil,
        updatedAt: Date = Date(),
        deductions: Double? = nil,
        miles: Double? = nil,
        settlementDate: Date? = nil
    ) {
        self.id = id
        self.amount = amount
        self.date = date
        self.company = company
        self.notes = notes
        self.weekNumber = weekNumber
        self.year = year
        self.grossAmount = grossAmount
        self.driverName = driverName
        self.rawText = rawText
        self.sourceFileName = sourceFileName
        self.updatedAt = updatedAt
        self.deductions = deductions
        self.miles = miles
        self.settlementDate = settlementDate
    }

    var weekRef: WeekRef { WeekRef(weekNumber: weekNumber, year: year) }

    /// Ledger view used by the paycheck screen, CSV export and duplicate check.
    var figures: PaycheckFigures {
        PaycheckFigures(
            id: id.uuidString,
            week: weekRef,
            depositDate: date,
            net: amount,
            gross: grossAmount,
            deductions: deductions,
            miles: miles,
            settlementDate: settlementDate,
            company: company,
            driverName: driverName,
            notes: notes,
            sourceFileName: sourceFileName
        )
    }

    /// A detached copy, used to put a deleted row back on Undo.
    func copy() -> Paycheck {
        Paycheck(
            id: id,
            amount: amount,
            date: date,
            company: company,
            notes: notes,
            weekNumber: weekNumber,
            year: year,
            grossAmount: grossAmount,
            driverName: driverName,
            rawText: rawText,
            sourceFileName: sourceFileName,
            updatedAt: updatedAt,
            deductions: deductions,
            miles: miles,
            settlementDate: settlementDate
        )
    }

    func refreshWeek(week: TruckingWeek = TruckingWeek()) {
        let ref = week.week(for: date)
        weekNumber = ref.weekNumber
        year = ref.year
    }
}

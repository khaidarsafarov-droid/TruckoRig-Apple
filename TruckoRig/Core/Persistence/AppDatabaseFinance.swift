import Foundation
import GRDB

/// Paycheck, diesel, expense, and per-diem rows.
extension AppDatabase {
    static func fetchPaychecks(_ db: Database) throws -> [Paycheck] {
        try Row.fetchAll(db, sql: "SELECT * FROM paycheck ORDER BY date DESC").map(paycheck(from:))
    }


    static func fetchDiesel(_ db: Database) throws -> [Diesel] {
        try Row.fetchAll(db, sql: "SELECT * FROM diesel ORDER BY date DESC").map(diesel(from:))
    }


    static func fetchExpenses(_ db: Database) throws -> [MiscExpense] {
        try Row.fetchAll(db, sql: "SELECT * FROM misc_expense ORDER BY dateISO DESC, createdAt DESC")
            .map(expense(from:))
    }


    static func fetchPerDiem(_ db: Database) throws -> [PerDiemOverride] {
        try Row.fetchAll(db, sql: "SELECT * FROM per_diem_override ORDER BY isoDate ASC").map(override(from:))
    }


    static func upsert(_ db: Database, _ paycheck: Paycheck) throws {
        try execute(db, """
        INSERT INTO paycheck (
            id, amount, date, company, notes, weekNumber, year, updatedAt,
            grossAmount, driverName, rawText, sourceFileName, deductions, miles, settlementDate
        )
        VALUES (\(marks(15)))
        ON CONFLICT(id) DO UPDATE SET
            amount = excluded.amount, date = excluded.date, company = excluded.company,
            notes = excluded.notes, weekNumber = excluded.weekNumber, year = excluded.year,
            updatedAt = excluded.updatedAt, grossAmount = excluded.grossAmount,
            driverName = excluded.driverName, rawText = excluded.rawText,
            sourceFileName = excluded.sourceFileName, deductions = excluded.deductions,
            miles = excluded.miles, settlementDate = excluded.settlementDate
        """, [
            paycheck.id.uuidString, paycheck.amount, paycheck.date.timeIntervalSince1970, paycheck.company,
            paycheck.notes, paycheck.weekNumber, paycheck.year, paycheck.updatedAt.timeIntervalSince1970,
            paycheck.grossAmount, paycheck.driverName, paycheck.rawText, paycheck.sourceFileName,
            paycheck.deductions, paycheck.miles, paycheck.settlementDate?.timeIntervalSince1970,
        ])
    }


    static func upsert(_ db: Database, _ fill: Diesel) throws {
        try execute(db, """
        INSERT INTO diesel (
            id, gallons, totalCost, pricePerGallon, location, state, date, odometer, updatedAt,
            discountPricePerGallon, rawText, receiptFileName, sourceFileName, fillDateISO,
            printedTotalCents, printedPricePerGallonMills
        ) VALUES (\(marks(16)))
        ON CONFLICT(id) DO UPDATE SET
            gallons = excluded.gallons, totalCost = excluded.totalCost, pricePerGallon = excluded.pricePerGallon,
            location = excluded.location, state = excluded.state, date = excluded.date,
            odometer = excluded.odometer, updatedAt = excluded.updatedAt,
            discountPricePerGallon = excluded.discountPricePerGallon, rawText = excluded.rawText,
            receiptFileName = excluded.receiptFileName, sourceFileName = excluded.sourceFileName,
            fillDateISO = excluded.fillDateISO,
            printedTotalCents = excluded.printedTotalCents,
            printedPricePerGallonMills = excluded.printedPricePerGallonMills
        """, [
            fill.id.uuidString, fill.gallons, fill.totalCost, fill.pricePerGallon, fill.location, fill.state,
            fill.date.timeIntervalSince1970, fill.odometer, fill.updatedAt.timeIntervalSince1970,
            fill.discountPricePerGallon, fill.rawText, fill.receiptFileName, fill.sourceFileName,
            fill.fillDateISO, fill.printedTotalCents, fill.printedPricePerGallonMills,
        ])
    }


    /// Writes the new columns. `amount` and `date` keep a mirror so a downgrade still reads sane rows.
    static func upsert(_ db: Database, _ expense: MiscExpense) throws {
        try execute(db, """
        INSERT INTO misc_expense (
            id, amount, expenseDescription, date, receiptFileName, updatedAt,
            amountCents, dateISO, createdAt, category, reimbStatus, loadId
        )
        VALUES (\(marks(12)))
        ON CONFLICT(id) DO UPDATE SET
            amount = excluded.amount, expenseDescription = excluded.expenseDescription,
            date = excluded.date, receiptFileName = excluded.receiptFileName, updatedAt = excluded.updatedAt,
            amountCents = excluded.amountCents, dateISO = excluded.dateISO, category = excluded.category,
            reimbStatus = excluded.reimbStatus, loadId = excluded.loadId,
            createdAt = COALESCE(misc_expense.createdAt, excluded.createdAt)
        """, [
            expense.id.uuidString, expense.amount, expense.expenseDescription,
            expense.date.timeIntervalSince1970, expense.receiptFileName, expense.updatedAt.timeIntervalSince1970,
            expense.amountCents, expense.dateISO, expense.createdAt.timeIntervalSince1970,
            expense.category.rawValue, expense.reimbStatus.rawValue, expense.loadId?.uuidString,
        ])
    }


    static func paycheck(from row: Row) -> Paycheck {
        Paycheck(
            id: uuid(row, "id") ?? UUID(),
            amount: double(row, "amount") ?? 0,
            date: date(row, "date") ?? Date(timeIntervalSince1970: 0),
            company: string(row, "company"),
            notes: string(row, "notes"),
            weekNumber: int(row, "weekNumber") ?? 0,
            year: int(row, "year") ?? 0,
            grossAmount: double(row, "grossAmount"),
            driverName: string(row, "driverName"),
            rawText: string(row, "rawText"),
            sourceFileName: string(row, "sourceFileName"),
            updatedAt: date(row, "updatedAt") ?? Date(timeIntervalSince1970: 0),
            deductions: double(row, "deductions"),
            miles: double(row, "miles"),
            settlementDate: date(row, "settlementDate")
        )
    }


    static func diesel(from row: Row) -> Diesel {
        Diesel(
            id: uuid(row, "id") ?? UUID(),
            gallons: double(row, "gallons") ?? 0,
            totalCost: double(row, "totalCost") ?? 0,
            pricePerGallon: double(row, "pricePerGallon") ?? 0,
            location: string(row, "location"),
            state: string(row, "state"),
            date: date(row, "date") ?? Date(timeIntervalSince1970: 0),
            odometer: int(row, "odometer"),
            discountPricePerGallon: double(row, "discountPricePerGallon"),
            rawText: string(row, "rawText"),
            receiptFileName: string(row, "receiptFileName"),
            sourceFileName: string(row, "sourceFileName"),
            fillDateISO: string(row, "fillDateISO"),
            updatedAt: date(row, "updatedAt") ?? Date(timeIntervalSince1970: 0),
            printedTotalCents: int64(row, "printedTotalCents"),
            printedPricePerGallonMills: int64(row, "printedPricePerGallonMills")
        )
    }


    static func expense(from row: Row) -> MiscExpense {
        let updated = date(row, "updatedAt") ?? Date(timeIntervalSince1970: 0)
        let legacyDate = date(row, "date") ?? updated
        return MiscExpense(
            id: uuid(row, "id") ?? UUID(),
            amountCents: int64(row, "amountCents") ?? FinanceMetrics.cents(fromDollars: double(row, "amount") ?? 0),
            expenseDescription: string(row, "expenseDescription") ?? "",
            dateISO: string(row, "dateISO").flatMap { FinanceDate(iso: $0)?.iso }
                ?? FinanceDate.of(date: legacyDate).iso,
            category: ExpenseCategory(raw: string(row, "category")),
            reimbStatus: ReimbursementStatus(raw: string(row, "reimbStatus")),
            loadId: uuid(row, "loadId"),
            receiptFileName: string(row, "receiptFileName"),
            createdAt: date(row, "createdAt") ?? updated,
            updatedAt: updated
        )
    }


    static func override(from row: Row) -> PerDiemOverride {
        PerDiemOverride(isoDate: string(row, "isoDate") ?? "", included: bool(row, "included"))
    }
}

import Foundation

/// Writes for paychecks, fuel and maintenance.
@MainActor
struct FinanceRepository {

    let database: AppDatabase
    let week: TruckingWeek
    let saves: JournalSaveNotifier

    init(
        database: AppDatabase,
        week: TruckingWeek = TruckingWeek(),
        onDidSave: ((JournalTables) -> Void)? = nil,
        saves: JournalSaveNotifier? = nil
    ) {
        self.database = database
        self.week = week
        self.saves = saves ?? JournalSaveNotifier(deliver: onDidSave)
    }

    private func saved(_ tables: JournalTables) {
        saves.saved(tables)
    }

    // MARK: - Paychecks

    @discardableResult
    func addPaycheck(
        amount: Double,
        date: Date,
        company: String?,
        notes: String?,
        grossAmount: Double? = nil,
        driverName: String? = nil,
        rawText: String? = nil,
        sourceFileName: String? = nil
    ) throws -> Paycheck {
        let paycheck = Paycheck(
            amount: amount,
            date: date,
            company: company?.nonEmpty,
            notes: notes?.nonEmpty,
            grossAmount: grossAmount,
            driverName: driverName?.nonEmpty,
            rawText: rawText,
            sourceFileName: sourceFileName
        )
        paycheck.refreshWeek(week: week)
        try database.save(paycheck)
        saved(.paychecks)
        return paycheck
    }

    func update(
        _ paycheck: Paycheck,
        amount: Double,
        date: Date,
        company: String?,
        notes: String?,
        grossAmount: Double? = nil,
        driverName: String? = nil,
        rawText: String? = nil,
        sourceFileName: String? = nil
    ) throws {
        paycheck.amount = amount
        paycheck.date = date
        paycheck.company = company?.nonEmpty
        paycheck.notes = notes?.nonEmpty
        paycheck.grossAmount = grossAmount
        paycheck.driverName = driverName?.nonEmpty
        paycheck.rawText = rawText
        paycheck.sourceFileName = sourceFileName
        paycheck.updatedAt = Date()
        paycheck.refreshWeek(week: week)
        try database.save(paycheck)
        saved(.paychecks)
    }

    func delete(_ paycheck: Paycheck) throws {
        try database.delete(paycheck)
        saved(.paychecks)
    }

    // MARK: - Diesel

    @discardableResult
    func addDiesel(
        gallons: Double,
        totalCost: Double,
        pricePerGallon: Double,
        location: String?,
        state: String?,
        date: Date,
        odometer: Int?,
        discountPricePerGallon: Double? = nil,
        rawText: String? = nil,
        receiptFileName: String? = nil,
        sourceFileName: String? = nil
    ) throws -> Diesel {
        let fill = Diesel(
            gallons: gallons,
            totalCost: totalCost,
            pricePerGallon: pricePerGallon,
            location: location?.nonEmpty,
            state: state?.nonEmpty,
            date: date,
            odometer: odometer,
            discountPricePerGallon: discountPricePerGallon,
            rawText: rawText,
            receiptFileName: receiptFileName,
            sourceFileName: sourceFileName
        )
        try database.save(fill)
        saved(.diesel)
        return fill
    }

    func update(
        _ fill: Diesel,
        gallons: Double,
        totalCost: Double,
        pricePerGallon: Double,
        location: String?,
        state: String?,
        date: Date,
        odometer: Int?,
        discountPricePerGallon: Double? = nil,
        rawText: String? = nil,
        receiptFileName: String? = nil,
        sourceFileName: String? = nil
    ) throws {
        fill.gallons = gallons
        fill.totalCost = totalCost
        fill.pricePerGallon = pricePerGallon > 0 ? pricePerGallon : (gallons > 0 ? totalCost / gallons : 0)
        fill.location = location?.nonEmpty
        fill.state = state?.nonEmpty
        fill.date = date
        fill.odometer = odometer
        fill.discountPricePerGallon = discountPricePerGallon
        fill.rawText = rawText
        fill.receiptFileName = receiptFileName
        fill.sourceFileName = sourceFileName
        fill.updatedAt = Date()
        try database.save(fill)
        saved(.diesel)
    }

    func delete(_ fill: Diesel) throws {
        try database.delete(fill)
        saved(.diesel)
    }

    /// Adds imported fills. Pass the week's current rows to replace them, or an empty list to keep them.
    func importDiesel(removing existing: [Diesel], fills: [Diesel]) throws {
        for fill in existing {
            try database.delete(fill)
        }
        for fill in fills {
            try database.save(fill)
        }
        saved(.diesel)
    }

    // MARK: - Maintenance

    func addTask(_ task: MaintenanceTask) throws {
        try database.save(task)
        saved(.maintenance)
    }

    func complete(_ task: MaintenanceTask, now: Date = Date()) throws {
        var copy = task
        let millis = Int64(now.timeIntervalSince1970 * 1000)
        copy.isCompleted = true
        copy.completedAt = millis
        copy.updatedAt = millis
        try database.save(copy)
        saved(.maintenance)
    }

    @discardableResult
    func addExpense(amount: Double, description: String, date: Date, receiptFileName: String?) throws -> MiscExpense {
        let expense = MiscExpense(
            amount: amount,
            expenseDescription: description.trimmingCharacters(in: .whitespacesAndNewlines),
            date: date,
            receiptFileName: receiptFileName
        )
        try database.save(expense)
        saved(.expenses)
        return expense
    }

    func update(_ expense: MiscExpense, amount: Double, description: String, date: Date, receiptFileName: String?) throws {
        expense.amount = amount
        expense.expenseDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        expense.date = date
        expense.receiptFileName = receiptFileName
        expense.updatedAt = Date()
        try database.save(expense)
        saved(.expenses)
    }

    func delete(_ expense: MiscExpense) throws {
        try database.delete(expense)
        saved(.expenses)
    }

    /// Applies one calendar tap the way Android does: auto days flip off, manual days come back off.
    func togglePerDiem(isoDate: String, autoDates: Set<String>, effectiveDates: Set<String>) throws {
        switch PerDiemDayOverrides.mutationForToggle(isoDate: isoDate, autoDates: autoDates, effectiveDates: effectiveDates) {
        case .upsertIncluded:
            try database.savePerDiemOverride(isoDate: isoDate, included: true)
        case .upsertExcluded:
            try database.savePerDiemOverride(isoDate: isoDate, included: false)
        case .delete:
            try database.deletePerDiemOverride(isoDate: isoDate)
        }
        saved(.perDiem)
    }

    func delete(_ task: MaintenanceTask) throws {
        try database.delete(task)
        saved(.maintenance)
    }

    func addArchive(_ entries: [MaintenanceArchiveEntry]) throws {
        guard !entries.isEmpty else { return }
        for entry in entries {
            try database.save(entry)
        }
        saved(.maintenance)
    }

    /// Inserts or updates visit lines and deletes the ones the editor removed.
    /// Receipt files go away only when no remaining line still points at them.
    func saveVisit(_ entries: [MaintenanceArchiveEntry], removing ids: [String], store: MediaStore) throws {
        guard !entries.isEmpty || !ids.isEmpty else { return }
        let unused = try database.saveArchives(entries, removing: ids)
        for path in unused {
            store.deleteReceipt(relativePath: path)
        }
        saved(.maintenance)
    }

    func save(_ odometer: TruckOdometerState) throws {
        try database.save(odometer)
        saved(.maintenance)
    }

    func deleteVisit(ids: [String], store: MediaStore) throws {
        let paths = try database.deleteArchives(ids: ids)
        for path in paths {
            store.deleteReceipt(relativePath: path)
        }
        saved(.maintenance)
    }
}

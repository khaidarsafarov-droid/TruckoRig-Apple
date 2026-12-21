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

    /// Everything the paycheck editor saves. One shape for add and edit.
    struct PaycheckInput {
        var amount: Double
        var date: Date
        var company: String?
        var notes: String?
        var grossAmount: Double?
        var driverName: String?
        var rawText: String?
        var sourceFileName: String?
        var deductions: Double?
        var miles: Double?
        var settlementDate: Date?
    }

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
        try addPaycheck(PaycheckInput(
            amount: amount,
            date: date,
            company: company,
            notes: notes,
            grossAmount: grossAmount,
            driverName: driverName,
            rawText: rawText,
            sourceFileName: sourceFileName
        ))
    }

    /// Saves a new paycheck. `replacing` rows (the same week's old paycheck) are deleted in the
    /// same write, so nothing of theirs (gross, file) carries over.
    @discardableResult
    func addPaycheck(_ input: PaycheckInput, replacing: [Paycheck] = []) throws -> Paycheck {
        let paycheck = Paycheck(
            amount: input.amount,
            date: input.date,
            company: input.company?.nonEmpty,
            notes: input.notes?.nonEmpty,
            grossAmount: Self.positive(input.grossAmount),
            driverName: input.driverName?.nonEmpty,
            rawText: input.rawText,
            sourceFileName: input.sourceFileName?.nonEmpty,
            deductions: Self.positive(input.deductions),
            miles: Self.positive(input.miles),
            settlementDate: input.settlementDate
        )
        paycheck.refreshWeek(week: week)
        for old in replacing where old.id != paycheck.id {
            try database.delete(old)
        }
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
        try update(paycheck, with: PaycheckInput(
            amount: amount,
            date: date,
            company: company,
            notes: notes,
            grossAmount: grossAmount,
            driverName: driverName,
            rawText: rawText,
            sourceFileName: sourceFileName,
            deductions: paycheck.deductions,
            miles: paycheck.miles,
            settlementDate: paycheck.settlementDate
        ))
    }

    /// Edits a paycheck. The pay date is whatever the driver picked; it is never replaced by
    /// "now". The pay week moves only when the pay date itself changed.
    func update(_ paycheck: Paycheck, with input: PaycheckInput, replacing: [Paycheck] = []) throws {
        let dateChanged = paycheck.date != input.date
        paycheck.amount = input.amount
        paycheck.date = input.date
        paycheck.company = input.company?.nonEmpty
        paycheck.notes = input.notes?.nonEmpty
        paycheck.grossAmount = Self.positive(input.grossAmount)
        paycheck.driverName = input.driverName?.nonEmpty
        paycheck.rawText = input.rawText
        paycheck.sourceFileName = input.sourceFileName?.nonEmpty
        paycheck.deductions = Self.positive(input.deductions)
        paycheck.miles = Self.positive(input.miles)
        paycheck.settlementDate = input.settlementDate
        paycheck.updatedAt = Date()
        if dateChanged || paycheck.weekNumber <= 0 || paycheck.year <= 0 {
            paycheck.refreshWeek(week: week)
        }
        for old in replacing where old.id != paycheck.id {
            try database.delete(old)
        }
        try database.save(paycheck)
        saved(.paychecks)
    }

    func delete(_ paycheck: Paycheck) throws {
        try database.delete(paycheck)
        saved(.paychecks)
    }

    /// Undo for a delete: writes the same row back, id and pay date unchanged.
    func restore(_ paycheck: Paycheck) throws {
        try database.save(paycheck)
        saved(.paychecks)
    }

    private static func positive(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return value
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
        if date != fill.date {
            // A new picker value is the new fill date. An edit that keeps the date keeps fillDateISO.
            fill.fillDateISO = FinanceDate.of(date: date).iso
        }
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
        try database.replaceDiesel(removing: existing, with: fills)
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
    func addExpense(_ draft: MiscExpenseDraft, now: Date = Date()) throws -> MiscExpense {
        let expense = MiscExpense(
            amountCents: draft.amountCents,
            expenseDescription: draft.description.trimmingCharacters(in: .whitespacesAndNewlines),
            dateISO: draft.date.iso,
            category: draft.category,
            reimbStatus: draft.reimbStatus,
            loadId: draft.loadId,
            receiptFileName: draft.receiptFileName,
            createdAt: now,
            updatedAt: now
        )
        try database.save(expense)
        saved(.expenses)
        return expense
    }

    /// Keeps `id` and `createdAt`; only `updatedAt` moves.
    func update(_ expense: MiscExpense, with draft: MiscExpenseDraft, now: Date = Date()) throws {
        expense.amountCents = draft.amountCents
        expense.expenseDescription = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
        expense.dateISO = draft.date.iso
        expense.category = draft.category
        expense.reimbStatus = draft.reimbStatus
        expense.loadId = draft.loadId
        expense.receiptFileName = ExpenseRecordRules.receiptName(draft.receiptFileName)
        expense.updatedAt = now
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

    // MARK: - Taxes

    func saveTaxSettings(_ settings: TaxSettings) throws {
        try database.saveTaxSettings(settings)
        saved(.tax)
    }

    /// Ignores a quarter outside 1...4 or a non-positive amount (Android `recordPayment`).
    func recordTaxPayment(taxYear: Int, quarter: Int, amountCents: Int64, paidDate: FinanceDate, note: String) throws {
        guard (1...4).contains(quarter), amountCents > 0 else { return }
        let payment = TaxPayment(
            id: UUID().uuidString,
            taxYear: taxYear,
            quarter: quarter,
            amountCents: amountCents,
            paidDate: paidDate.iso,
            confirmationNote: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        try database.saveTaxPayment(payment)
        saved(.tax)
    }

    func deleteTaxPayment(id: String) throws {
        try database.deleteTaxPayment(id: id)
        saved(.tax)
    }

    func delete(_ task: MaintenanceTask) throws {
        try database.delete(task)
        saved(.maintenance)
    }

    /// Files the visit from the "Done" form and restarts or closes the reminder.
    /// Photos are copied into the app's folder first; nothing is kept if the write fails.
    func logService(
        entries: [MaintenanceArchiveEntry],
        task: MaintenanceTask,
        photos: [Data] = [],
        store: MediaStore
    ) throws {
        guard !entries.isEmpty else { return }
        let paths = try writePhotos(photos, store: store)
        let joined = paths.isEmpty ? nil : MaintenancePhotoPaths.join(paths)
        let withPhotos = entries.map { entry -> MaintenanceArchiveEntry in
            var copy = entry
            if let joined { copy.photoPath = joined }
            return copy
        }
        do {
            try database.logService(entries: withPhotos, task: task)
        } catch {
            for path in paths { store.deleteReceipt(relativePath: path) }
            throw error
        }
        saved(.maintenance)
    }

    /// A new visit typed by hand, with photos picked in the same form.
    func addVisit(_ entries: [MaintenanceArchiveEntry], photos: [Data], store: MediaStore) throws {
        guard !entries.isEmpty else { return }
        let paths = try writePhotos(photos, store: store)
        var rows = entries
        if !paths.isEmpty {
            let existing = MaintenancePhotoPaths.split(entries.first?.photoPath)
            let joined = MaintenancePhotoPaths.join(existing + paths)
            for index in rows.indices { rows[index].photoPath = joined }
        }
        do {
            try database.replaceArchives(ids: [], with: rows)
        } catch {
            for path in paths { store.deleteReceipt(relativePath: path) }
            throw error
        }
        saved(.maintenance)
    }

    private func writePhotos(_ photos: [Data], store: MediaStore) throws -> [String] {
        var paths: [String] = []
        do {
            for file in photos {
                let ext = file.starts(with: Data("%PDF".utf8)) ? "pdf" : "jpg"
                paths.append(
                    try store.writeReceipt(data: file, fileName: "maintenance_\(UUID().uuidString).\(ext)")
                )
            }
        } catch {
            for path in paths { store.deleteReceipt(relativePath: path) }
            throw error
        }
        return paths
    }

    func addArchive(_ entries: [MaintenanceArchiveEntry]) throws {
        guard !entries.isEmpty else { return }
        for entry in entries {
            try database.save(entry)
        }
        saved(.maintenance)
    }

    /// Saves an edited visit: the old lines are swapped for the new ones.
    func updateVisit(ids: [String], with entries: [MaintenanceArchiveEntry]) throws {
        guard !entries.isEmpty else { return }
        try database.replaceArchives(ids: ids, with: entries)
        saved(.maintenance)
    }

    /// Stores a copy of the photo in the app's own folder and attaches it to the visit.
    /// The photo is only kept and shown; nothing reads it.
    func addVisitPhoto(ids: [String], jpeg: Data, store: MediaStore) throws {
        guard !ids.isEmpty else { return }
        let path = try store.writeReceipt(data: jpeg, fileName: "maintenance_\(UUID().uuidString).jpg")
        do {
            _ = try database.updateArchivePhotos(ids: ids) { $0 + [path] }
        } catch {
            store.deleteReceipt(relativePath: path)
            throw error
        }
        saved(.maintenance)
    }

    /// Detaches one photo from the visit and removes its file.
    func removeVisitPhoto(ids: [String], path: String, store: MediaStore) throws {
        let unused = try database.updateArchivePhotos(ids: ids) { $0.filter { $0 != path } }
        for orphan in unused {
            store.deleteReceipt(relativePath: orphan)
        }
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

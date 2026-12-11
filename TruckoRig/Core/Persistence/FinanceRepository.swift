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
            for jpeg in photos {
                paths.append(try store.writeReceipt(data: jpeg, fileName: "maintenance_\(UUID().uuidString).jpg"))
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

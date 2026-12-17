import Foundation

/// Rows a file restore writes. Maintenance is replaced only when the backup schema carries it.
struct BackupJournalPlan {
    var loads: [Load]
    var paychecks: [Paycheck]
    var diesel: [Diesel]
    var replaceMaintenance: Bool
    var maintenanceTasks: [MaintenanceTask]
    var maintenanceArchive: [MaintenanceArchiveEntry]
    /// `nil` when the file does not carry the table: the phone's rows stay.
    var miscExpenses: [MiscExpense]? = nil
    var perDiemOverrides: [PerDiemOverride]? = nil
    /// `nil` when the file has no `taxProfile` / `taxPayments`: the phone's stay.
    var taxSettings: TaxSettings? = nil
    var taxPayments: [TaxPayment]? = nil
    /// Applied with the settings. `nil`: the file has no `rateMapPrefs`.
    var pendingRateMapPrefs: RateMapPrefs? = nil
    /// Applied only after the journal write commits.
    var pendingSettings: BackupAppSettings?
    /// Applied with the settings. `nil`: the file has no list and the phone keeps its own.
    var pendingOffDutyWeeks: [String]? = nil
    /// Applied with the settings. `nil`: the file has none and the phone keeps its own.
    var pendingOdometerCalibration: BackupOdometerCalibration? = nil
    var identityBook: BackupIdentityBook = BackupIdentityBook()
}

/// iOS journal ↔ Android `BackupData`.
///
/// Photos, scans and receipt bytes stay on the phone. The file keeps the path and OCR text
/// Android already stores on a maintenance archive row, and nothing else.
enum BackupJournalMapper {

    static func export(
        graph: AppDatabase.StoredGraph,
        settings: AppSettings,
        identity: BackupIdentityStore,
        accountId: String,
        exportedAt: Int64,
        includePhotos: Bool = false
    ) -> BackupData {
        var book = identity.load()
        var usedStops = Set<Int>()
        var usedPenalties = Set<Int>()
        var usedPaychecks = Set<Int>()
        var usedDiesel = Set<Int>()
        var usedMaintenance = Set<Int64>()

        let loads = graph.loads.map { load in
            exportLoad(
                load,
                book: &book,
                usedStops: &usedStops,
                usedPenalties: &usedPenalties
            )
        }
        let paychecks = graph.paychecks.map { paycheck in
            exportPaycheck(paycheck, settings: settings, book: &book, used: &usedPaychecks)
        }
        let diesel = graph.diesel.map { fill in
            exportDiesel(fill, settings: settings, book: &book, used: &usedDiesel)
        }
        let tasks = graph.maintenance.map { task in
            exportTask(task, book: &book, used: &usedMaintenance)
        }
        let archive = graph.maintenanceArchive.map { entry in
            exportArchive(entry, book: &book, used: &usedMaintenance)
        }
        let loadIds = Dictionary(
            zip(graph.loads.map(\.id), loads.map(\.id)), uniquingKeysWith: { first, _ in first }
        )
        let expenses = exportExpenses(graph.expenses, loadIds: loadIds)
        let linkTables: [ScanLinkType: [String: String]] = [
            .load: pairs(graph.loads.map(\.id.uuidString), loads.map(\.id)),
            .expense: pairs(expenses.compactMap(\.uuid), expenses.filter { $0.uuid != nil }.map { String($0.id) }),
            .diesel: pairs(graph.diesel.map(\.id.uuidString), diesel.map { String($0.id) }),
            .paycheck: pairs(graph.paychecks.map(\.id.uuidString), paychecks.map { String($0.id) }),
        ]
        adoptStoredThemeIfNeeded(settings, extra: &book.settingsExtra)
        identity.save(book)
        return BackupData(
            schemaVersion: BackupSchema.current,
            version: BackupSchema.current,
            exportedAt: exportedAt,
            accountId: accountId,
            loads: loads,
            paychecks: paychecks,
            diesel: diesel,
            maintenanceTasks: tasks,
            maintenanceArchive: archive,
            appSettings: exportSettings(settings, extra: book.settingsExtra),
            miscExpenses: expenses,
            perDiemOverrides: graph.perDiemOverrides.map {
                BackupPerDiemOverride(date: $0.isoDate, included: $0.included)
            },
            paycheckOffDutyWeeks: settings.paycheckOffDutyWeeks,
            odometerCalibration: settings.odometerCalibration.map {
                BackupOdometerCalibration(value: $0.value, at: $0.at)
            },
            taxProfile: graph.taxSettings.map(BackupTaxProfile.init(settings:)),
            taxPayments: graph.taxPayments.map(BackupTaxPayment.init(payment:)),
            rateMapPrefs: BackupRateMapPrefs(prefs: settings.rateMapPrefs),
            scans: graph.scans.map { exportScan($0, loadIds: loadIds, links: linkTables) },
            // Photo rows only travel in a .zip, next to their files (GB-138 5.1); plain JSON stays as before.
            photos: includePhotos ? graph.photos.map { exportPhoto($0, loadIds: loadIds) } : nil
        )
    }

    private static func exportPhoto(_ photo: Photo, loadIds: [UUID: String]) -> BackupPhoto {
        BackupPhoto(
            id: photo.id.uuidString,
            fileName: photo.fileName,
            filePath: photo.filePath ?? PhotoCapture.relativePath(fileName: photo.fileName),
            latitude: photo.latitude ?? 0,
            longitude: photo.longitude ?? 0,
            city: photo.city,
            state: photo.state,
            zipCode: photo.zipCode,
            timestamp: millis(photo.timestamp),
            loadId: (photo.loadId ?? photo.load?.id).flatMap { loadIds[$0] },
            docTag: photo.docTag
        )
    }

    static func importBackup(
        _ backup: BackupData,
        settings: AppSettings,
        identity: BackupIdentityStore,
        now: Date = Date()
    ) -> BackupJournalPlan {
        var book = identity.load()
        let loads = backup.loads.map { importLoad($0, book: &book, now: now) }
        let paychecks = backup.paychecks.map { importPaycheck($0, book: &book, now: now) }
        let diesel = backup.diesel.map { importDiesel($0, book: &book, now: now) }
        let tasks = backup.maintenanceTasks.map { importTask($0, book: &book) }
        let archive = backup.maintenanceArchive.map { importArchive($0, book: &book) }
        // Week numbers are rewritten on the rows that this file will insert. The phone's
        // settings and identity book stay as they are until that write commits.
        if let incoming = backup.appSettings,
           let day = incoming.loadWeekStartDay,
           let start = weekStart(day),
           start != settings.weekStart {
            let trucking = TruckingWeek(weekStart: start)
            for load in loads {
                load.refreshDerivedFields(week: trucking)
            }
            for paycheck in paychecks {
                paycheck.refreshWeek(week: trucking)
            }
        }
        var plan = BackupJournalPlan(
            loads: loads,
            paychecks: paychecks,
            diesel: diesel,
            replaceMaintenance: BackupDataCodec.carriesMaintenance(backup),
            maintenanceTasks: tasks,
            maintenanceArchive: archive,
            miscExpenses: backup.miscExpenses.map { rows in
                rows.map { importExpense($0, loadUUIDs: book.loadUUIDByAndroid) }
            },
            perDiemOverrides: backup.perDiemOverrides.map { rows in
                rows.filter { !$0.date.isEmpty }.map { PerDiemOverride(isoDate: $0.date, included: $0.included) }
            },
            pendingSettings: backup.appSettings,
            pendingOffDutyWeeks: backup.paycheckOffDutyWeeks,
            pendingOdometerCalibration: backup.odometerCalibration,
            identityBook: book
        )
        plan.taxSettings = backup.taxProfile?.settings
        plan.taxPayments = backup.taxPayments.map { rows in rows.filter(\.isValid).map(\.payment) }
        plan.pendingRateMapPrefs = backup.rateMapPrefs?.prefs
        return plan
    }

    /// Writes settings and the identity book. Call only after `applyBackupJournal` commits.
    static func commitSideEffects(
        _ plan: BackupJournalPlan,
        settings: AppSettings,
        identity: BackupIdentityStore
    ) {
        var book = plan.identityBook
        if let incoming = plan.pendingSettings {
            apply(incoming, to: settings, extra: &book.settingsExtra)
        }
        if let prefs = plan.pendingRateMapPrefs {
            settings.rateMapPrefs = prefs
        }
        if let weeks = plan.pendingOffDutyWeeks {
            settings.paycheckOffDutyWeeks = Array(Set(weeks.filter(PaycheckOffDuty.isWeekKey))).sorted()
        }
        if let calibration = plan.pendingOdometerCalibration, calibration.value > 0, calibration.at > 0 {
            settings.odometerCalibration = OdometerCalibration(value: calibration.value, at: calibration.at)
        }
        identity.save(book)
    }

    // MARK: - Scans

    private static func pairs(_ keys: [String], _ values: [String]) -> [String: String] {
        Dictionary(zip(keys, values), uniquingKeysWith: { first, _ in first })
    }

    /// Android `BackupScan`. Load and record links are rewritten to the ids written in this file.
    private static func exportScan(
        _ scan: Scan,
        loadIds: [UUID: String],
        links: [ScanLinkType: [String: String]]
    ) -> BackupScan {
        let linkId = BackupScanLinks.translate(type: scan.linkedEntityType, id: scan.linkedEntityId, tables: links)
        return BackupScan(
            id: scan.id.uuidString,
            fileName: scan.fileName,
            filePath: scan.filePath ?? ScanCapture.relativePath(fileName: scan.fileName),
            timestamp: millis(scan.timestamp),
            fileSizeBytes: scan.fileSizeBytes,
            pageCount: scan.pageCount,
            // A token in a scanned page must never reach the file (the iCloud secret check would refuse it all).
            ocrText: ICloudMediaPolicy.redactBackupText(scan.ocrText ?? ""),
            loadId: (scan.loadId ?? scan.load?.id).flatMap { loadIds[$0] },
            category: scan.category,
            linkedEntityType: linkId == nil ? nil : scan.linkedEntityType,
            linkedEntityId: linkId,
            docTag: scan.docTag
        )
    }

    /// Restores scan rows after the journal commits. A scan already on this phone (same file name) gets
    /// the file's category, load and record link; a missing row is added only when its file is here
    /// (iCloud media brings the bytes otherwise). Returns how many rows changed.
    @discardableResult
    static func restoreScans(
        _ backup: BackupData,
        plan: BackupJournalPlan,
        database: AppDatabase,
        media: MediaStore
    ) throws -> Int {
        guard let rows = backup.scans, !rows.isEmpty else { return 0 }
        let book = plan.identityBook
        let loadIds = Set(plan.loads.map(\.id.uuidString))
        var expenseIds: [String: String] = [:]
        for row in backup.miscExpenses ?? [] {
            let uuid = row.uuid.flatMap(UUID.init(uuidString:))
                ?? BackupIdentity.deterministicUUID("misc-expense-\(row.id)")
            expenseIds[String(row.id)] = uuid.uuidString
        }
        let tables: [ScanLinkType: [String: String]] = [
            .load: book.loadUUIDByAndroid.filter { loadIds.contains($0.value) },
            .expense: expenseIds,
            .diesel: book.dieselUUIDByAndroid,
            .paycheck: book.paycheckUUIDByAndroid,
        ]
        var changed = 0
        for row in rows where !row.fileName.isEmpty {
            let linkId = BackupScanLinks.translate(type: row.linkedEntityType, id: row.linkedEntityId, tables: tables)
            let loadId = row.loadId.flatMap { tables[.load]?[$0] }.flatMap(UUID.init(uuidString:))
            let scan: Scan
            if let existing = try database.scan(fileName: row.fileName) {
                scan = existing
            } else if media.existingFile(fileName: row.fileName, filePath: row.filePath, kind: .scan) != nil {
                scan = Scan(
                    id: UUID(uuidString: row.id) ?? BackupIdentity.deterministicUUID("scan-\(row.id)"),
                    fileName: row.fileName,
                    filePath: ScanCapture.relativePath(fileName: row.fileName),
                    ocrText: row.ocrText.isEmpty ? nil : row.ocrText,
                    timestamp: instant(row.timestamp) ?? Date(timeIntervalSince1970: 0),
                    fileSizeBytes: row.fileSizeBytes,
                    pageCount: max(row.pageCount, 1)
                )
            } else {
                continue
            }
            scan.category = ScanDocumentCategory.fromStored(row.category).rawValue
            // An older file has no tag; it never clears one set on this phone.
            if let tag = row.docTag { scan.docTag = tag }
            if let loadId { scan.loadId = loadId }
            if let linkId {
                scan.linkedEntityType = row.linkedEntityType
                scan.linkedEntityId = linkId
            }
            // iCloud media rows arrive without recognized text; the file's text fills only a blank one.
            if (scan.ocrText ?? "").isEmpty, !row.ocrText.isEmpty { scan.ocrText = row.ocrText }
            try database.save(scan)
            changed += 1
        }
        return changed
    }

    // MARK: - Media from a .zip (GB-138 5.1 / 5.5)

    /// Copies media/photos/<id> and media/scans/<id> from an Android "backup with media" into the
    /// phone's photo and scan folders under each row's file name. A file already on the phone is
    /// kept. One unreadable entry is skipped, not fatal. Returns the number of files written.
    @discardableResult
    static func importArchiveMedia(_ archive: Data, backup: BackupData, media: MediaStore) -> Int {
        var targets: [String: (fileName: String, kind: MediaStore.Kind)] = [:]
        for row in backup.photos ?? [] where !row.id.isEmpty && !row.fileName.isEmpty {
            targets[BackupZipArchive.photoPrefix + row.id] = (row.fileName, .photo)
        }
        for row in backup.scans ?? [] where !row.id.isEmpty && !row.fileName.isEmpty {
            targets[BackupZipArchive.scanPrefix + row.id] = (row.fileName, .scan)
        }
        guard !targets.isEmpty else { return 0 }
        var written = 0
        do {
            try BackupZipArchive.forEach(in: archive, named: Set(targets.keys)) { name, bytes in
                guard let target = targets[name], !bytes.isEmpty,
                      media.existingFile(fileName: target.fileName, filePath: nil, kind: target.kind) == nil
                else { return }
                if (try? media.write(bytes, fileName: target.fileName, kind: target.kind)) != nil {
                    written += 1
                }
            }
        } catch {
            AppLog.media.notice("Backup restore: media in the archive could not be read")
        }
        return written
    }

    /// Photo rows from photos[] whose file is on the phone (from the .zip or already there).
    /// GPS, place and time come from the row; the photo is linked to its restored load.
    @discardableResult
    static func restorePhotos(
        _ backup: BackupData,
        plan: BackupJournalPlan,
        database: AppDatabase,
        media: MediaStore
    ) throws -> Int {
        guard let rows = backup.photos, !rows.isEmpty else { return 0 }
        let loadIds = Set(plan.loads.map(\.id.uuidString))
        let loadTable = plan.identityBook.loadUUIDByAndroid.filter { loadIds.contains($0.value) }
        let existing = try database.fetchGraph().photos
        var knownIds = Set(existing.map(\.id))
        var knownNames = Set(existing.map(\.fileName))
        var added = 0
        for row in rows where !row.fileName.isEmpty {
            let id = UUID(uuidString: row.id) ?? BackupIdentity.deterministicUUID("photo-\(row.id)")
            let loadId = row.loadId.flatMap { loadTable[$0] }.flatMap(UUID.init(uuidString:))
            // A photo already on this phone keeps its row; the file fills only a blank tag or load link.
            if let local = existing.first(where: { $0.id == id || $0.fileName == row.fileName }) {
                if fillBlanks(local, docTag: row.docTag, loadId: loadId) {
                    try database.save(local)
                    added += 1
                }
                continue
            }
            guard !knownIds.contains(id), !knownNames.contains(row.fileName),
                  media.existingFile(fileName: row.fileName, filePath: nil, kind: .photo) != nil
            else { continue }
            let photo = Photo(
                id: id,
                fileName: row.fileName,
                filePath: PhotoCapture.relativePath(fileName: row.fileName),
                latitude: row.latitude == 0 && row.longitude == 0 ? nil : row.latitude,
                longitude: row.latitude == 0 && row.longitude == 0 ? nil : row.longitude,
                city: row.city,
                state: row.state,
                zipCode: row.zipCode,
                timestamp: instant(row.timestamp) ?? Date(timeIntervalSince1970: 0)
            )
            photo.loadId = loadId
            photo.docTag = row.docTag
            try database.save(photo)
            knownIds.insert(id)
            knownNames.insert(row.fileName)
            added += 1
        }
        return added
    }

    private static func fillBlanks(_ photo: Photo, docTag: String?, loadId: UUID?) -> Bool {
        var changed = false
        if photo.docTag == nil, let docTag {
            photo.docTag = docTag
            changed = true
        }
        if photo.loadId == nil, let loadId {
            photo.loadId = loadId
            changed = true
        }
        return changed
    }

    // MARK: - Misc expenses

    /// Android ids are positive Ints. They are derived from the iOS UUID, which travels as `uuid`.
    /// `loadId` is the linked load's id in this file's `loads[]`; a link to a missing load is dropped.
    private static func exportExpenses(_ expenses: [MiscExpense], loadIds: [UUID: String]) -> [BackupMiscExpense] {
        var saved: [String: Int] = [:]
        var used = Set<Int>()
        return expenses.sorted { $0.id.uuidString < $1.id.uuidString }.map { expense in
            let model = ExpenseBackupModel(
                amountCents: expense.amountCents,
                description: expense.expenseDescription,
                date: expense.financeDate,
                category: expense.category,
                reimbStatus: expense.reimbStatus,
                loadId: expense.loadId.flatMap { loadIds[$0] },
                receiptFileName: ExpenseRecordRules.receiptName(expense.receiptFileName),
                createdAtMillis: millis(expense.createdAt),
                updatedAtMillis: millis(expense.updatedAt)
            )
            return model.backupRow(
                id: BackupIdentity.positiveInt(for: expense.id.uuidString, saved: &saved, used: &used),
                uuid: expense.id.uuidString
            )
        }
    }

    /// Spec read rules: defaults, bare receipt name (resolved by name on this phone), createdAt kept.
    private static func importExpense(_ row: BackupMiscExpense, loadUUIDs: [String: String]) -> MiscExpense {
        let id = row.uuid.flatMap(UUID.init(uuidString:))
            ?? BackupIdentity.deterministicUUID("misc-expense-\(row.id)")
        let model = ExpenseBackupModel(row: row, zone: .current)
        return MiscExpense(
            id: id,
            amountCents: model.amountCents,
            expenseDescription: model.description,
            dateISO: model.date.iso,
            category: model.category,
            reimbStatus: model.reimbStatus,
            loadId: model.loadId.flatMap { loadUUIDs[$0] }.flatMap(UUID.init(uuidString:)),
            receiptFileName: model.receiptFileName,
            createdAt: instant(model.createdAtMillis) ?? Date(timeIntervalSince1970: 0),
            updatedAt: instant(model.updatedAtMillis) ?? instant(model.createdAtMillis)
                ?? Date(timeIntervalSince1970: 0)
        )
    }

    private static func isoDay(_ date: Date) -> String {
        DateFormatCache.string(
            from: date,
            pattern: "yyyy-MM-dd",
            locale: Locale(identifier: "en_US_POSIX"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: .current
        )
    }

    // MARK: - Loads

    private static func exportLoad(
        _ load: Load,
        book: inout BackupIdentityBook,
        usedStops: inout Set<Int>,
        usedPenalties: inout Set<Int>
    ) -> BackupLoad {
        let androidID = androidLoadID(load.id, book: &book)
        let extra = BackupLoadExtra(
            equipmentType: load.equipmentType,
            deadheadMiles: load.deadheadMiles,
            disputeApplyToLoad: load.disputeApplyToLoad,
            disputeAmountApplied: load.disputeAmountApplied
        )
        book.loadExtras[load.id.uuidString] = extra
        let stops = (load.stops ?? []).sorted { $0.stopNumber < $1.stopNumber }
        let pickups = stops.filter { $0.type == .pickup }
        let deliveries = stops.filter { $0.type == .delivery }
        let first = cityState(pickups.first) ?? load.pointA ?? ""
        let last = cityState(deliveries.last) ?? load.pointB ?? ""
        let route: String
        if !first.isEmpty, !last.isEmpty {
            route = "\(first) → \(last)"
        } else if let pointA = load.pointA, let pointB = load.pointB, !pointA.isEmpty, !pointB.isEmpty {
            route = "\(pointA) → \(pointB)"
        } else {
            route = ""
        }
        let duration = load.durationDays
        let pace: Int64
        if duration > 0 {
            let days = max(1, Int(duration.rounded(.up)))
            pace = MoneyCents.fromDollars(load.totalRate).dividedBy(days).cents
        } else {
            pace = 0
        }
        let driveStops = stops.map { stop in
            exportStop(stop, loadID: androidID, book: &book, used: &usedStops)
        }
        let penalties = (load.penalties ?? []).map { penalty in
            exportPenalty(penalty, loadID: androidID, book: &book, used: &usedPenalties)
        }
        return BackupLoad(
            id: androidID,
            tripId: load.tripId,
            date: DateUtils.isoDay(load.date),
            totalRateCents: MoneyCents.fromDollars(load.totalRate).cents,
            totalMiles: load.totalMiles,
            pointA: first.isEmpty ? (load.pointA ?? "") : first,
            pointB: last.isEmpty ? (load.pointB ?? "") : last,
            puCount: stops.isEmpty ? load.puCount : pickups.count,
            delCount: stops.isEmpty ? load.delCount : deliveries.count,
            weekNumber: load.weekNumber,
            year: load.year,
            rawMessage: load.rawMessage ?? "",
            parsedAt: millis(load.parsedAt),
            updatedAt: millis(load.updatedAt),
            route: route,
            firstPuCityState: first,
            lastDelCityState: last,
            durationDays: duration,
            paceCents: pace,
            stopCount: stops.count,
            isDispute: load.isDispute,
            disputeResponseDate: load.disputeResponseDate.map { DateUtils.isoDay($0) },
            disputeCompleted: load.disputeCompleted,
            disputeAmountCents: load.disputeAmount.map { MoneyCents.fromDollars($0).cents },
            disputeApplyToLoad: extra.disputeApplyToLoad,
            disputeAmountApplied: extra.disputeAmountApplied,
            actualFinishDate: load.actualFinishDate.map(finishString),
            stops: driveStops,
            penalties: penalties,
            equipmentType: extra.equipmentType,
            deadheadMiles: extra.deadheadMiles,
            isCancelled: load.isCancelled,
            cancelledAt: load.cancelledAt.map(millis),
            originalRateCents: load.originalRate.map { MoneyCents.fromDollars($0).cents },
            originalMiles: load.originalMiles,
            pickupDate: LoadPickupDate.valid(load.pickupDate),
            rateConFileName: blankToNil(load.rateConFileName),
            broker: LoadBooking.clean(load.broker),
            pickupWindow: LoadBooking.clean(load.pickupWindow),
            deliveryWindow: LoadBooking.clean(load.deliveryWindow)
        )
    }

    private static func exportStop(
        _ stop: Stop,
        loadID: String,
        book: inout BackupIdentityBook,
        used: inout Set<Int>
    ) -> BackupStop {
        let androidID = BackupIdentity.positiveInt(for: stop.id.uuidString, saved: &book.stopIntByUUID, used: &used)
        return BackupStop(
            id: androidID,
            loadId: loadID,
            stopNumber: stop.stopNumber,
            type: stop.type.rawValue,
            puNumber: blankToNil(stop.puNumber),
            note: blankToNil(stop.note),
            scheduledTime: stop.scheduledTimeRaw ?? "",
            timezone: stop.timezone ?? "",
            facilityCode: blankToNil(stop.facility),
            fullAddress: stop.fullAddress,
            city: stop.city,
            state: stop.state,
            zip: stop.zip ?? ""
        )
    }

    private static func exportPenalty(
        _ penalty: Penalty,
        loadID: String,
        book: inout BackupIdentityBook,
        used: inout Set<Int>
    ) -> BackupPenalty {
        let androidID = BackupIdentity.positiveInt(
            for: penalty.id.uuidString,
            saved: &book.penaltyIntByUUID,
            used: &used
        )
        book.penaltyDates[penalty.id.uuidString] = penalty.date.timeIntervalSince1970
        return BackupPenalty(
            id: androidID,
            loadId: loadID,
            description: penalty.summary,
            amountCents: MoneyCents.fromDollars(penalty.amount).cents
        )
    }

    private static func importLoad(_ load: BackupLoad, book: inout BackupIdentityBook, now: Date) -> Load {
        let id = loadUUID(load.id, book: &book)
        book.loadExtras[id.uuidString] = BackupLoadExtra(
            equipmentType: load.equipmentType,
            deadheadMiles: load.deadheadMiles,
            disputeApplyToLoad: load.disputeApplyToLoad,
            disputeAmountApplied: load.disputeAmountApplied
        )
        let date = noon(load.date) ?? now
        let imported = Load(
            id: id,
            tripId: load.tripId.isEmpty ? load.id : load.tripId,
            date: date,
            totalRate: Double(load.totalRateCents) / 100,
            totalMiles: load.totalMiles,
            pointA: blankToNil(load.pointA),
            pointB: blankToNil(load.pointB),
            puCount: load.puCount,
            delCount: load.delCount,
            stopCount: load.stops.isEmpty ? load.stopCount : load.stops.count,
            weekNumber: load.weekNumber,
            year: load.year,
            rawMessage: blankToNil(load.rawMessage),
            parsedAt: instant(load.parsedAt) ?? date,
            updatedAt: instant(load.updatedAt) ?? date,
            isDispute: load.isDispute,
            disputeCompleted: load.disputeCompleted,
            disputeResponseDate: load.disputeResponseDate.flatMap { noon($0) },
            disputeAmount: load.disputeAmountCents.map { Double($0) / 100 },
            disputeApplyToLoad: load.disputeApplyToLoad,
            disputeAmountApplied: load.disputeAmountApplied,
            equipmentType: load.equipmentType,
            deadheadMiles: load.deadheadMiles,
            actualFinishDate: load.actualFinishDate.flatMap(parseFinish),
            durationDays: load.durationDays,
            isCancelled: load.isCancelled,
            cancelledAt: load.cancelledAt.flatMap(instant),
            originalRate: load.originalRateCents.map { Double($0) / 100 },
            originalMiles: load.originalMiles,
            pickupDate: LoadPickupDate.valid(load.pickupDate),
            rateConFileName: blankToNil(load.rateConFileName),
            broker: LoadBooking.clean(load.broker),
            pickupWindow: LoadBooking.clean(load.pickupWindow),
            deliveryWindow: LoadBooking.clean(load.deliveryWindow)
        )
        imported.stops = load.stops.map { importStop($0, loadID: id, loadDate: date, book: &book) }
        // Stop appointments carry instants again. Only the PU/DEL caches are filled here: the
        // file's own date, week and duration stay exactly as they were saved.
        imported.firstPickupAt = imported.pickups.compactMap(\.scheduledTime).min()
        imported.lastDeliveryAt = imported.deliveries.compactMap(\.scheduledTime).max()
        imported.penalties = load.penalties.map { importPenalty($0, loadID: id, fallback: date, book: &book) }
        return imported
    }

    private static func importStop(
        _ stop: BackupStop,
        loadID: UUID,
        loadDate: Date,
        book: inout BackupIdentityBook
    ) -> Stop {
        let key = "\(loadID.uuidString)#\(stop.id)"
        let id: UUID
        if let saved = book.stopUUIDByKey[key], let uuid = UUID(uuidString: saved) {
            id = uuid
        } else {
            id = UUID()
            book.stopUUIDByKey[key] = id.uuidString
        }
        book.stopIntByUUID[id.uuidString] = stop.id
        let imported = Stop(
            id: id,
            type: StopType(rawValue: stop.type) ?? .pickup,
            stopNumber: stop.stopNumber,
            puNumber: stop.puNumber,
            note: stop.note,
            facility: stop.facilityCode,
            fullAddress: stop.fullAddress,
            city: stop.city,
            state: stop.state,
            zip: blankToNil(stop.zip),
            scheduledTime: scheduledInstant(stop.scheduledTime, loadDate: loadDate),
            scheduledTimeRaw: blankToNil(stop.scheduledTime),
            timezone: blankToNil(stop.timezone)
        )
        return imported
    }

    /// The backup keeps the schedule only as printed text (`07/06 08:00 EDT`, `2026-07-06 08:00`).
    /// Without resolving it a restored trip had no appointment times, so every load collapsed to
    /// one day (on-road days, per diem, daily yield) and showed no PU/DEL times. Yearless Relay
    /// text takes the year nearest the load's date, which keeps a 12/31 → 01/03 trip together.
    static func scheduledInstant(_ raw: String, loadDate: Date) -> Date? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return RelayTimeParser().resolve(text, reference: loadDate)?.date
    }

    private static func importPenalty(
        _ penalty: BackupPenalty,
        loadID: UUID,
        fallback: Date,
        book: inout BackupIdentityBook
    ) -> Penalty {
        let key = "\(loadID.uuidString)#\(penalty.id)"
        let id: UUID
        if let saved = book.penaltyUUIDByKey[key], let uuid = UUID(uuidString: saved) {
            id = uuid
        } else {
            id = UUID()
            book.penaltyUUIDByKey[key] = id.uuidString
        }
        book.penaltyIntByUUID[id.uuidString] = penalty.id
        let date = book.penaltyDates[id.uuidString].map { Date(timeIntervalSince1970: $0) } ?? fallback
        return Penalty(
            id: id,
            summary: penalty.description,
            amount: Double(penalty.amountCents) / 100,
            date: date
        )
    }

    // MARK: - Paychecks and diesel

    private static func exportPaycheck(
        _ paycheck: Paycheck,
        settings: AppSettings,
        book: inout BackupIdentityBook,
        used: inout Set<Int>
    ) -> BackupPaycheck {
        let androidID = BackupIdentity.positiveInt(
            for: paycheck.id.uuidString,
            saved: &book.paycheckIntByUUID,
            used: &used
        )
        var extra = book.paycheckExtras[paycheck.id.uuidString] ?? BackupPaycheckExtra()
        extra.company = paycheck.company
        extra.notes = paycheck.notes
        let range = payWeekRange(paycheck, week: settings.truckingWeek)
        // A label saved from an Android file is reused only while the row is still in that week.
        let sameWeek = extra.weekStartDate == DateUtils.isoDay(range.start)
        let label = (sameWeek ? extra.weekLabel : nil) ?? weekLabel(start: range.start, end: range.end)
        let start = DateUtils.isoDay(range.start)
        let end = (sameWeek ? extra.weekEndDate : nil) ?? DateUtils.isoDay(range.end)
        extra.weekLabel = label
        extra.weekStartDate = start
        extra.weekEndDate = end
        if extra.addedAt == nil { extra.addedAt = millis(paycheck.updatedAt) }
        book.paycheckExtras[paycheck.id.uuidString] = extra
        book.paycheckUUIDByAndroid[String(androidID)] = paycheck.id.uuidString
        return BackupPaycheck(
            id: androidID,
            weekNumber: paycheck.weekNumber,
            year: paycheck.year,
            weekLabel: label,
            weekStartDate: start,
            weekEndDate: end,
            driverName: blankToNil(paycheck.driverName),
            grossAmountCents: paycheck.grossAmount.map { MoneyCents.fromDollars($0).cents },
            netAmountCents: MoneyCents.fromDollars(paycheck.amount).cents,
            rawExtractedText: paycheck.rawText ?? "",
            sourceFileName: blankToNil(paycheck.sourceFileName),
            addedAt: extra.addedAt ?? millis(paycheck.updatedAt),
            sourceFilePath: extra.sourceFilePath,
            company: blankToNil(paycheck.company),
            notes: blankToNil(paycheck.notes),
            depositDate: millis(paycheck.date),
            deductions: paycheck.deductions,
            miles: paycheck.miles,
            settlementDate: paycheck.settlementDate.map(millis)
        )
    }

    /// The stored pay week. Falls back to the week of the pay date for a row without one.
    private static func payWeekRange(_ paycheck: Paycheck, week: TruckingWeek) -> (start: Date, end: Date) {
        if paycheck.weekNumber > 0, paycheck.year > 0,
           let start = week.startDate(of: paycheck.weekRef),
           let end = week.endDate(of: paycheck.weekRef) {
            return (start, end)
        }
        return weekRange(for: paycheck.date, week: week)
    }

    private static func importPaycheck(_ paycheck: BackupPaycheck, book: inout BackupIdentityBook, now: Date) -> Paycheck {
        let key = String(paycheck.id)
        let id: UUID
        if let saved = book.paycheckUUIDByAndroid[key], let uuid = UUID(uuidString: saved) {
            id = uuid
        } else {
            id = UUID()
            book.paycheckUUIDByAndroid[key] = id.uuidString
        }
        book.paycheckIntByUUID[id.uuidString] = paycheck.id
        var extra = book.paycheckExtras[id.uuidString] ?? BackupPaycheckExtra()
        extra.weekLabel = paycheck.weekLabel
        extra.weekStartDate = paycheck.weekStartDate
        extra.weekEndDate = paycheck.weekEndDate
        extra.sourceFilePath = paycheck.sourceFilePath
        extra.addedAt = paycheck.addedAt
        book.paycheckExtras[id.uuidString] = extra
        // The pay date travels as `depositDate`. Older files only have the week, so noon on its
        // first day stands in, as before.
        let date = paycheck.depositDate.flatMap(instant)
            ?? noon(paycheck.weekStartDate)
            ?? instant(paycheck.addedAt)
            ?? now
        let company = blankToNil(paycheck.company) ?? extra.company
        let notes = blankToNil(paycheck.notes) ?? extra.notes
        extra.company = company
        extra.notes = notes
        book.paycheckExtras[id.uuidString] = extra
        return Paycheck(
            id: id,
            amount: Double(paycheck.netAmountCents) / 100,
            date: date,
            company: company,
            notes: notes,
            weekNumber: paycheck.weekNumber,
            year: paycheck.year,
            grossAmount: paycheck.grossAmountCents.map { Double($0) / 100 },
            driverName: paycheck.driverName,
            rawText: blankToNil(paycheck.rawExtractedText),
            sourceFileName: paycheck.sourceFileName,
            updatedAt: instant(paycheck.addedAt) ?? date,
            deductions: paycheck.deductions,
            miles: paycheck.miles,
            settlementDate: paycheck.settlementDate.flatMap(instant)
        )
    }

    private static func exportDiesel(
        _ fill: Diesel,
        settings: AppSettings,
        book: inout BackupIdentityBook,
        used: inout Set<Int>
    ) -> BackupDiesel {
        let androidID = BackupIdentity.positiveInt(for: fill.id.uuidString, saved: &book.dieselIntByUUID, used: &used)
        var extra = book.dieselExtras[fill.id.uuidString] ?? BackupDieselExtra()
        extra.state = fill.state
        extra.odometer = fill.odometer
        extra.receiptFileName = fill.receiptFileName
        let range = weekRange(for: fill.date, week: settings.dieselWeek)
        let label = extra.weekLabel ?? weekLabel(start: range.start, end: range.end)
        let start = extra.weekStartDate ?? DateUtils.isoDay(range.start)
        let end = extra.weekEndDate ?? DateUtils.isoDay(range.end)
        extra.weekLabel = label
        extra.weekStartDate = start
        extra.weekEndDate = end
        if extra.addedAt == nil { extra.addedAt = millis(fill.updatedAt) }
        book.dieselExtras[fill.id.uuidString] = extra
        book.dieselUUIDByAndroid[String(androidID)] = fill.id.uuidString
        let price = thousandths(fill.pricePerGallon)
        let discount = fill.discountPricePerGallon.map(thousandths)
        let ref = settings.dieselWeek.week(for: fill.date)
        return BackupDiesel(
            id: androidID,
            weekNumber: ref.weekNumber,
            year: ref.year,
            weekLabel: label,
            weekStartDate: start,
            weekEndDate: end,
            totalAmountCents: MoneyCents.fromDollars(fill.totalCost).cents,
            gallons: fill.gallons,
            pricePerGallonThousandths: price,
            discountPricePerGallonThousandths: discount,
            location: blankToNil(fill.location),
            rawExtractedText: fill.rawText ?? "",
            sourceFileName: blankToNil(fill.sourceFileName),
            addedAt: extra.addedAt ?? millis(fill.updatedAt),
            fillDate: fill.fillDateISO,
            receiptFileName: blankToNil(fill.receiptFileName),
            printedTotalCents: fill.printedTotalCents,
            printedPricePerGallonMills: fill.printedPricePerGallonMills
        )
    }

    private static func importDiesel(_ fill: BackupDiesel, book: inout BackupIdentityBook, now: Date) -> Diesel {
        let key = String(fill.id)
        let id: UUID
        if let saved = book.dieselUUIDByAndroid[key], let uuid = UUID(uuidString: saved) {
            id = uuid
        } else {
            id = UUID()
            book.dieselUUIDByAndroid[key] = id.uuidString
        }
        book.dieselIntByUUID[id.uuidString] = fill.id
        var extra = book.dieselExtras[id.uuidString] ?? BackupDieselExtra()
        extra.weekLabel = fill.weekLabel
        extra.weekStartDate = fill.weekStartDate
        extra.weekEndDate = fill.weekEndDate
        extra.addedAt = fill.addedAt
        book.dieselExtras[id.uuidString] = extra
        // `fillDate` missing (older files) = local date of `addedAt`.
        let fillDate = fill.fillDate.flatMap { FinanceDate(iso: $0) }
            ?? (fill.addedAt > 0 ? FinanceDate.of(epochMillis: fill.addedAt, zone: .current) : nil)
        let date = fill.fillDate.flatMap { FinanceDate(iso: $0)?.noon() }
            ?? noon(fill.weekStartDate) ?? instant(fill.addedAt) ?? now
        let price = fill.pricePerGallonThousandths.map { Double($0) / 1000 } ?? 0
        return Diesel(
            id: id,
            gallons: fill.gallons ?? 0,
            totalCost: Double(fill.totalAmountCents) / 100,
            pricePerGallon: price,
            location: fill.location,
            state: extra.state,
            date: date,
            odometer: extra.odometer,
            discountPricePerGallon: fill.discountPricePerGallonThousandths.map { Double($0) / 1000 },
            rawText: blankToNil(fill.rawExtractedText),
            // The shared key wins; a file from before it falls back to this phone's own note.
            receiptFileName: blankToNil(fill.receiptFileName) ?? extra.receiptFileName,
            sourceFileName: fill.sourceFileName,
            fillDateISO: (fillDate ?? FinanceDate.of(date: date)).iso,
            updatedAt: instant(fill.addedAt) ?? date,
            printedTotalCents: fill.printedTotalCents,
            printedPricePerGallonMills: fill.printedPricePerGallonMills
        )
    }

    // MARK: - Maintenance

    private static func exportTask(
        _ task: MaintenanceTask,
        book: inout BackupIdentityBook,
        used: inout Set<Int64>
    ) -> BackupMaintenanceTask {
        let androidID = BackupIdentity.positiveLong(for: task.id, saved: &book.maintenanceLongByID, used: &used)
        book.maintenanceIDByLong[String(androidID)] = task.id
        return BackupMaintenanceTask(
            id: androidID,
            title: task.title,
            startDate: task.startDate,
            reminderType: task.reminderType.rawValue,
            intervalMiles: task.intervalMiles,
            odometerAtStart: task.odometerAtStart,
            dueDate: task.dueDate,
            isCompleted: task.isCompleted,
            completedAt: task.completedAt,
            notifiedAt: task.notifiedAt,
            createdAt: task.createdAt,
            updatedAt: task.updatedAt,
            repeatIntervalDays: task.repeatIntervalDays,
            snoozeMiles: task.snoozeMiles > 0 ? task.snoozeMiles : nil
        )
    }

    private static func importTask(_ task: BackupMaintenanceTask, book: inout BackupIdentityBook) -> MaintenanceTask {
        let id = maintenanceID(task.id, book: &book)
        return MaintenanceTask(
            id: id,
            title: task.title,
            startDate: task.startDate,
            reminderType: MaintenanceReminderType(rawValue: task.reminderType) ?? .date,
            intervalMiles: task.intervalMiles,
            odometerAtStart: task.odometerAtStart,
            dueDate: task.dueDate,
            isCompleted: task.isCompleted,
            completedAt: task.completedAt,
            notifiedAt: task.notifiedAt,
            createdAt: task.createdAt,
            updatedAt: task.updatedAt,
            repeatIntervalDays: task.repeatIntervalDays,
            snoozeMiles: max(0, task.snoozeMiles ?? 0)
        )
    }

    private static func exportArchive(
        _ entry: MaintenanceArchiveEntry,
        book: inout BackupIdentityBook,
        used: inout Set<Int64>
    ) -> BackupMaintenanceArchive {
        let androidID = BackupIdentity.positiveLong(for: entry.id, saved: &book.maintenanceLongByID, used: &used)
        book.maintenanceIDByLong[String(androidID)] = entry.id
        return BackupMaintenanceArchive(
            id: androidID,
            serviceName: entry.serviceName,
            serviceDate: entry.serviceDate,
            description: entry.description,
            amount: Double(entry.amount.cents) / 100,
            photoPath: entry.photoPath,
            ocrText: entry.ocrText,
            createdAt: entry.createdAt,
            odometer: entry.odometer,
            category: entry.category
        )
    }

    private static func importArchive(
        _ entry: BackupMaintenanceArchive,
        book: inout BackupIdentityBook
    ) -> MaintenanceArchiveEntry {
        MaintenanceArchiveEntry(
            id: maintenanceID(entry.id, book: &book),
            serviceName: entry.serviceName,
            serviceDate: entry.serviceDate,
            description: entry.description,
            amount: MoneyCents.fromDollars(entry.amount),
            photoPath: entry.photoPath,
            ocrText: entry.ocrText,
            createdAt: entry.createdAt,
            odometer: entry.odometer,
            category: MaintenanceCategory(raw: entry.category).rawValue
        )
    }

    // MARK: - Settings

    private static func exportSettings(_ settings: AppSettings, extra: BackupSettingsExtra) -> BackupAppSettings {
        let language: Int?
        switch settings.language {
        case .system:
            language = nil
        case .russian:
            language = 0
        case .english:
            language = 1
        case .spanish:
            language = 2
        case .french:
            language = 3
        }
        let goal = settings.weeklyGoal > 0 ? settings.weeklyGoal : nil
        let week = settings.weekStart.calendarWeekday
        return BackupAppSettings(
            themeModeOrdinal: settings.themeMode.rawValue,
            languageOrdinal: language,
            reduceMotion: settings.reduceMotion,
            oledDark: settings.oledDark,
            dynamicColor: extra.dynamicColor,
            parserAutoUpdate: extra.parserAutoUpdate,
            parserPriceThresholdPercent: extra.parserPriceThresholdPercent,
            quietHoursEnabled: settings.quietHoursEnabled,
            quietHoursStart: settings.quietStartMinutes,
            quietHoursEnd: settings.quietEndMinutes,
            quietHoursStartMinutes: settings.quietStartMinutes,
            quietHoursEndMinutes: settings.quietEndMinutes,
            notifyMissingWeek: settings.notifyMissingWeek,
            notifyMaintenance: settings.notifyMaintenance,
            lastEquipmentType: extra.lastEquipmentType,
            weeklyProfitGoal: goal,
            rpmMinProfit: settings.rpmMinProfit,
            rpmTargetProfit: settings.rpmTargetProfit,
            loadWeekStartDay: week,
            dieselWeekStartDay: settings.dieselWeekStart.calendarWeekday,
            distanceUnit: settings.explicitMeasurementSystem.map { $0 == .kilometers ? "km" : "mi" }
        )
    }

    /// A backup restored before theme lived in Settings kept the choice only in `extra`.
    static func adoptStoredThemeIfNeeded(_ settings: AppSettings, extra: inout BackupSettingsExtra) {
        if !settings.hasStoredThemeMode, let ordinal = extra.themeModeOrdinal {
            settings.themeMode = AppThemeMode.fromOrdinal(ordinal)
        }
        if !settings.hasStoredOledDark, let oled = extra.oledDark {
            settings.oledDark = oled
        }
    }

    private static func apply(_ incoming: BackupAppSettings, to settings: AppSettings, extra: inout BackupSettingsExtra) {
        if let ordinal = incoming.themeModeOrdinal {
            settings.themeMode = AppThemeMode.fromOrdinal(ordinal)
        }
        extra.themeModeOrdinal = incoming.themeModeOrdinal
        extra.reduceMotion = incoming.reduceMotion
        if let oled = incoming.oledDark {
            settings.oledDark = oled
        }
        extra.oledDark = incoming.oledDark
        extra.dynamicColor = incoming.dynamicColor
        extra.parserAutoUpdate = incoming.parserAutoUpdate
        extra.parserPriceThresholdPercent = incoming.parserPriceThresholdPercent
        extra.lastEquipmentType = incoming.lastEquipmentType
        if let ordinal = incoming.languageOrdinal {
            switch ordinal {
            case 0: settings.language = .russian
            case 1:
                settings.language = .english
                extra.preservedLanguageOrdinal = nil
            case 2:
                settings.language = .spanish
            case 3:
                settings.language = .french
            default:
                break
            }
        }
        if let goal = incoming.weeklyProfitGoal, goal > 0 {
            settings.weeklyGoal = goal
        }
        if let day = incoming.loadWeekStartDay, let start = weekStart(day) {
            settings.weekStart = start
        }
        if let day = incoming.dieselWeekStartDay, let start = weekStart(day) {
            settings.dieselWeekStart = start
        }
        if let reduce = incoming.reduceMotion {
            settings.reduceMotion = reduce
        }
        if let unit = incoming.distanceUnit?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            switch unit {
            case "km": settings.chooseMeasurementSystem(.kilometers)
            case "mi": settings.chooseMeasurementSystem(.miles)
            default: break
            }
        }
        if let quiet = incoming.quietHoursEnabled { settings.quietHoursEnabled = quiet }
        // quietHoursStart/End: 0...23 from older builds are whole hours. The *Minutes keys are exact.
        let start = QuietHours.fromBackup(minutes: incoming.quietHoursStartMinutes, legacy: incoming.quietHoursStart)
        if let start { settings.quietStartMinutes = start }
        let end = QuietHours.fromBackup(minutes: incoming.quietHoursEndMinutes, legacy: incoming.quietHoursEnd)
        if let end { settings.quietEndMinutes = end }
        if let notify = incoming.notifyMissingWeek { settings.notifyMissingWeek = notify }
        if let notify = incoming.notifyMaintenance { settings.notifyMaintenance = notify }
        if let rpm = incoming.rpmMinProfit { settings.rpmMinProfit = rpm }
        if let rpm = incoming.rpmTargetProfit { settings.rpmTargetProfit = rpm }
    }

    // MARK: - Ids and clocks

    private static func androidLoadID(_ id: UUID, book: inout BackupIdentityBook) -> String {
        if let saved = book.loadAndroidByUUID[id.uuidString], !saved.isEmpty {
            return saved
        }
        book.loadAndroidByUUID[id.uuidString] = id.uuidString
        book.loadUUIDByAndroid[id.uuidString] = id.uuidString
        return id.uuidString
    }

    private static func loadUUID(_ androidID: String, book: inout BackupIdentityBook) -> UUID {
        if let saved = book.loadUUIDByAndroid[androidID], let uuid = UUID(uuidString: saved) {
            return uuid
        }
        let uuid = UUID(uuidString: androidID) ?? BackupIdentity.deterministicUUID(androidID)
        book.loadUUIDByAndroid[androidID] = uuid.uuidString
        book.loadAndroidByUUID[uuid.uuidString] = androidID
        return uuid
    }

    private static func maintenanceID(_ androidID: Int64, book: inout BackupIdentityBook) -> String {
        let key = String(androidID)
        if let saved = book.maintenanceIDByLong[key], !saved.isEmpty {
            book.maintenanceLongByID[saved] = androidID
            return saved
        }
        book.maintenanceIDByLong[key] = key
        book.maintenanceLongByID[key] = androidID
        return key
    }

    private static func weekStart(_ calendarDay: Int) -> WeekStartDay? {
        WeekStartDay.allCases.first { $0.calendarWeekday == calendarDay }
    }

    private static func weekRange(for date: Date, week: TruckingWeek) -> (start: Date, end: Date) {
        let ref = week.week(for: date)
        let start = week.startDate(of: ref) ?? date
        let end = week.endDate(of: ref) ?? date
        return (start, end)
    }

    /// Android `getWeekLabelShort`: `24 Feb — 2 Mar`.
    private static func weekLabel(start: Date, end: Date) -> String {
        let calendar = Calendar.current
        func piece(_ date: Date) -> String {
            let day = calendar.component(.day, from: date)
            let month = calendar.component(.month, from: date)
            let symbols = calendar.shortMonthSymbols
            let index = month - 1
            let name = symbols.indices.contains(index) ? symbols[index] : ""
            let cleaned = name.replacingOccurrences(of: ".", with: "").lowercased()
            return "\(day) \(cleaned)"
        }
        return "\(piece(start)) — \(piece(end))"
    }

    private static func cityState(_ stop: Stop?) -> String? {
        guard let stop else { return nil }
        let parts = [stop.city, stop.state].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private static func thousandths(_ price: Double) -> Int64 {
        guard price.isFinite else { return 0 }
        return Int64((price * 1000).rounded(.toNearestOrAwayFromZero))
    }

    private static func millis(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    private static func instant(_ millis: Int64) -> Date? {
        guard millis > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(millis) / 1000)
    }

    private static func noon(_ iso: String) -> Date? {
        let parts = iso.prefix(10).split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else {
            return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }

    private static func finishString(_ date: Date) -> String {
        DateFormatCache.string(
            from: date,
            pattern: "yyyy-MM-dd HH:mm",
            locale: Locale(identifier: "en_US_POSIX"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: .current
        )
    }

    private static func parseFinish(_ raw: String) -> Date? {
        for pattern in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            let date = DateFormatCache.date(
                from: String(raw.prefix(16)),
                pattern: pattern,
                locale: Locale(identifier: "en_US_POSIX"),
                calendar: Calendar(identifier: .gregorian),
                timeZone: .current
            )
            if let date { return date }
        }
        return noon(raw)
    }

    private static func blankToNil(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

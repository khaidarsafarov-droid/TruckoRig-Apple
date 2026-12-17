import Foundation

/// JSON codec and full-replace restore. Gson omits nulls and does not HTML-escape.
public enum BackupDataCodec {
    public static func hasExportableContent(_ backup: BackupData) -> Bool {
        !backup.loads.isEmpty
            || !backup.paychecks.isEmpty
            || !backup.diesel.isEmpty
            || !backup.maintenanceTasks.isEmpty
            || !backup.maintenanceArchive.isEmpty
            || !(backup.miscExpenses ?? []).isEmpty
    }

    public static func carriesMaintenance(_ backup: BackupData) -> Bool {
        BackupSchema.resolve(schemaVersion: backup.schemaVersion, version: backup.version) >= BackupSchema.v2
    }

    public static func encode(_ backup: BackupData) -> String {
        var fields: [(String, String)] = [
            ("schemaVersion", String(BackupSchema.current)),
            ("version", String(BackupSchema.current)),
            ("exportedAt", String(backup.exportedAt)),
        ]
        if let accountId = backup.accountId {
            fields.append(("accountId", BackupJSON.escape(accountId)))
        }
        if let originPlatform = nonEmpty(backup.originPlatform) {
            fields.append(("originPlatform", BackupJSON.escape(originPlatform)))
        }
        if let originDevice = nonEmpty(backup.originDevice) {
            fields.append(("originDevice", BackupJSON.escape(originDevice)))
        }
        if let trialStartedAt = backup.trialStartedAt, trialStartedAt > 0 {
            fields.append(("trialStartedAt", String(trialStartedAt)))
        }
        fields.append(("loads", array(backup.loads.map(encodeLoad))))
        fields.append(("paychecks", array(backup.paychecks.map(encodePaycheck))))
        fields.append(("diesel", array(backup.diesel.map(encodeDiesel))))
        fields.append(("maintenanceTasks", array(backup.maintenanceTasks.map(encodeTask))))
        fields.append(("maintenanceArchive", array(backup.maintenanceArchive.map(encodeArchive))))
        if let settings = backup.appSettings {
            fields.append(("appSettings", encodeSettings(settings)))
        }
        if let expenses = backup.miscExpenses {
            fields.append(("miscExpenses", array(expenses.map(encodeExpense))))
        }
        if let overrides = backup.perDiemOverrides {
            fields.append(("perDiemOverrides", array(overrides.map(encodeOverride))))
        }
        if let weeks = backup.paycheckOffDutyWeeks {
            fields.append(("paycheckOffDutyWeeks", array(weeks.map(BackupJSON.escape))))
        }
        if let calibration = backup.odometerCalibration {
            fields.append(("odometerCalibration", object([
                ("value", String(calibration.value)),
                ("at", String(calibration.at)),
            ])))
        }
        if let profile = backup.taxProfile {
            fields.append(("taxProfile", encodeTaxProfile(profile)))
        }
        if let payments = backup.taxPayments {
            fields.append(("taxPayments", array(payments.map(encodeTaxPayment))))
        }
        if let prefs = backup.rateMapPrefs {
            fields.append(("rateMapPrefs", encodeRateMapPrefs(prefs)))
        }
        if let scans = backup.scans {
            fields.append(("scans", array(scans.map(encodeScan))))
        }
        if let photos = backup.photos {
            fields.append(("photos", array(photos.map(encodePhoto))))
        }
        return object(fields)
    }

    public static func decode(_ json: String) throws -> BackupData {
        let stripped = BackupJSON.stripBOM(json).trimmingCharacters(in: .whitespacesAndNewlines)
        if stripped.isEmpty { throw BackupDecodeError.invalidFormat }
        try rejectUnsafeJSON(stripped)
        let root: [String: Any]
        do {
            let object = try JSONSerialization.jsonObject(with: Data(stripped.utf8))
            guard let dictionary = object as? [String: Any] else { throw BackupDecodeError.corrupted }
            root = dictionary
        } catch let error as BackupDecodeError {
            throw error
        } catch {
            throw BackupDecodeError.corrupted
        }
        // The media manifest sits beside this file. It is not a journal and must not restore as one.
        if (root["kind"] as? String) == ICloudMediaPolicy.manifestKind {
            throw BackupDecodeError.invalidFormat
        }
        // `{}` and an unrelated object are not a journal. Restoring one would wipe the phone.
        let formatKeys = ["schemaVersion", "version", "loads", "paychecks", "diesel"]
        if formatKeys.allSatisfy({ root[$0] == nil }) {
            throw BackupDecodeError.invalidFormat
        }
        let schema = BackupSchema.resolve(
            schemaVersion: int(root["schemaVersion"]) ?? 0,
            version: int(root["version"]) ?? 0
        )
        if schema > BackupSchema.current {
            throw BackupDecodeError.schemaTooNew(schema)
        }
        // A version stamp alone is not a journal. Restoring it would wipe the phone.
        // photos and scans are not tables this journal restores, and settings alone are not a
        // journal either (same list as Android). A null table does not count as present.
        let domainKeys = [
            "loads", "paychecks", "diesel", "maintenanceTasks", "maintenanceArchive",
            "miscExpenses", "perDiemOverrides",
        ]
        if domainKeys.allSatisfy({ root[$0] == nil || root[$0] is NSNull }) {
            throw BackupDecodeError.invalidFormat
        }
        if let settings = root["appSettings"], !(settings is NSNull), !(settings is [String: Any]) {
            throw BackupDecodeError.invalidFormat
        }
        return BackupData(
            schemaVersion: schema,
            version: schema,
            exportedAt: int64(root["exportedAt"]) ?? 0,
            accountId: string(root["accountId"]),
            loads: try array(root["loads"], encode: load),
            paychecks: try array(root["paychecks"], encode: paycheck),
            diesel: try array(root["diesel"], encode: diesel),
            maintenanceTasks: try array(root["maintenanceTasks"], encode: task),
            maintenanceArchive: try array(root["maintenanceArchive"], encode: archive),
            appSettings: root["appSettings"].flatMap { value -> BackupAppSettings? in
                if value is NSNull { return nil }
                return settings(value)
            },
            originDevice: string(root["originDevice"]),
            originPlatform: string(root["originPlatform"]),
            miscExpenses: try optionalArray(root["miscExpenses"], encode: expense),
            perDiemOverrides: try optionalArray(root["perDiemOverrides"], encode: perDiemOverride),
            trialStartedAt: int64(root["trialStartedAt"]).flatMap { $0 > 0 ? $0 : nil },
            paycheckOffDutyWeeks: offDutyWeeks(root["paycheckOffDutyWeeks"]),
            odometerCalibration: calibration(root["odometerCalibration"]),
            taxProfile: taxProfile(root["taxProfile"]),
            taxPayments: taxPayments(root["taxPayments"]),
            rateMapPrefs: rateMapPrefs(root["rateMapPrefs"]),
            scans: try optionalArray(root["scans"], encode: scan),
            photos: try optionalArray(root["photos"], encode: photo)
        )
    }

    public static func fromJSON(_ json: String) -> BackupData? {
        try? decode(json)
    }

    /// Full replace. Schema v1 leaves maintenance in place. Null settings leave the phone's settings.
    public static func restore(
        _ backup: BackupData,
        onto journal: BackupJournal,
        activeAccountId: String,
        allowUnboundAccount: Bool,
        allowForeignAccount: Bool = false
    ) -> BackupRestoreOutcome {
        let account = backup.accountId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let active = activeAccountId.trimmingCharacters(in: .whitespacesAndNewlines)
        if account.isEmpty {
            if !allowUnboundAccount { return .rejected(.unboundAccount) }
        } else if !active.isEmpty && account != active && !allowForeignAccount {
            return .rejected(.wrongAccount)
        }
        var next = journal
        next.loads = backup.loads
        next.paychecks = backup.paychecks
        next.diesel = backup.diesel
        if carriesMaintenance(backup) {
            next.maintenanceTasks = backup.maintenanceTasks
            next.maintenanceArchive = backup.maintenanceArchive
        }
        if let settings = backup.appSettings {
            next.appSettings = settings
        }
        // Absent in the file: keep the phone's rows.
        if let expenses = backup.miscExpenses {
            next.miscExpenses = expenses
        }
        if let overrides = backup.perDiemOverrides {
            next.perDiemOverrides = overrides
        }
        if let weeks = backup.paycheckOffDutyWeeks {
            next.paycheckOffDutyWeeks = weeks
        }
        if let calibration = backup.odometerCalibration {
            next.odometerCalibration = calibration
        }
        // Tax and Rate map fields: absent in the file keeps the phone's. Payments present = replace all.
        next.taxProfile = backup.taxProfile
        next.taxPayments = backup.taxPayments?.filter(\.isValid)
        next.rateMapPrefs = backup.rateMapPrefs
        return .replaced(next)
    }

    public static func exceedsRestoreLimit(byteCount: Int) -> Bool {
        byteCount > BackupSchedule.maxRestoreBytes
    }

    // MARK: - Encode

    private static func encodeLoad(_ load: BackupLoad) -> String {
        var fields: [(String, String)] = [
            ("id", BackupJSON.escape(load.id)),
            ("tripId", BackupJSON.escape(load.tripId)),
            ("date", BackupJSON.escape(load.date)),
            ("totalRate", String(load.totalRateCents)),
            ("totalMiles", BackupJSON.renderDouble(load.totalMiles)),
            ("pointA", BackupJSON.escape(load.pointA)),
            ("pointB", BackupJSON.escape(load.pointB)),
            ("puCount", String(load.puCount)),
            ("delCount", String(load.delCount)),
            ("weekNumber", String(load.weekNumber)),
            ("year", String(load.year)),
            ("rawMessage", BackupJSON.escape(load.rawMessage)),
            ("parsedAt", String(load.parsedAt)),
            ("updatedAt", String(load.updatedAt)),
            ("route", BackupJSON.escape(load.route)),
            ("firstPuCityState", BackupJSON.escape(load.firstPuCityState)),
            ("lastDelCityState", BackupJSON.escape(load.lastDelCityState)),
            ("durationDays", BackupJSON.renderDouble(load.durationDays)),
            ("pace", String(load.paceCents)),
            ("stopCount", String(load.stopCount)),
            ("isDispute", bool(load.isDispute)),
        ]
        if let disputeResponseDate = load.disputeResponseDate {
            fields.append(("disputeResponseDate", BackupJSON.escape(disputeResponseDate)))
        }
        fields.append(("disputeCompleted", bool(load.disputeCompleted)))
        if let disputeAmountCents = load.disputeAmountCents {
            fields.append(("disputeAmount", boxedCents(disputeAmountCents)))
        }
        fields.append(("disputeApplyToLoad", bool(load.disputeApplyToLoad)))
        fields.append(("disputeAmountApplied", bool(load.disputeAmountApplied)))
        if let actualFinishDate = load.actualFinishDate {
            fields.append(("actualFinishDate", BackupJSON.escape(actualFinishDate)))
        }
        fields.append(("stops", array(load.stops.map(encodeStop))))
        fields.append(("penalties", array(load.penalties.map(encodePenalty))))
        if let equipmentType = load.equipmentType {
            fields.append(("equipmentType", BackupJSON.escape(equipmentType)))
        }
        fields.append(("deadheadMiles", BackupJSON.renderDouble(load.deadheadMiles)))
        // Written only for cancelled loads, so files without cancellations stay byte-identical
        // to older exports. A missing key reads as false on both platforms.
        if load.isCancelled {
            fields.append(("isCancelled", bool(true)))
        }
        if let cancelledAt = load.cancelledAt {
            fields.append(("cancelledAt", String(cancelledAt)))
        }
        if let originalRateCents = load.originalRateCents {
            fields.append(("originalRate", boxedCents(originalRateCents)))
        }
        if let originalMiles = load.originalMiles {
            fields.append(("originalMiles", BackupJSON.renderDouble(originalMiles)))
        }
        // Camera/Scan keys are written only when set, so files without them stay byte-identical.
        if let pickupDate = nonEmpty(load.pickupDate) { fields.append(("pickupDate", BackupJSON.escape(pickupDate))) }
        if let rateCon = nonEmpty(load.rateConFileName) {
            fields.append(("rateConFileName", BackupJSON.escape(rateCon)))
        }
        // Booking keys (Android Room 52) follow rateConFileName, as in Android Load; only when set.
        if let broker = LoadBooking.clean(load.broker) { fields.append(("broker", BackupJSON.escape(broker))) }
        if let window = LoadBooking.clean(load.pickupWindow) {
            fields.append(("pickupWindow", BackupJSON.escape(window)))
        }
        if let window = LoadBooking.clean(load.deliveryWindow) {
            fields.append(("deliveryWindow", BackupJSON.escape(window)))
        }
        return object(fields)
    }

    private static func encodeStop(_ stop: BackupStop) -> String {
        var fields: [(String, String)] = [
            ("id", String(stop.id)),
            ("loadId", BackupJSON.escape(stop.loadId)),
            ("stopNumber", String(stop.stopNumber)),
            ("type", BackupJSON.escape(stop.type)),
        ]
        if let puNumber = stop.puNumber { fields.append(("puNumber", BackupJSON.escape(puNumber))) }
        if let note = stop.note { fields.append(("note", BackupJSON.escape(note))) }
        fields.append(("scheduledTime", BackupJSON.escape(stop.scheduledTime)))
        fields.append(("timezone", BackupJSON.escape(stop.timezone)))
        if let facilityCode = stop.facilityCode { fields.append(("facilityCode", BackupJSON.escape(facilityCode))) }
        fields.append(("fullAddress", BackupJSON.escape(stop.fullAddress)))
        fields.append(("city", BackupJSON.escape(stop.city)))
        fields.append(("state", BackupJSON.escape(stop.state)))
        fields.append(("zip", BackupJSON.escape(stop.zip)))
        return object(fields)
    }

    private static func encodePenalty(_ penalty: BackupPenalty) -> String {
        object([
            ("id", String(penalty.id)),
            ("loadId", BackupJSON.escape(penalty.loadId)),
            ("description", BackupJSON.escape(penalty.description)),
            ("amount", String(penalty.amountCents)),
        ])
    }

    private static func encodePaycheck(_ paycheck: BackupPaycheck) -> String {
        var fields: [(String, String)] = [
            ("id", String(paycheck.id)),
            ("weekNumber", String(paycheck.weekNumber)),
            ("year", String(paycheck.year)),
            ("weekLabel", BackupJSON.escape(paycheck.weekLabel)),
            ("weekStartDate", BackupJSON.escape(paycheck.weekStartDate)),
            ("weekEndDate", BackupJSON.escape(paycheck.weekEndDate)),
        ]
        if let driverName = paycheck.driverName { fields.append(("driverName", BackupJSON.escape(driverName))) }
        if let gross = paycheck.grossAmountCents { fields.append(("grossAmount", boxedCents(gross))) }
        fields.append(("netAmount", String(paycheck.netAmountCents)))
        fields.append(("rawExtractedText", BackupJSON.escape(paycheck.rawExtractedText)))
        if let sourceFileName = paycheck.sourceFileName {
            fields.append(("sourceFileName", BackupJSON.escape(sourceFileName)))
        }
        fields.append(("addedAt", String(paycheck.addedAt)))
        if let sourceFilePath = paycheck.sourceFilePath {
            fields.append(("sourceFilePath", BackupJSON.escape(sourceFilePath)))
        }
        if let company = nonEmpty(paycheck.company) { fields.append(("company", BackupJSON.escape(company))) }
        if let notes = nonEmpty(paycheck.notes) { fields.append(("notes", BackupJSON.escape(notes))) }
        if let depositDate = paycheck.depositDate { fields.append(("depositDate", String(depositDate))) }
        if let deductions = paycheck.deductions {
            fields.append(("deductions", BackupJSON.renderDouble(deductions)))
        }
        if let miles = paycheck.miles { fields.append(("miles", BackupJSON.renderDouble(miles))) }
        if let settlementDate = paycheck.settlementDate {
            fields.append(("settlementDate", String(settlementDate)))
        }
        return object(fields)
    }

    private static func encodeDiesel(_ fill: BackupDiesel) -> String {
        var fields: [(String, String)] = [
            ("id", String(fill.id)),
            ("weekNumber", String(fill.weekNumber)),
            ("year", String(fill.year)),
            ("weekLabel", BackupJSON.escape(fill.weekLabel)),
            ("weekStartDate", BackupJSON.escape(fill.weekStartDate)),
            ("weekEndDate", BackupJSON.escape(fill.weekEndDate)),
            ("totalAmount", String(fill.totalAmountCents)),
        ]
        if let gallons = fill.gallons { fields.append(("gallons", BackupJSON.renderDouble(gallons))) }
        if let price = fill.pricePerGallonThousandths { fields.append(("pricePerGallon", boxedThousandths(price))) }
        if let discount = fill.discountPricePerGallonThousandths {
            fields.append(("discountPricePerGallon", boxedThousandths(discount)))
        }
        if let location = fill.location { fields.append(("location", BackupJSON.escape(location))) }
        fields.append(("rawExtractedText", BackupJSON.escape(fill.rawExtractedText)))
        if let sourceFileName = fill.sourceFileName {
            fields.append(("sourceFileName", BackupJSON.escape(sourceFileName)))
        }
        fields.append(("addedAt", String(fill.addedAt)))
        if let fillDate = nonEmpty(fill.fillDate) { fields.append(("fillDate", BackupJSON.escape(fillDate))) }
        // Camera/Scan keys are written only when set, so files without them stay byte-identical.
        if let receipt = nonEmpty(fill.receiptFileName) {
            fields.append(("receiptFileName", BackupJSON.escape(receipt)))
        }
        if let printed = fill.printedTotalCents { fields.append(("printedTotalCents", String(printed))) }
        if let mills = fill.printedPricePerGallonMills {
            fields.append(("printedPricePerGallonMills", String(mills)))
        }
        return object(fields)
    }

    private static func encodeTask(_ task: BackupMaintenanceTask) -> String {
        var fields: [(String, String)] = [
            ("id", String(task.id)),
            ("title", BackupJSON.escape(task.title)),
            ("startDate", BackupJSON.escape(task.startDate)),
            ("reminderType", BackupJSON.escape(task.reminderType)),
        ]
        if let intervalMiles = task.intervalMiles {
            fields.append(("intervalMiles", BackupJSON.renderDouble(intervalMiles)))
        }
        if let odometer = task.odometerAtStart {
            fields.append(("odometerAtStart", BackupJSON.renderDouble(odometer)))
        }
        if let dueDate = task.dueDate { fields.append(("dueDate", BackupJSON.escape(dueDate))) }
        if let days = task.repeatIntervalDays {
            // Both names: `intervalDays` is the shared one, `repeatIntervalDays` is read by older Android builds.
            fields.append(("intervalDays", String(days)))
            fields.append(("repeatIntervalDays", String(days)))
        }
        if let snooze = task.snoozeMiles, snooze > 0 { fields.append(("snoozeMiles", String(snooze))) }
        fields.append(("isCompleted", bool(task.isCompleted)))
        if let completedAt = task.completedAt { fields.append(("completedAt", String(completedAt))) }
        if let notifiedAt = task.notifiedAt { fields.append(("notifiedAt", String(notifiedAt))) }
        fields.append(("createdAt", String(task.createdAt)))
        fields.append(("updatedAt", String(task.updatedAt)))
        return object(fields)
    }

    private static func encodeArchive(_ entry: BackupMaintenanceArchive) -> String {
        var fields: [(String, String)] = [
            ("id", String(entry.id)),
            ("serviceName", BackupJSON.escape(entry.serviceName)),
            ("serviceDate", BackupJSON.escape(entry.serviceDate)),
            ("description", BackupJSON.escape(entry.description)),
            ("amount", BackupJSON.renderDouble(entry.amount)),
        ]
        if let photoPath = entry.photoPath { fields.append(("photoPath", BackupJSON.escape(photoPath))) }
        if let ocrText = entry.ocrText { fields.append(("ocrText", BackupJSON.escape(ocrText))) }
        fields.append(("createdAt", String(entry.createdAt)))
        if let odometer = entry.odometer { fields.append(("odometer", String(odometer))) }
        if let category = entry.category { fields.append(("category", BackupJSON.escape(category))) }
        return object(fields)
    }

    private static func encodeExpense(_ expense: BackupMiscExpense) -> String {
        var fields: [(String, String)] = [
            ("id", String(expense.id)),
            ("amountCents", String(expense.amountCents)),
            ("description", BackupJSON.escape(expense.description)),
            ("date", BackupJSON.escape(expense.date)),
        ]
        if let category = nonEmpty(expense.category) { fields.append(("category", BackupJSON.escape(category))) }
        if let status = nonEmpty(expense.reimbStatus) { fields.append(("reimbStatus", BackupJSON.escape(status))) }
        // Backup load ids are strings (`loads[].id`), so the link is written as a string too.
        if let loadId = nonEmpty(expense.loadId) { fields.append(("loadId", BackupJSON.escape(loadId))) }
        if let name = expense.receiptFileName { fields.append(("receiptFileName", BackupJSON.escape(name))) }
        if let path = expense.receiptPhotoPath { fields.append(("receiptPhotoPath", BackupJSON.escape(path))) }
        fields.append(("createdAt", String(expense.createdAt)))
        fields.append(("updatedAt", String(expense.updatedAt)))
        if let uuid = expense.uuid { fields.append(("uuid", BackupJSON.escape(uuid))) }
        return object(fields)
    }

    private static func encodeOverride(_ override: BackupPerDiemOverride) -> String {
        object([("date", BackupJSON.escape(override.date)), ("included", bool(override.included))])
    }

    private static func encodeTaxProfile(_ profile: BackupTaxProfile) -> String {
        var fields: [(String, String)] = []
        if let driverType = profile.driverType { fields.append(("driverType", BackupJSON.escape(driverType))) }
        fields.append(("filingStatus", BackupJSON.escape(profile.filingStatus)))
        if let allow = profile.allowNetFallbackOnMissingGross {
            fields.append(("allowNetFallbackOnMissingGross", bool(allow)))
        }
        fields.append(("quarterlyMode", BackupJSON.escape(profile.quarterlyMode)))
        if let taxes = profile.priorYearTaxCentsByYear {
            let pairs = taxes.sorted { $0.key < $1.key }.map { ($0.key, String($0.value)) }
            fields.append(("priorYearTaxCentsByYear", object(pairs)))
        }
        if let agi = profile.priorYearHighAgiByYear {
            let pairs = agi.sorted { $0.key < $1.key }.map { ($0.key, bool($0.value)) }
            fields.append(("priorYearHighAgiByYear", object(pairs)))
        }
        return object(fields)
    }

    private static func encodeTaxPayment(_ payment: BackupTaxPayment) -> String {
        object([
            ("id", BackupJSON.escape(payment.id)),
            ("taxYear", String(payment.taxYear)),
            ("quarter", String(payment.quarter)),
            ("amountCents", String(payment.amountCents)),
            ("paidDate", BackupJSON.escape(payment.paidDate)),
            ("confirmationNote", BackupJSON.escape(payment.confirmationNote)),
        ])
    }

    private static func encodeRateMapPrefs(_ prefs: BackupRateMapPrefs) -> String {
        var fields: [(String, String)] = [
            ("direction", BackupJSON.escape(prefs.direction)),
            ("period", BackupJSON.escape(prefs.period)),
            ("milesBasis", BackupJSON.escape(prefs.milesBasis)),
        ]
        if let state = prefs.selectedState { fields.append(("selectedState", BackupJSON.escape(state))) }
        return object(fields)
    }

    private static func encodeSettings(_ settings: BackupAppSettings) -> String {
        var fields: [(String, String)] = []
        func intField(_ key: String, _ value: Int?) {
            if let value { fields.append((key, String(value))) }
        }
        func boolField(_ key: String, _ value: Bool?) {
            if let value { fields.append((key, bool(value))) }
        }
        func doubleField(_ key: String, _ value: Double?) {
            if let value { fields.append((key, BackupJSON.renderDouble(value))) }
        }
        intField("themeModeOrdinal", settings.themeModeOrdinal)
        intField("languageOrdinal", settings.languageOrdinal)
        boolField("reduceMotion", settings.reduceMotion)
        boolField("oledDark", settings.oledDark)
        boolField("dynamicColor", settings.dynamicColor)
        boolField("parserAutoUpdate", settings.parserAutoUpdate)
        doubleField("parserPriceThresholdPercent", settings.parserPriceThresholdPercent)
        boolField("quietHoursEnabled", settings.quietHoursEnabled)
        intField("quietHoursStart", settings.quietHoursStart)
        intField("quietHoursEnd", settings.quietHoursEnd)
        intField("quietHoursStartMinutes", settings.quietHoursStartMinutes)
        intField("quietHoursEndMinutes", settings.quietHoursEndMinutes)
        boolField("notifyMissingWeek", settings.notifyMissingWeek)
        boolField("notifyMaintenance", settings.notifyMaintenance)
        if let lastEquipmentType = settings.lastEquipmentType {
            fields.append(("lastEquipmentType", BackupJSON.escape(lastEquipmentType)))
        }
        doubleField("weeklyProfitGoal", settings.weeklyProfitGoal)
        doubleField("rpmMinProfit", settings.rpmMinProfit)
        doubleField("rpmTargetProfit", settings.rpmTargetProfit)
        // telegramChatId is intentionally never written.
        intField("loadWeekStartDay", settings.loadWeekStartDay)
        intField("dieselWeekStartDay", settings.dieselWeekStartDay)
        if let distanceUnit = settings.distanceUnit {
            fields.append(("distanceUnit", BackupJSON.escape(distanceUnit)))
        }
        return object(fields)
    }

    /// `["2026-12-06", …]`. Entries that are not `yyyy-MM-dd` strings are dropped, not fatal.
    private static func offDutyWeeks(_ value: Any?) -> [String]? {
        guard let rows = value as? [Any] else { return nil }
        let days = rows.compactMap { $0 as? String }.filter { PaycheckOffDuty.isWeekKey($0) }
        return Array(Set(days)).sorted()
    }

    private static func boxedCents(_ cents: Int64) -> String {
        object([("cents", String(cents))])
    }

    private static func boxedThousandths(_ thousandths: Int64) -> String {
        object([("thousandths", String(thousandths))])
    }

    private static func nonEmpty(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func bool(_ value: Bool) -> String { value ? "true" : "false" }

    private static func object(_ fields: [(String, String)]) -> String {
        var out = "{"
        for (index, field) in fields.enumerated() {
            if index > 0 { out += "," }
            out += BackupJSON.escape(field.0)
            out += ":"
            out += field.1
        }
        out += "}"
        return out
    }

    private static func array(_ values: [String]) -> String {
        "[\(values.joined(separator: ","))]"
    }

    // MARK: - Decode

    private static func array<T>(_ value: Any?, encode: (Any) throws -> T) throws -> [T] {
        if value == nil { return [] }
        if value is NSNull { throw BackupDecodeError.invalidFormat }
        guard let items = value as? [Any] else { throw BackupDecodeError.invalidFormat }
        return try items.map(encode)
    }

    /// `nil` when the key is absent or null: the file does not carry that table.
    private static func optionalArray<T>(_ value: Any?, encode: (Any) throws -> T) throws -> [T]? {
        if value == nil || value is NSNull { return nil }
        return try array(value, encode: encode)
    }

    private static func dictionary(_ value: Any) throws -> [String: Any] {
        guard let dictionary = value as? [String: Any] else { throw BackupDecodeError.corrupted }
        return dictionary
    }

    private static func load(_ value: Any) throws -> BackupLoad {
        let row = try dictionary(value)
        return BackupLoad(
            id: string(row["id"]) ?? "",
            tripId: string(row["tripId"]) ?? "",
            date: string(row["date"]) ?? "",
            totalRateCents: try cents(row["totalRate"]) ?? 0,
            totalMiles: double(row["totalMiles"]) ?? 0,
            pointA: string(row["pointA"]) ?? "",
            pointB: string(row["pointB"]) ?? "",
            puCount: int(row["puCount"]) ?? 0,
            delCount: int(row["delCount"]) ?? 0,
            weekNumber: int(row["weekNumber"]) ?? 0,
            year: int(row["year"]) ?? 0,
            rawMessage: string(row["rawMessage"]) ?? "",
            parsedAt: int64(row["parsedAt"]) ?? 0,
            updatedAt: int64(row["updatedAt"]) ?? 0,
            route: string(row["route"]) ?? "",
            firstPuCityState: string(row["firstPuCityState"]) ?? "",
            lastDelCityState: string(row["lastDelCityState"]) ?? "",
            durationDays: double(row["durationDays"]) ?? 0,
            paceCents: try cents(row["pace"]) ?? 0,
            stopCount: int(row["stopCount"]) ?? 0,
            isDispute: boolValue(row["isDispute"]) ?? false,
            disputeResponseDate: string(row["disputeResponseDate"]),
            disputeCompleted: boolValue(row["disputeCompleted"]) ?? false,
            disputeAmountCents: try cents(row["disputeAmount"]),
            disputeApplyToLoad: boolValue(row["disputeApplyToLoad"]) ?? false,
            disputeAmountApplied: boolValue(row["disputeAmountApplied"]) ?? false,
            actualFinishDate: string(row["actualFinishDate"]),
            stops: try array(row["stops"], encode: stop),
            penalties: try array(row["penalties"], encode: penalty),
            equipmentType: string(row["equipmentType"]),
            deadheadMiles: double(row["deadheadMiles"]) ?? 0,
            isCancelled: boolValue(row["isCancelled"]) ?? false,
            cancelledAt: int64(row["cancelledAt"]),
            originalRateCents: try cents(row["originalRate"]),
            originalMiles: double(row["originalMiles"]),
            pickupDate: string(row["pickupDate"]).flatMap { FinanceDate(iso: String($0.prefix(10)))?.iso },
            rateConFileName: string(row["rateConFileName"]),
            broker: LoadBooking.clean(string(row["broker"])),
            pickupWindow: LoadBooking.clean(string(row["pickupWindow"])),
            deliveryWindow: LoadBooking.clean(string(row["deliveryWindow"]))
        )
    }

    private static func stop(_ value: Any) throws -> BackupStop {
        let row = try dictionary(value)
        return BackupStop(
            id: int(row["id"]) ?? 0,
            loadId: string(row["loadId"]) ?? "",
            stopNumber: int(row["stopNumber"]) ?? 0,
            type: string(row["type"]) ?? "PU",
            puNumber: string(row["puNumber"]),
            note: string(row["note"]),
            scheduledTime: string(row["scheduledTime"]) ?? "",
            timezone: string(row["timezone"]) ?? "",
            facilityCode: string(row["facilityCode"]),
            fullAddress: string(row["fullAddress"]) ?? "",
            city: string(row["city"]) ?? "",
            state: string(row["state"]) ?? "",
            zip: string(row["zip"]) ?? ""
        )
    }

    private static func penalty(_ value: Any) throws -> BackupPenalty {
        let row = try dictionary(value)
        return BackupPenalty(
            id: int(row["id"]) ?? 0,
            loadId: string(row["loadId"]) ?? "",
            description: string(row["description"]) ?? "",
            amountCents: try cents(row["amount"]) ?? 0
        )
    }

    private static func paycheck(_ value: Any) throws -> BackupPaycheck {
        let row = try dictionary(value)
        return BackupPaycheck(
            id: int(row["id"]) ?? 0,
            weekNumber: int(row["weekNumber"]) ?? 0,
            year: int(row["year"]) ?? 0,
            weekLabel: string(row["weekLabel"]) ?? "",
            weekStartDate: string(row["weekStartDate"]) ?? "",
            weekEndDate: string(row["weekEndDate"]) ?? "",
            driverName: string(row["driverName"]),
            grossAmountCents: try cents(row["grossAmount"]),
            netAmountCents: try cents(row["netAmount"]) ?? 0,
            rawExtractedText: string(row["rawExtractedText"]) ?? "",
            sourceFileName: string(row["sourceFileName"]),
            addedAt: int64(row["addedAt"]) ?? 0,
            sourceFilePath: string(row["sourceFilePath"]),
            company: string(row["company"]),
            notes: string(row["notes"]),
            depositDate: int64(row["depositDate"]).flatMap { $0 > 0 ? $0 : nil },
            deductions: dollars(row["deductions"]),
            miles: double(row["miles"]).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil },
            settlementDate: int64(row["settlementDate"]).flatMap { $0 > 0 ? $0 : nil }
        )
    }

    /// A plain dollar number, or Android `Money` boxed as `{"cents":…}`. Anything else reads as absent.
    private static func dollars(_ value: Any?) -> Double? {
        if let row = value as? [String: Any] {
            return int64(row["cents"]).map { Double($0) / 100 }
        }
        return double(value).flatMap { $0.isFinite ? $0 : nil }
    }

    private static func diesel(_ value: Any) throws -> BackupDiesel {
        let row = try dictionary(value)
        return BackupDiesel(
            id: int(row["id"]) ?? 0,
            weekNumber: int(row["weekNumber"]) ?? 0,
            year: int(row["year"]) ?? 0,
            weekLabel: string(row["weekLabel"]) ?? "",
            weekStartDate: string(row["weekStartDate"]) ?? "",
            weekEndDate: string(row["weekEndDate"]) ?? "",
            totalAmountCents: try cents(row["totalAmount"]) ?? 0,
            gallons: double(row["gallons"]),
            pricePerGallonThousandths: try thousandths(row["pricePerGallon"]),
            discountPricePerGallonThousandths: try thousandths(row["discountPricePerGallon"]),
            location: string(row["location"]),
            rawExtractedText: string(row["rawExtractedText"]) ?? "",
            sourceFileName: string(row["sourceFileName"]),
            addedAt: int64(row["addedAt"]) ?? 0,
            fillDate: string(row["fillDate"]).flatMap { FinanceDate(iso: String($0.prefix(10)))?.iso },
            receiptFileName: string(row["receiptFileName"]),
            printedTotalCents: int64(row["printedTotalCents"]),
            printedPricePerGallonMills: int64(row["printedPricePerGallonMills"])
        )
    }

    private static func encodeScan(_ scan: BackupScan) -> String {
        var fields: [(String, String)] = [
            ("id", BackupJSON.escape(scan.id)),
            ("fileName", BackupJSON.escape(scan.fileName)),
            ("filePath", BackupJSON.escape(scan.filePath)),
            ("timestamp", String(scan.timestamp)),
            ("fileSizeBytes", String(scan.fileSizeBytes)),
            ("pageCount", String(scan.pageCount)),
            ("ocrText", BackupJSON.escape(scan.ocrText)),
        ]
        if let loadId = scan.loadId { fields.append(("loadId", BackupJSON.escape(loadId))) }
        fields.append(("category", BackupJSON.escape(scan.category)))
        if let type = scan.linkedEntityType { fields.append(("linkedEntityType", BackupJSON.escape(type))) }
        if let id = scan.linkedEntityId { fields.append(("linkedEntityId", BackupJSON.escape(id))) }
        if let tag = LoadDocTag.fromStored(scan.docTag) { fields.append(("docTag", BackupJSON.escape(tag.rawValue))) }
        return object(fields)
    }

    /// Android `BackupScan` defaults: blank strings, one page, category OTHER, no load, no link.
    private static func scan(_ value: Any) throws -> BackupScan {
        let row = try dictionary(value)
        return BackupScan(
            id: string(row["id"]) ?? "",
            fileName: string(row["fileName"]) ?? "",
            filePath: string(row["filePath"]) ?? "",
            timestamp: int64(row["timestamp"]) ?? 0,
            fileSizeBytes: int64(row["fileSizeBytes"]) ?? 0,
            pageCount: int(row["pageCount"]) ?? 1,
            ocrText: string(row["ocrText"]) ?? "",
            loadId: string(row["loadId"]),
            category: string(row["category"]) ?? "OTHER",
            linkedEntityType: string(row["linkedEntityType"]),
            linkedEntityId: string(row["linkedEntityId"]),
            docTag: LoadDocTag.fromStored(string(row["docTag"]))?.rawValue
        )
    }

    private static func encodePhoto(_ photo: BackupPhoto) -> String {
        var fields: [(String, String)] = [
            ("id", BackupJSON.escape(photo.id)),
            ("fileName", BackupJSON.escape(photo.fileName)),
            ("filePath", BackupJSON.escape(photo.filePath)),
            ("latitude", String(photo.latitude)),
            ("longitude", String(photo.longitude)),
            ("city", BackupJSON.escape(photo.city)),
            ("state", BackupJSON.escape(photo.state)),
            ("zipCode", BackupJSON.escape(photo.zipCode)),
            ("timestamp", String(photo.timestamp)),
        ]
        if let loadId = photo.loadId { fields.append(("loadId", BackupJSON.escape(loadId))) }
        // Written only when set, like scans[], so an untagged photo keeps the old shape.
        if let tag = LoadDocTag.fromStored(photo.docTag) { fields.append(("docTag", BackupJSON.escape(tag.rawValue))) }
        return object(fields)
    }

    /// Android BackupPhoto defaults: blank strings, 0 coordinates, no load.
    private static func photo(_ value: Any) throws -> BackupPhoto {
        let row = try dictionary(value)
        return BackupPhoto(
            id: string(row["id"]) ?? "",
            fileName: string(row["fileName"]) ?? "",
            filePath: string(row["filePath"]) ?? "",
            latitude: double(row["latitude"]) ?? 0,
            longitude: double(row["longitude"]) ?? 0,
            city: string(row["city"]) ?? "",
            state: string(row["state"]) ?? "",
            zipCode: string(row["zipCode"]) ?? "",
            timestamp: int64(row["timestamp"]) ?? 0,
            loadId: string(row["loadId"]),
            docTag: LoadDocTag.fromStored(string(row["docTag"]))?.rawValue
        )
    }

    private static func task(_ value: Any) throws -> BackupMaintenanceTask {
        let row = try dictionary(value)
        return BackupMaintenanceTask(
            id: int64(row["id"]) ?? 0,
            title: string(row["title"]) ?? "",
            startDate: string(row["startDate"]) ?? "",
            reminderType: string(row["reminderType"]) ?? "DATE",
            intervalMiles: double(row["intervalMiles"]),
            odometerAtStart: double(row["odometerAtStart"]),
            dueDate: string(row["dueDate"]),
            isCompleted: boolValue(row["isCompleted"]) ?? false,
            completedAt: int64(row["completedAt"]),
            notifiedAt: int64(row["notifiedAt"]),
            createdAt: int64(row["createdAt"]) ?? 0,
            updatedAt: int64(row["updatedAt"]) ?? 0,
            repeatIntervalDays: (wholeNumber(row["intervalDays"]) ?? wholeNumber(row["repeatIntervalDays"]))
                .flatMap { $0 > 0 && $0 <= 36_500 ? Int($0) : nil },
            snoozeMiles: wholeNumber(row["snoozeMiles"]).map { max(0, $0) }
        )
    }

    private static func archive(_ value: Any) throws -> BackupMaintenanceArchive {
        let row = try dictionary(value)
        return BackupMaintenanceArchive(
            id: int64(row["id"]) ?? 0,
            serviceName: string(row["serviceName"]) ?? "",
            serviceDate: string(row["serviceDate"]) ?? "",
            description: string(row["description"]) ?? "",
            amount: double(row["amount"]) ?? 0,
            photoPath: string(row["photoPath"]),
            ocrText: string(row["ocrText"]),
            createdAt: int64(row["createdAt"]) ?? 0,
            odometer: wholeNumber(row["odometer"]).flatMap { $0 >= 0 && $0 < 100_000_000 ? Int($0) : nil },
            category: string(row["category"])
        )
    }

    /// `{ "value": miles, "at": millis }`. Anything else reads as absent.
    private static func calibration(_ value: Any?) -> BackupOdometerCalibration? {
        guard let row = value as? [String: Any],
              let miles = wholeNumber(row["value"]), miles > 0, miles < 100_000_000,
              let at = wholeNumber(row["at"]), at > 0
        else { return nil }
        return BackupOdometerCalibration(value: miles, at: at)
    }

    /// An integer, or a whole-ish double (Gson may write `427150.0`).
    private static func wholeNumber(_ value: Any?) -> Int64? {
        guard let number = double(value), number.isFinite, abs(number) < 9e15 else { return nil }
        return Int64(number.rounded(.toNearestOrAwayFromZero))
    }

    private static func expense(_ value: Any) throws -> BackupMiscExpense {
        let row = try dictionary(value)
        let loadId: String? = {
            if let text = string(row["loadId"]) { return text }
            return int64(row["loadId"]).map(String.init)
        }()
        return BackupMiscExpense(
            id: int(row["id"]) ?? 0,
            amountCents: int64(row["amountCents"]) ?? 0,
            description: string(row["description"]) ?? "",
            date: string(row["date"]) ?? "",
            dateEpochMillis: string(row["date"]) == nil ? int64(row["date"]) : nil,
            receiptPhotoPath: string(row["receiptPhotoPath"]),
            receiptFileName: string(row["receiptFileName"]),
            category: string(row["category"]),
            reimbStatus: string(row["reimbStatus"]),
            loadId: loadId,
            createdAt: int64(row["createdAt"]) ?? 0,
            updatedAt: int64(row["updatedAt"]) ?? 0,
            uuid: string(row["uuid"])
        )
    }

    private static func perDiemOverride(_ value: Any) throws -> BackupPerDiemOverride {
        let row = try dictionary(value)
        return BackupPerDiemOverride(date: string(row["date"]) ?? "", included: boolValue(row["included"]) ?? false)
    }

    /// A damaged tax or Rate map block reads as absent (keep the phone's) rather than failing the restore.
    private static func taxProfile(_ value: Any?) -> BackupTaxProfile? {
        guard let row = value as? [String: Any] else { return nil }
        var taxes: [String: Int64]?
        if let map = row["priorYearTaxCentsByYear"] as? [String: Any] {
            taxes = map.compactMapValues { int64($0) }
        }
        var agi: [String: Bool]?
        if let map = row["priorYearHighAgiByYear"] as? [String: Any] {
            agi = map.compactMapValues { boolValue($0) }
        }
        return BackupTaxProfile(
            driverType: string(row["driverType"]),
            filingStatus: string(row["filingStatus"]) ?? FilingStatus.single.key,
            allowNetFallbackOnMissingGross: boolValue(row["allowNetFallbackOnMissingGross"]),
            quarterlyMode: string(row["quarterlyMode"]) ?? QuarterlyMode.actualYtd.key,
            priorYearTaxCentsByYear: taxes,
            priorYearHighAgiByYear: agi
        )
    }

    private static func taxPayments(_ value: Any?) -> [BackupTaxPayment]? {
        guard let rows = value as? [Any] else { return nil }
        return rows.compactMap { item -> BackupTaxPayment? in
            guard let row = item as? [String: Any] else { return nil }
            return BackupTaxPayment(
                id: string(row["id"]) ?? "",
                taxYear: int(row["taxYear"]) ?? 0,
                quarter: int(row["quarter"]) ?? 0,
                amountCents: int64(row["amountCents"]) ?? 0,
                paidDate: string(row["paidDate"]) ?? "",
                confirmationNote: string(row["confirmationNote"]) ?? ""
            )
        }
    }

    private static func rateMapPrefs(_ value: Any?) -> BackupRateMapPrefs? {
        guard let row = value as? [String: Any] else { return nil }
        return BackupRateMapPrefs(
            direction: string(row["direction"]) ?? RateMapDirection.outbound.key,
            period: string(row["period"]) ?? RateMapPeriod.month.key,
            milesBasis: string(row["milesBasis"]) ?? RateMapMilesBasis.allMiles.key,
            selectedState: string(row["selectedState"])
        )
    }

    private static func settings(_ value: Any) -> BackupAppSettings? {
        guard let row = value as? [String: Any] else { return nil }
        return BackupAppSettings(
            themeModeOrdinal: int(row["themeModeOrdinal"]),
            languageOrdinal: int(row["languageOrdinal"]),
            reduceMotion: boolValue(row["reduceMotion"]),
            oledDark: boolValue(row["oledDark"]),
            dynamicColor: boolValue(row["dynamicColor"]),
            parserAutoUpdate: boolValue(row["parserAutoUpdate"]),
            parserPriceThresholdPercent: double(row["parserPriceThresholdPercent"]),
            quietHoursEnabled: boolValue(row["quietHoursEnabled"]),
            quietHoursStart: int(row["quietHoursStart"]),
            quietHoursEnd: int(row["quietHoursEnd"]),
            quietHoursStartMinutes: int(row["quietHoursStartMinutes"]),
            quietHoursEndMinutes: int(row["quietHoursEndMinutes"]),
            notifyMissingWeek: boolValue(row["notifyMissingWeek"]),
            notifyMaintenance: boolValue(row["notifyMaintenance"]),
            lastEquipmentType: string(row["lastEquipmentType"]),
            weeklyProfitGoal: double(row["weeklyProfitGoal"]),
            rpmMinProfit: double(row["rpmMinProfit"]),
            rpmTargetProfit: double(row["rpmTargetProfit"]),
            telegramChatId: int64(row["telegramChatId"]),
            loadWeekStartDay: int(row["loadWeekStartDay"]),
            dieselWeekStartDay: int(row["dieselWeekStartDay"]),
            distanceUnit: string(row["distanceUnit"])
        )
    }

    private static func cents(_ value: Any?) throws -> Int64? {
        if value == nil || value is NSNull { return nil }
        if value is NSNumber { return try strictInt64(value) }
        if let row = value as? [String: Any] { return try strictInt64(row["cents"]) }
        throw BackupDecodeError.corrupted
    }

    private static func thousandths(_ value: Any?) throws -> Int64? {
        if value == nil || value is NSNull { return nil }
        if value is NSNumber { return try strictInt64(value) }
        if let row = value as? [String: Any] { return try strictInt64(row["thousandths"]) }
        throw BackupDecodeError.corrupted
    }

    /// Money is a whole number of cents or thousandths. `true`, `1250.50` or a value past
    /// Int64 is a damaged or hand-edited file, not $0.01 or $12.50.
    private static func strictInt64(_ value: Any?) throws -> Int64 {
        guard let number = value as? NSNumber else { throw BackupDecodeError.corrupted }
        let type = String(cString: number.objCType)
        if type == "c" || type == "B" { throw BackupDecodeError.corrupted }
        if type == "f" || type == "d" {
            let double = number.doubleValue
            guard double.isFinite, double.rounded(.towardZero) == double,
                  double >= -9_223_372_036_854_775_808.0, double < 9_223_372_036_854_775_808.0 else {
                throw BackupDecodeError.corrupted
            }
            return Int64(double)
        }
        if type == "Q", number.uint64Value > UInt64(Int64.max) { throw BackupDecodeError.corrupted }
        return number.int64Value
    }

    /// One JSON value, at most 32 levels deep. A second value after it is rejected.
    /// Scans UTF-8 bytes, not Characters: a combining mark right after `"` or `\\` would merge
    /// into one Character and flip the in-string state on a valid Russian backup.
    private static func rejectUnsafeJSON(_ text: String) throws {
        let quote: UInt8 = 0x22, backslash: UInt8 = 0x5C
        var depth = 0
        var inString = false
        var escaped = false
        var started = false
        var closed = false
        for byte in text.utf8 {
            let isSpace = byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
            if closed {
                if isSpace { continue }
                throw BackupDecodeError.corrupted
            }
            if inString {
                if escaped {
                    escaped = false
                } else if byte == backslash {
                    escaped = true
                } else if byte == quote {
                    inString = false
                }
                continue
            }
            switch byte {
            case quote:
                inString = true
                started = true
            case 0x7B, 0x5B:
                started = true
                depth += 1
                if depth > 32 { throw BackupDecodeError.corrupted }
            case 0x7D, 0x5D:
                if depth == 0 { throw BackupDecodeError.corrupted }
                depth -= 1
                if depth == 0 { closed = true }
            default:
                if !isSpace { started = true }
            }
        }
        if !started || inString || depth != 0 { throw BackupDecodeError.corrupted }
    }

    private static func string(_ value: Any?) -> String? {
        if value == nil || value is NSNull { return nil }
        return value as? String
    }

    private static func int(_ value: Any?) -> Int? {
        guard let number = int64(value) else { return nil }
        return Int(number)
    }

    private static func int64(_ value: Any?) -> Int64? {
        if value == nil || value is NSNull { return nil }
        if let number = value as? NSNumber { return number.int64Value }
        return nil
    }

    private static func double(_ value: Any?) -> Double? {
        if value == nil || value is NSNull { return nil }
        if let number = value as? NSNumber { return number.doubleValue }
        return nil
    }

    private static func boolValue(_ value: Any?) -> Bool? {
        if value == nil || value is NSNull { return nil }
        if let number = value as? NSNumber { return number.boolValue }
        return nil
    }
}

enum BackupJSON {
    static func stripBOM(_ text: String) -> String {
        text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
    }

    static func escape(_ raw: String) -> String {
        var out = "\""
        for scalar in raw.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{0008}": out += "\\b"
            case "\u{000C}": out += "\\f"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
        return out
    }

    /// Java `Double.toString` for the finite values a backup actually stores.
    static func renderDouble(_ value: Double) -> String {
        guard value.isFinite else { return "0.0" }
        let text = String(value)
        if text.contains(".") || text.contains("e") || text.contains("E") { return text }
        return text + ".0"
    }
}

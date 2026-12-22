import Foundation

/// Android `BackupData`. Photos, scans and receipt bytes are not in the file.
///
/// `miscExpenses` and `perDiemOverrides` are optional. `nil` means the file does not carry
/// them (older files from either platform), and restore leaves those local rows alone.
public struct BackupData: Equatable, Sendable {
    public var schemaVersion: Int
    public var version: Int
    public var exportedAt: Int64
    public var accountId: String?
    public var loads: [BackupLoad]
    public var paychecks: [BackupPaycheck]
    public var diesel: [BackupDiesel]
    public var maintenanceTasks: [BackupMaintenanceTask]
    public var maintenanceArchive: [BackupMaintenanceArchive]
    public var appSettings: BackupAppSettings?
    /// Optional. Omitted when empty so a manual export stays byte-compatible with Android Gson.
    /// The device model and `ios`, written by earlier iOS copies. Android ignores unknown keys.
    public var originDevice: String?
    public var originPlatform: String?
    public var miscExpenses: [BackupMiscExpense]?
    public var perDiemOverrides: [BackupPerDiemOverride]?
    /// iOS only, optional. Old files stored the on-device trial start here. Decode still accepts it
    /// so a restore does not fail; the app does not grant Premium from it.
    public var trialStartedAt: Int64?
    /// Week-start days (`yyyy-MM-dd`) the driver marked "Off duty" on the paycheck screen.
    /// `nil`: the file does not carry the list and restore keeps the phone's.
    public var paycheckOffDutyWeeks: [String]?
    /// Optional. `nil` when the file has no calibration; restore then keeps the phone's.
    public var odometerCalibration: BackupOdometerCalibration?
    /// Driver type, filing status, quarterly mode. `nil` = the file predates the field (driver type
    /// is then inferred) and restore keeps the phone's profile.
    public var taxProfile: BackupTaxProfile?
    /// Recorded 1040-ES payments. `nil` = the file predates the field; local rows stay.
    public var taxPayments: [BackupTaxPayment]?
    /// Rate map direction, period, miles basis, state. `nil` = the file predates the field.
    public var rateMapPrefs: BackupRateMapPrefs?
    /// Saved documents (Android `scans`). `nil` = the file predates the key; the phone's scans stay.
    public var scans: [BackupScan]?
    /// Photo rows (Android photos). Their bytes are only in a .zip backup. nil = not carried.
    public var photos: [BackupPhoto]?

    public init(
        schemaVersion: Int = 0,
        version: Int = 0,
        exportedAt: Int64 = 0,
        accountId: String? = nil,
        loads: [BackupLoad] = [],
        paychecks: [BackupPaycheck] = [],
        diesel: [BackupDiesel] = [],
        maintenanceTasks: [BackupMaintenanceTask] = [],
        maintenanceArchive: [BackupMaintenanceArchive] = [],
        appSettings: BackupAppSettings? = nil,
        originDevice: String? = nil,
        originPlatform: String? = nil,
        miscExpenses: [BackupMiscExpense]? = nil,
        perDiemOverrides: [BackupPerDiemOverride]? = nil,
        trialStartedAt: Int64? = nil,
        paycheckOffDutyWeeks: [String]? = nil,
        odometerCalibration: BackupOdometerCalibration? = nil,
        taxProfile: BackupTaxProfile? = nil,
        taxPayments: [BackupTaxPayment]? = nil,
        rateMapPrefs: BackupRateMapPrefs? = nil,
        scans: [BackupScan]? = nil,
        photos: [BackupPhoto]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.version = version
        self.exportedAt = exportedAt
        self.accountId = accountId
        self.loads = loads
        self.paychecks = paychecks
        self.diesel = diesel
        self.maintenanceTasks = maintenanceTasks
        self.maintenanceArchive = maintenanceArchive
        self.appSettings = appSettings
        self.originDevice = originDevice
        self.originPlatform = originPlatform
        self.miscExpenses = miscExpenses
        self.perDiemOverrides = perDiemOverrides
        self.trialStartedAt = trialStartedAt
        self.paycheckOffDutyWeeks = paycheckOffDutyWeeks
        self.odometerCalibration = odometerCalibration
        self.taxProfile = taxProfile
        self.taxPayments = taxPayments
        self.rateMapPrefs = rateMapPrefs
        self.scans = scans
        self.photos = photos
    }
}

/// Android `BackupMiscExpense`. `uuid` is the iOS row id; Android ignores the key.
///
/// `category`, `reimbStatus`, `loadId` and `receiptFileName` are new keys (expenses redesign).
/// Old readers ignore them; `receiptPhotoPath` keeps the same bare file name for them.
public struct BackupMiscExpense: Equatable, Sendable {
    public var id: Int
    public var amountCents: Int64
    public var description: String
    /// `yyyy-MM-dd` as written. Readers also accept a `yyyy-MM-dd[T ]...` prefix.
    public var date: String
    /// Set when the file stored `date` as epoch ms instead of a string.
    public var dateEpochMillis: Int64?
    public var receiptPhotoPath: String?
    public var receiptFileName: String?
    public var category: String?
    public var reimbStatus: String?
    /// Id of the linked load in the same file's `loads[]` (a string there). A numeric value also reads.
    public var loadId: String?
    public var createdAt: Int64
    public var updatedAt: Int64
    public var uuid: String?

    public init(
        id: Int = 0,
        amountCents: Int64 = 0,
        description: String = "",
        date: String = "",
        dateEpochMillis: Int64? = nil,
        receiptPhotoPath: String? = nil,
        receiptFileName: String? = nil,
        category: String? = nil,
        reimbStatus: String? = nil,
        loadId: String? = nil,
        createdAt: Int64 = 0,
        updatedAt: Int64 = 0,
        uuid: String? = nil
    ) {
        self.id = id
        self.amountCents = amountCents
        self.description = description
        self.date = date
        self.dateEpochMillis = dateEpochMillis
        self.receiptPhotoPath = receiptPhotoPath
        self.receiptFileName = receiptFileName
        self.category = category
        self.reimbStatus = reimbStatus
        self.loadId = loadId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.uuid = uuid
    }
}

/// A backup expense row after the read rules (spec section 2): defaults filled, bare receipt
/// name, `createdAt` kept (missing = `updatedAt`), business date resolved.
public struct ExpenseBackupModel: Equatable, Sendable {
    public var amountCents: Int64
    public var description: String
    public var date: FinanceDate
    public var category: ExpenseCategory
    public var reimbStatus: ReimbursementStatus
    public var loadId: String?
    public var receiptFileName: String?
    public var createdAtMillis: Int64
    public var updatedAtMillis: Int64

    public init(
        amountCents: Int64,
        description: String,
        date: FinanceDate,
        category: ExpenseCategory,
        reimbStatus: ReimbursementStatus,
        loadId: String?,
        receiptFileName: String?,
        createdAtMillis: Int64,
        updatedAtMillis: Int64
    ) {
        self.amountCents = amountCents
        self.description = description
        self.date = date
        self.category = category
        self.reimbStatus = reimbStatus
        self.loadId = loadId
        self.receiptFileName = receiptFileName
        self.createdAtMillis = createdAtMillis
        self.updatedAtMillis = updatedAtMillis
    }

    public init(row: BackupMiscExpense, zone: TimeZone) {
        let created = row.createdAt > 0 ? row.createdAt : row.updatedAt
        let date = ExpenseRecordRules.parseBackupDate(
            rawString: row.date,
            rawEpochMillis: row.dateEpochMillis,
            zone: zone,
            createdAtMillis: created > 0 ? created : nil
        ) ?? FinanceDate.of(epochMillis: 0, zone: zone)
        let loadId = row.loadId?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(
            amountCents: row.amountCents,
            description: row.description,
            date: date,
            category: ExpenseCategory(raw: row.category),
            reimbStatus: ReimbursementStatus(raw: row.reimbStatus),
            loadId: (loadId?.isEmpty ?? true) ? nil : loadId,
            receiptFileName: ExpenseRecordRules.receiptName(
                fileName: row.receiptFileName, photoPath: row.receiptPhotoPath
            ),
            createdAtMillis: created,
            updatedAtMillis: row.updatedAt
        )
    }

    /// The row the writer emits. `receiptPhotoPath` repeats the bare name for old readers.
    public func backupRow(id: Int, uuid: String?) -> BackupMiscExpense {
        BackupMiscExpense(
            id: id,
            amountCents: amountCents,
            description: description,
            date: date.iso,
            receiptPhotoPath: receiptFileName,
            receiptFileName: receiptFileName,
            category: category.rawValue,
            reimbStatus: reimbStatus.rawValue,
            loadId: loadId,
            createdAt: createdAtMillis,
            updatedAt: updatedAtMillis,
            uuid: uuid
        )
    }
}

/// Android `BackupPerDiemOverride`: one manual per-diem day (`yyyy-MM-dd`).
public struct BackupPerDiemOverride: Equatable, Sendable {
    public var date: String
    public var included: Bool

    public init(date: String = "", included: Bool = false) {
        self.date = date
        self.included = included
    }
}

public enum BackupDecodeError: Error, Equatable, Sendable {
    case invalidFormat
    case corrupted
    case schemaTooNew(Int)
}

public struct BackupJournal: Equatable, Sendable {
    public var loads: [BackupLoad]
    public var paychecks: [BackupPaycheck]
    public var diesel: [BackupDiesel]
    public var maintenanceTasks: [BackupMaintenanceTask]
    public var maintenanceArchive: [BackupMaintenanceArchive]
    public var appSettings: BackupAppSettings?
    public var miscExpenses: [BackupMiscExpense]
    public var perDiemOverrides: [BackupPerDiemOverride]
    public var paycheckOffDutyWeeks: [String]?
    public var odometerCalibration: BackupOdometerCalibration?
    /// `nil` here means "leave the phone's value alone" when the journal is applied.
    public var taxProfile: BackupTaxProfile?
    public var taxPayments: [BackupTaxPayment]?
    public var rateMapPrefs: BackupRateMapPrefs?

    public init(
        loads: [BackupLoad] = [],
        paychecks: [BackupPaycheck] = [],
        diesel: [BackupDiesel] = [],
        maintenanceTasks: [BackupMaintenanceTask] = [],
        maintenanceArchive: [BackupMaintenanceArchive] = [],
        appSettings: BackupAppSettings? = nil,
        miscExpenses: [BackupMiscExpense] = [],
        perDiemOverrides: [BackupPerDiemOverride] = [],
        paycheckOffDutyWeeks: [String]? = nil,
        odometerCalibration: BackupOdometerCalibration? = nil,
        taxProfile: BackupTaxProfile? = nil,
        taxPayments: [BackupTaxPayment]? = nil,
        rateMapPrefs: BackupRateMapPrefs? = nil
    ) {
        self.loads = loads
        self.paychecks = paychecks
        self.diesel = diesel
        self.maintenanceTasks = maintenanceTasks
        self.maintenanceArchive = maintenanceArchive
        self.appSettings = appSettings
        self.miscExpenses = miscExpenses
        self.perDiemOverrides = perDiemOverrides
        self.paycheckOffDutyWeeks = paycheckOffDutyWeeks
        self.odometerCalibration = odometerCalibration
        self.taxProfile = taxProfile
        self.taxPayments = taxPayments
        self.rateMapPrefs = rateMapPrefs
    }
}

public enum BackupRestoreRejection: Equatable, Sendable {
    case wrongAccount
    case unboundAccount
    case schemaTooNew(Int)
    case corrupted
    case invalidFormat
    case tooLarge
}

public enum BackupRestoreOutcome: Equatable, Sendable {
    case replaced(BackupJournal)
    case rejected(BackupRestoreRejection)
}

/// Backup `taxProfile` (Android `BackupTaxProfile`). Maps are keyed by year as a string.
public struct BackupTaxProfile: Equatable, Sendable {
    public var driverType: String?
    public var filingStatus: String
    public var allowNetFallbackOnMissingGross: Bool?
    public var quarterlyMode: String
    public var priorYearTaxCentsByYear: [String: Int64]?
    public var priorYearHighAgiByYear: [String: Bool]?

    public init(
        driverType: String? = nil,
        filingStatus: String = FilingStatus.single.key,
        allowNetFallbackOnMissingGross: Bool? = nil,
        quarterlyMode: String = QuarterlyMode.actualYtd.key,
        priorYearTaxCentsByYear: [String: Int64]? = nil,
        priorYearHighAgiByYear: [String: Bool]? = nil
    ) {
        self.driverType = driverType
        self.filingStatus = filingStatus
        self.allowNetFallbackOnMissingGross = allowNetFallbackOnMissingGross
        self.quarterlyMode = quarterlyMode
        self.priorYearTaxCentsByYear = priorYearTaxCentsByYear
        self.priorYearHighAgiByYear = priorYearHighAgiByYear
    }

    public init(settings: TaxSettings) {
        self.init(
            driverType: settings.driverType?.key,
            filingStatus: settings.filingStatus.key,
            allowNetFallbackOnMissingGross: settings.allowNetFallback,
            quarterlyMode: settings.quarterlyMode.key,
            priorYearTaxCentsByYear: Dictionary(
                uniqueKeysWithValues: settings.priorYearTaxCentsByYear.map { (String($0.key), $0.value) }
            ),
            priorYearHighAgiByYear: Dictionary(
                uniqueKeysWithValues: settings.priorYearHighAgiByYear.map { (String($0.key), $0.value) }
            )
        )
    }

    public var settings: TaxSettings {
        TaxSettings(
            driverType: DriverType(key: driverType),
            filingStatus: FilingStatus(key: filingStatus),
            allowNetFallback: allowNetFallbackOnMissingGross,
            quarterlyMode: QuarterlyMode(key: quarterlyMode),
            priorYearTaxCentsByYear: Self.byYear(priorYearTaxCentsByYear),
            priorYearHighAgiByYear: Self.byYear(priorYearHighAgiByYear)
        )
    }

    private static func byYear<Value>(_ map: [String: Value]?) -> [Int: Value] {
        var result: [Int: Value] = [:]
        for (key, value) in map ?? [:] {
            if let year = Int(key.trimmingCharacters(in: .whitespaces)) { result[year] = value }
        }
        return result
    }
}

/// Backup `taxPayments[]` (Android `BackupTaxPayment`).
public struct BackupTaxPayment: Equatable, Sendable {
    public var id: String
    public var taxYear: Int
    public var quarter: Int
    public var amountCents: Int64
    public var paidDate: String
    public var confirmationNote: String

    public init(
        id: String = "",
        taxYear: Int = 0,
        quarter: Int = 0,
        amountCents: Int64 = 0,
        paidDate: String = "",
        confirmationNote: String = ""
    ) {
        self.id = id
        self.taxYear = taxYear
        self.quarter = quarter
        self.amountCents = amountCents
        self.paidDate = paidDate
        self.confirmationNote = confirmationNote
    }

    public init(payment: TaxPayment) {
        self.init(
            id: payment.id,
            taxYear: payment.taxYear,
            quarter: payment.quarter,
            amountCents: payment.amountCents,
            paidDate: payment.paidDate,
            confirmationNote: payment.confirmationNote
        )
    }

    public var payment: TaxPayment {
        TaxPayment(
            id: id, taxYear: taxYear, quarter: quarter, amountCents: amountCents,
            paidDate: paidDate, confirmationNote: confirmationNote
        )
    }

    public var isValid: Bool { payment.isValid }
}

/// Backup `rateMapPrefs` (Android `BackupRateMapPrefs`).
public struct BackupRateMapPrefs: Equatable, Sendable {
    public var direction: String
    public var period: String
    public var milesBasis: String
    public var selectedState: String?

    public init(
        direction: String = RateMapDirection.outbound.key,
        period: String = RateMapPeriod.month.key,
        milesBasis: String = RateMapMilesBasis.allMiles.key,
        selectedState: String? = nil
    ) {
        self.direction = direction
        self.period = period
        self.milesBasis = milesBasis
        self.selectedState = selectedState
    }

    public init(prefs: RateMapPrefs) {
        self.init(
            direction: prefs.direction.key,
            period: prefs.period.key,
            milesBasis: prefs.milesBasis.key,
            selectedState: prefs.selectedState
        )
    }

    public var prefs: RateMapPrefs {
        RateMapPrefs(
            direction: RateMapDirection(key: direction),
            period: RateMapPeriod(key: period),
            milesBasis: RateMapMilesBasis(key: milesBasis),
            selectedState: selectedState
        )
    }
}

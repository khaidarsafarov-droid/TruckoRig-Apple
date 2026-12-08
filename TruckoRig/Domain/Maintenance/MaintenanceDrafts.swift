import Foundation

/// Editor state for a new reminder. Port of `TaskDraft` validation in `MaintenanceViewModel.saveTask`.
public struct MaintenanceTaskDraft: Equatable, Sendable {
    public var title: String
    public var startDate: String
    public var reminderType: MaintenanceReminderType
    public var intervalMiles: String
    public var odometerAtStart: String
    public var dueDate: String
    /// Empty means a one-time date reminder. Miles reminders ignore the field.
    public var repeatDays: String

    public init(
        title: String = "",
        startDate: String,
        reminderType: MaintenanceReminderType = .miles,
        intervalMiles: String = "",
        odometerAtStart: String = "",
        dueDate: String,
        repeatDays: String = ""
    ) {
        self.title = title
        self.startDate = startDate
        self.reminderType = reminderType
        self.intervalMiles = intervalMiles
        self.odometerAtStart = odometerAtStart
        self.dueDate = dueDate
        self.repeatDays = repeatDays
    }

    public enum Failure: String, Equatable, Sendable, Error {
        case emptyTitle
        case invalidInterval
        case invalidOdometer
        case invalidDueDate
        case invalidRepeat
    }

    public func validated(nowMillis: Int64) -> Result<MaintenanceTask, Failure> {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { return .failure(.emptyTitle) }
        switch reminderType {
        case .miles:
            guard let interval = DecimalInput.parse(intervalMiles), interval > 0 else {
                return .failure(.invalidInterval)
            }
            guard case .value(let odometer) = readOdometer() else {
                return .failure(.invalidOdometer)
            }
            return .success(MaintenanceTask(
                title: title,
                startDate: startDate,
                reminderType: .miles,
                intervalMiles: interval,
                odometerAtStart: odometer,
                createdAt: nowMillis,
                updatedAt: nowMillis
            ))
        case .milesOrDate:
            guard let interval = DecimalInput.parse(intervalMiles), interval > 0 else {
                return .failure(.invalidInterval)
            }
            guard case .value(let odometer) = readOdometer() else {
                return .failure(.invalidOdometer)
            }
            if dueDate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return .failure(.invalidDueDate)
            }
            guard case .success(let days) = Self.parseRepeatDays(repeatDays) else {
                return .failure(.invalidRepeat)
            }
            return .success(MaintenanceTask(
                title: title,
                startDate: startDate,
                reminderType: .milesOrDate,
                intervalMiles: interval,
                odometerAtStart: odometer,
                dueDate: dueDate,
                repeatIntervalDays: days,
                createdAt: nowMillis,
                updatedAt: nowMillis
            ))
        case .date:
            if dueDate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return .failure(.invalidDueDate)
            }
            let odometer: Double?
            switch readOdometer() {
            case .missing:
                odometer = nil
            case .value(let reading):
                odometer = reading
            case .invalid:
                return .failure(.invalidOdometer)
            }
            let repeatResult = Self.parseRepeatDays(repeatDays)
            guard case .success(let days) = repeatResult else {
                return .failure(.invalidRepeat)
            }
            return .success(MaintenanceTask(
                title: title,
                startDate: startDate,
                reminderType: .date,
                odometerAtStart: odometer,
                dueDate: dueDate,
                repeatIntervalDays: days,
                createdAt: nowMillis,
                updatedAt: nowMillis
            ))
        }
    }

    /// Blank is a one-time reminder. `0` and anything outside 1...3650 is an error.
    public static func parseRepeatDays(_ text: String) -> Result<Int?, Failure> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .success(nil) }
        guard let value = DecimalInput.parse(trimmed),
              value == value.rounded(.toNearestOrAwayFromZero),
              value >= 1,
              value <= 3_650
        else {
            return .failure(.invalidRepeat)
        }
        return .success(Int(value))
    }

    private enum OdometerRead {
        case missing
        case value(Double)
        case invalid
    }

    /// Blank is missing. A negative number or junk text is invalid. Zero is a real reading.
    private func readOdometer() -> OdometerRead {
        let trimmed = odometerAtStart.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .missing }
        guard let value = DecimalInput.parse(trimmed), value >= 0 else { return .invalid }
        return .value(value)
    }
}

public struct MaintenanceArchiveLineDraft: Equatable, Sendable, Identifiable {
    /// Editor row identity. Amount and description stay the equality, so a receipt line
    /// still matches after the screen rebuilds it.
    public var id: UUID
    public var description: String
    public var amount: String
    /// Saved archive row this editor line should update. Nil inserts a new row.
    public var existingID: String?

    public init(
        description: String = "",
        amount: String = "",
        existingID: String? = nil,
        id: UUID = UUID()
    ) {
        self.id = id
        self.description = description
        self.amount = amount
        self.existingID = existingID
    }

    public static func == (lhs: MaintenanceArchiveLineDraft, rhs: MaintenanceArchiveLineDraft) -> Bool {
        lhs.description == rhs.description && lhs.amount == rhs.amount
    }

    public func parsedAmount() -> Double? { DecimalInput.parse(amount) }
}

/// Port of `ArchiveDraft`.
public struct MaintenanceArchiveDraft: Equatable, Sendable {
    public var serviceName: String
    public var serviceDate: String
    public var lines: [MaintenanceArchiveLineDraft]
    public var photoPath: String?
    public var ocrText: String?
    /// Blank means the visit has no dash reading.
    public var odometer: String
    public var notes: String
    public var category: String

    public init(
        serviceName: String = "",
        serviceDate: String,
        lines: [MaintenanceArchiveLineDraft] = [MaintenanceArchiveLineDraft()],
        photoPath: String? = nil,
        ocrText: String? = nil,
        odometer: String = "",
        notes: String = "",
        category: String = ""
    ) {
        self.serviceName = serviceName
        self.serviceDate = serviceDate
        self.lines = lines
        self.photoPath = photoPath
        self.ocrText = ocrText
        self.odometer = odometer
        self.notes = notes
        self.category = category
    }

    public enum Failure: String, Equatable, Sendable {
        case emptyLines
        case emptyDescription
        case invalidAmount
        case invalidOdometer
    }

    public func filledLines() -> [MaintenanceArchiveLineDraft] {
        lines.filter {
            !$0.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !$0.amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public func validationError() -> Failure? {
        if case .invalid = readOdometer() { return .invalidOdometer }
        let filled = filledLines()
        if filled.isEmpty { return .emptyLines }
        for line in filled {
            if let failure = failure(for: line) { return failure }
        }
        return nil
    }

    /// The error for one filled line, so the form can mark that field.
    public func failure(for line: MaintenanceArchiveLineDraft) -> Failure? {
        let description = line.description.trimmingCharacters(in: .whitespacesAndNewlines)
        let amount = line.amount.trimmingCharacters(in: .whitespacesAndNewlines)
        if description.isEmpty && amount.isEmpty { return nil }
        if description.isEmpty { return .emptyDescription }
        guard let parsed = line.parsedAmount(), parsed >= 0 else { return .invalidAmount }
        return nil
    }

    public func toEntries(createdAt: Int64) -> [MaintenanceArchiveEntry] {
        guard validationError() == nil else { return [] }
        let reading = storedOdometer()
        let note = Self.blankToNil(notes)
        let tag = Self.blankToNil(category)
        return filledLines().map { line in
            MaintenanceArchiveEntry(
                id: line.existingID ?? UUID().uuidString,
                serviceName: serviceName.trimmingCharacters(in: .whitespacesAndNewlines),
                serviceDate: serviceDate,
                description: line.description.trimmingCharacters(in: .whitespacesAndNewlines),
                amount: MoneyCents.fromDollars(line.parsedAmount() ?? 0),
                photoPath: photoPath,
                ocrText: ocrText,
                createdAt: createdAt,
                odometer: reading,
                notes: note,
                category: tag
            )
        }
    }

    private static func blankToNil(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private enum OdometerRead {
        case empty
        case value(Double)
        case invalid
    }

    private func readOdometer() -> OdometerRead {
        let trimmed = odometer.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .empty }
        guard let value = DecimalInput.parse(trimmed), value >= 0 else { return .invalid }
        return .value(value)
    }

    private func storedOdometer() -> Double? {
        if case .value(let reading) = readOdometer() { return reading }
        return nil
    }

    public static func formatAmount(_ value: Double) -> String {
        value > 0 ? String(format: "%.2f", locale: Locale(identifier: "en_US"), value) : ""
    }

    /// Keeps a stored zero instead of a blank field, so an edited free line still saves.
    public static func formatStoredAmount(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    public static func fromVisit(_ visit: MaintenanceVisit) -> MaintenanceArchiveDraft {
        let lines = visit.lines.map { line in
            MaintenanceArchiveLineDraft(
                description: line.description,
                amount: formatStoredAmount(line.amount.dollars),
                existingID: line.id
            )
        }
        let reading = visit.odometer.map { formatStoredAmount($0) } ?? ""
        return MaintenanceArchiveDraft(
            serviceName: visit.shopName,
            serviceDate: visit.serviceDate,
            lines: lines.isEmpty ? [MaintenanceArchiveLineDraft()] : lines,
            photoPath: visit.photoPath,
            ocrText: visit.lines.first?.ocrText,
            odometer: reading,
            notes: visit.notes ?? "",
            category: visit.category ?? ""
        )
    }
}

/// One-time read of the stage-1 stub row (`dueDate` / `dueOdometer` / `cost` / `notes`).
///
/// The stub was not the Android model. A miles number becomes the interval with odometer 0,
/// because that column stored a single mileage figure and Android's base reading was never
/// captured. A cost or note becomes one archive line so the history is not dropped.
public enum MaintenanceLegacyImport {

    public struct Stub: Equatable, Sendable {
        public var id: String
        public var title: String
        public var dueDateISO: String?
        public var dueOdometer: Int?
        public var completedAtMillis: Int64?
        public var cost: Double?
        public var notes: String?
        public var updatedAtMillis: Int64

        public init(
            id: String,
            title: String,
            dueDateISO: String? = nil,
            dueOdometer: Int? = nil,
            completedAtMillis: Int64? = nil,
            cost: Double? = nil,
            notes: String? = nil,
            updatedAtMillis: Int64
        ) {
            self.id = id
            self.title = title
            self.dueDateISO = dueDateISO
            self.dueOdometer = dueOdometer
            self.completedAtMillis = completedAtMillis
            self.cost = cost
            self.notes = notes
            self.updatedAtMillis = updatedAtMillis
        }
    }

    public struct Imported: Equatable, Sendable {
        public var task: MaintenanceTask
        public var archive: MaintenanceArchiveEntry?
    }

    public static func convert(_ stub: Stub, fallbackStartDate: String) -> Imported {
        let start = stub.dueDateISO ?? fallbackStartDate
        let task: MaintenanceTask
        if let odometer = stub.dueOdometer {
            task = MaintenanceTask(
                id: stub.id,
                title: stub.title,
                startDate: start,
                reminderType: .miles,
                intervalMiles: Double(odometer),
                odometerAtStart: 0,
                isCompleted: stub.completedAtMillis != nil,
                completedAt: stub.completedAtMillis,
                createdAt: stub.updatedAtMillis,
                updatedAt: stub.updatedAtMillis
            )
        } else {
            task = MaintenanceTask(
                id: stub.id,
                title: stub.title,
                startDate: start,
                reminderType: .date,
                dueDate: stub.dueDateISO,
                isCompleted: stub.completedAtMillis != nil,
                completedAt: stub.completedAtMillis,
                createdAt: stub.updatedAtMillis,
                updatedAt: stub.updatedAtMillis
            )
        }
        let notes = stub.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let archive: MaintenanceArchiveEntry?
        if stub.cost != nil || !notes.isEmpty {
            archive = MaintenanceArchiveEntry(
                id: "legacy-\(stub.id)",
                serviceName: "",
                serviceDate: start,
                description: notes.isEmpty ? stub.title : notes,
                amount: MoneyCents.fromDollars(stub.cost ?? 0),
                createdAt: stub.updatedAtMillis
            )
        } else {
            archive = nil
        }
        return Imported(task: task, archive: archive)
    }
}

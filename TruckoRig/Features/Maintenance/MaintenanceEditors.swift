import SwiftUI
import UIKit

/// Shown when a ТО reminder exists and notification permission was refused.
struct MaintenanceNotificationDeniedCard: View {
    var body: some View {
        SoftCard {
            Text("maintenance.notify.denied.title")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            Text("maintenance.notify.denied.body")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Button("maintenance.notify.settings") {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(url)
            }
            .buttonStyle(.softSecondary)
        }
    }
}

/// New or edited reminder. Repeat is explicit: every N mi and/or every N days, both optional.
/// Validation matches `MaintenanceTaskDraft`.
struct MaintenanceTaskEditor: View {
    @State var draft: MaintenanceTaskDraft
    var editing: MaintenanceTask?
    var onSave: (MaintenanceTask) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    @State private var start = Date()
    @State private var due = Date()
    @State private var hasDueDate = false
    @State private var interval = ""
    @State private var odometer = ""
    @State private var errorKey: String?
    @State private var isSaving = false
    @State private var loaded = false
    @State private var isAskingToDiscard = false
    /// The form as it opened (after `load()`), so Cancel and swipe-down only ask when something changed.
    @State private var baseline: TaskSnapshot?

    private var system: MeasurementSystem { appState.settings.measurementSystem }
    private var calendar: Calendar { appState.settings.truckingWeek.calendar }
    private var format: MaintenanceFormat { MaintenanceFormat(system: system, calendar: calendar) }

    private var repeatDistanceTitle: LocalizedStringKey {
        switch system {
        case .miles: return "maintenance.repeat.miles"
        case .kilometers: return "maintenance.repeat.kilometers"
        }
    }

    private var editorTitle: LocalizedStringKey {
        editing == nil ? "maintenance.add.task" : "maintenance.edit.task"
    }

    private var repeatDays: Int? {
        guard let value = Int(draft.repeatDays.trimmingCharacters(in: .whitespacesAndNewlines)), value > 0 else {
            return nil
        }
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SoftTextField(
                        title: "maintenance.field.title",
                        text: $draft.title,
                        placeholder: "maintenance.field.titleHint"
                    )
                    DatePicker("maintenance.field.lastService", selection: $start, displayedComponents: .date)
                    SoftTextField(
                        title: UnitCopy.maintenanceOdometer(system),
                        text: $odometer,
                        keyboard: .numberPad
                    )
                }
                Section {
                    SoftTextField(
                        title: repeatDistanceTitle,
                        text: $interval,
                        placeholder: "maintenance.optional",
                        keyboard: .numberPad
                    )
                    SoftTextField(
                        title: "maintenance.repeat.days",
                        text: $draft.repeatDays,
                        placeholder: "maintenance.optional",
                        keyboard: .numberPad
                    )
                    Toggle("maintenance.due.toggle", isOn: $hasDueDate)
                        .tint(Color.forestPrimary)
                    if hasDueDate {
                        DatePicker("maintenance.dueDate", selection: $due, displayedComponents: .date)
                    }
                    if let target = targetLine {
                        Text(target)
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                } footer: {
                    Text("maintenance.repeat.footer")
                }
                if let errorKey {
                    Text(LocalizedStringKey(errorKey))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                }
            }
            .navigationTitle(editorTitle)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: load)
            .onChange(of: start) { _, _ in syncDueDate() }
            .onChange(of: draft.repeatDays) { _, _ in syncDueDate() }
            .keyboardDismissable()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        if isDirty { isAskingToDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                        .disabled(isSaving)
                }
            }
            .discardChangesGuard(isDirty: isDirty, isAsking: $isAskingToDiscard) { dismiss() }
        }
    }

    /// Everything the driver can change on the reminder form.
    private struct TaskSnapshot: Equatable {
        var title: String
        var start: String
        var odometer: String
        var interval: String
        var repeatDays: String
        var hasDueDate: Bool
        var due: String
    }

    private var snapshot: TaskSnapshot {
        TaskSnapshot(
            title: draft.title,
            start: MaintenanceMileage.isoDay(start, calendar: calendar),
            odometer: odometer,
            interval: interval,
            repeatDays: draft.repeatDays,
            hasDueDate: hasDueDate,
            due: hasDueDate ? MaintenanceMileage.isoDay(due, calendar: calendar) : ""
        )
    }

    private var isDirty: Bool {
        guard let baseline else { return false }
        return snapshot != baseline
    }

    /// "Next due at 442,150 mi" when an odometer and a mile interval are typed.
    private var targetLine: String? {
        let storedOdometer = DecimalInput.parse(format.storageText(odometer))
        let storedInterval = DecimalInput.parse(format.storageText(interval))
        guard let base = storedOdometer, let step = storedInterval, step > 0 else { return nil }
        return String(localized: "maintenance.target.next \(format.distance(base + step))")
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        start = MaintenanceMileage.parseDay(draft.startDate, calendar: calendar) ?? Date()
        if let saved = MaintenanceMileage.parseDay(draft.dueDate, calendar: calendar) {
            due = saved
            hasDueDate = true
        } else {
            due = calendar.date(byAdding: .month, value: 1, to: start) ?? start
        }
        interval = editing == nil ? draft.intervalMiles : displayText(draft.intervalMiles)
        odometer = editing == nil ? draft.odometerAtStart : displayText(draft.odometerAtStart)
        if editing == nil { syncDueDate() }
        baseline = snapshot
    }

    /// Saved values are stored miles; the fields show the driver's unit.
    private func displayText(_ stored: String) -> String {
        guard let miles = DecimalInput.parse(stored) else { return stored }
        return format.fieldText(miles)
    }

    private func syncDueDate() {
        guard loaded, let days = repeatDays,
              let next = calendar.date(byAdding: .day, value: days, to: start) else { return }
        due = next
        hasDueDate = true
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        draft.startDate = MaintenanceMileage.isoDay(start, calendar: calendar)
        draft.intervalMiles = format.storageText(interval)
        draft.odometerAtStart = format.storageText(odometer)
        draft.dueDate = hasDueDate ? MaintenanceMileage.isoDay(due, calendar: calendar) : ""
        draft.reminderType = draft.intervalMiles.trimmingCharacters(in: .whitespaces).isEmpty ? .date : .miles
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        switch draft.validated(nowMillis: now, editing: editing, calendar: calendar) {
        case .success(let task):
            do {
                try onSave(task)
                dismiss()
            } catch {
                errorKey = "maintenance.error.save"
            }
        case .failure(let failure):
            errorKey = failure.catalogKey(system: system)
        }
    }
}

/// Photos picked in a form before the record exists. Saved as JPEG copies on Save.
struct MaintenancePendingPhotos: View {
    @Binding var images: [UIImage]

    @State private var showsSource = false
    @State private var showsCamera = false
    @State private var showsLibrary = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.tight) {
                ForEach(Array(images.enumerated()), id: \.offset) { index, image in
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        Button {
                            images.remove(at: index)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(Color.forestText)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("action.delete")
                    }
                }
                Button {
                    showsSource = true
                } label: {
                    Image(systemName: "photo.badge.plus")
                        .font(.title3)
                        .foregroundStyle(Color.forestPrimary)
                        .frame(width: 64, height: 64)
                        .background(RoundedRectangle(cornerRadius: 8).stroke(Color.forestPrimary, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("maintenance.photo.add")
            }
        }
        .confirmationDialog("maintenance.photo.add", isPresented: $showsSource, titleVisibility: .visible) {
            Button("maintenance.camera") { showsCamera = true }
            Button("maintenance.gallery") { showsLibrary = true }
            Button("action.cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showsCamera) {
            MaintenancePhotoCameraSheet { image in images.append(image) }
        }
        .sheet(isPresented: $showsLibrary) {
            MaintenancePhotoLibraryPicker { picked in images.append(contentsOf: picked) }
        }
    }

    static func jpegs(_ images: [UIImage]) -> [Data] {
        images.compactMap { $0.jpegData(compressionQuality: 0.85) }
    }
}

/// One shop visit typed by hand: shop, date, odometer, category, as many lines as needed, and a
/// running total. A new visit can take photos here; a saved visit manages them in its detail view.
struct MaintenanceArchiveEditor: View {
    @State var draft: MaintenanceArchiveDraft
    var isEditing = false
    var seedPhotos: [UIImage] = []
    var seedPDF: Data? = nil
    var onSave: ([MaintenanceArchiveEntry], [Data]) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    @State private var serviceDate = Date()
    @State private var odometer = ""
    @State private var photos: [UIImage] = []
    @State private var errorKey: String?
    @State private var isSaving = false
    @State private var isAskingToDiscard = false
    /// The form as it opened (after the first `onAppear`), so Cancel and swipe-down only ask on changes.
    @State private var baseline: VisitSnapshot?

    private var format: MaintenanceFormat {
        MaintenanceFormat(appState.settings)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SoftTextField(
                        title: "maintenance.shop",
                        text: $draft.serviceName,
                        placeholder: "maintenance.shop.hint"
                    )
                    DatePicker("maintenance.when", selection: $serviceDate, displayedComponents: .date)
                    SoftTextField(
                        title: UnitCopy.maintenanceOdometer(appState.settings.measurementSystem),
                        text: $odometer,
                        placeholder: "maintenance.optional",
                        keyboard: .numberPad
                    )
                    Picker("maintenance.category", selection: $draft.category) {
                        ForEach(MaintenanceCategory.allCases, id: \.self) { category in
                            Text(category.titleKey).tag(category)
                        }
                    }
                }
                Section {
                    ForEach($draft.lines) { $line in
                        lineFields($line)
                    }
                    Button("maintenance.add.line") {
                        draft.lines.append(MaintenanceArchiveLineDraft())
                    }
                    Text(linesTotal(draft.totalCents().dollars))
                        .font(.appHeadline)
                        .foregroundStyle(Color.forestPrimary)
                } header: {
                    Text("maintenance.items")
                }
                if !isEditing {
                    Section {
                        MaintenancePendingPhotos(images: $photos)
                    } header: {
                        Text("maintenance.photos")
                    }
                }
                if let errorKey {
                    Text(LocalizedStringKey(errorKey))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                }
            }
            .navigationTitle(isEditing
                ? LocalizedStringKey("maintenance.edit.visit")
                : LocalizedStringKey("maintenance.add.archive"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                let calendar = appState.settings.truckingWeek.calendar
                serviceDate = MaintenanceMileage.parseDay(draft.serviceDate, calendar: calendar) ?? Date()
                if let miles = DecimalInput.parse(draft.odometer) {
                    odometer = format.fieldText(miles)
                }
                if photos.isEmpty, !seedPhotos.isEmpty {
                    photos = seedPhotos
                }
                if baseline == nil { baseline = snapshot }
            }
            .keyboardDismissable()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        if isDirty { isAskingToDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                        .disabled(isSaving)
                }
            }
            .discardChangesGuard(isDirty: isDirty, isAsking: $isAskingToDiscard) { dismiss() }
        }
    }

    /// Everything the driver can change on the visit form, including photos picked before Save.
    private struct VisitSnapshot: Equatable {
        var draft: MaintenanceArchiveDraft
        var day: String
        var odometer: String
        var photos: [ObjectIdentifier]
    }

    private var snapshot: VisitSnapshot {
        let calendar = appState.settings.truckingWeek.calendar
        return VisitSnapshot(
            draft: draft,
            day: MaintenanceMileage.isoDay(serviceDate, calendar: calendar),
            odometer: odometer,
            photos: photos.map(ObjectIdentifier.init)
        )
    }

    private var isDirty: Bool {
        guard let baseline else { return false }
        return snapshot != baseline
    }

    private func lineFields(_ line: Binding<MaintenanceArchiveLineDraft>) -> some View {
        VStack(alignment: .leading) {
            SoftTextField(title: "maintenance.line.name", text: line.description)
            SoftTextField(title: "maintenance.line.price", text: line.amount, keyboard: .decimalPad)
            if draft.lines.count > 1 {
                Button("action.delete", role: .destructive) {
                    draft.lines.removeAll { $0.id == line.wrappedValue.id }
                }
                .font(.appCaption)
            }
        }
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let calendar = appState.settings.truckingWeek.calendar
        draft.serviceDate = MaintenanceMileage.isoDay(serviceDate, calendar: calendar)
        draft.odometer = format.storageText(odometer)
        if let failure = draft.validationError() {
            errorKey = failure.catalogKey(system: appState.settings.measurementSystem)
            return
        }
        let entries = draft.toEntries(createdAt: Int64(Date().timeIntervalSince1970 * 1000))
        do {
            try onSave(entries, MaintenancePendingPhotos.jpegs(photos))
            dismiss()
        } catch {
            errorKey = "maintenance.error.save"
        }
    }
}

/// "Done": logs the service and restarts the reminder from the odometer typed here.
struct MaintenanceDoneSheet: View {
    var task: MaintenanceTask
    /// Estimated odometer now, in miles. Prefills the field and drives the soft warning.
    var estimate: Int64?
    var onSave: (MaintenanceDoneDraft.Outcome, [Data]) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    @State private var draft = MaintenanceDoneDraft(doneDate: "")
    @State private var doneDate = Date()
    @State private var odometer = ""
    @State private var photos: [UIImage] = []
    @State private var errorKey: String?
    @State private var isSaving = false
    @State private var loaded = false
    @State private var isAskingToDiscard = false
    /// The form as it opened (after `load()`), so Cancel and swipe-down only ask when something changed.
    @State private var baseline: MaintenanceDoneDraft?
    @State private var baselinePhotos = 0

    private var system: MeasurementSystem { appState.settings.measurementSystem }
    private var calendar: Calendar { appState.settings.truckingWeek.calendar }
    private var format: MaintenanceFormat { MaintenanceFormat(system: system, calendar: calendar) }

    /// The form's values in storage units.
    private var current: MaintenanceDoneDraft {
        var copy = draft
        copy.doneDate = MaintenanceMileage.isoDay(doneDate, calendar: calendar)
        copy.odometer = format.storageText(odometer)
        return copy
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("maintenance.done.date", selection: $doneDate, in: ...Date(), displayedComponents: .date)
                    VStack(alignment: .leading, spacing: 4) {
                        SoftTextField(
                            title: UnitCopy.maintenanceOdometer(system),
                            text: $odometer,
                            keyboard: .numberPad
                        )
                        if let estimate {
                            Text(String(localized: "maintenance.done.estimate \(format.distance(Double(estimate)))"))
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
                        ForEach(current.warnings(task: task, estimate: estimate), id: \.self) { warning in
                            Label(warningKey(warning), systemImage: "exclamationmark.triangle.fill")
                                .font(.appCaption)
                                .foregroundStyle(Color.forestWarning)
                        }
                    }
                } header: {
                    Text(task.title)
                }
                Section {
                    SoftTextField(
                        title: "maintenance.done.cost",
                        text: $draft.cost,
                        placeholder: "maintenance.optional",
                        keyboard: .decimalPad
                    )
                    SoftTextField(
                        title: "maintenance.shop",
                        text: $draft.shop,
                        placeholder: "maintenance.shop.hint"
                    )
                    ForEach($draft.lines) { $line in
                        VStack(alignment: .leading) {
                            SoftTextField(title: "maintenance.line.name", text: $line.description)
                            SoftTextField(title: "maintenance.line.price", text: $line.amount, keyboard: .decimalPad)
                            Button("action.delete", role: .destructive) {
                                draft.lines.removeAll { $0.id == line.id }
                            }
                            .font(.appCaption)
                        }
                    }
                    Button("maintenance.add.item") {
                        draft.lines.append(MaintenanceArchiveLineDraft())
                    }
                    Text(linesTotal(current.totalCents().dollars))
                        .font(.appHeadline)
                        .foregroundStyle(Color.forestPrimary)
                }
                Section {
                    MaintenancePendingPhotos(images: $photos)
                } header: {
                    Text("maintenance.photos")
                }
                if MaintenanceRollover.repeats(task) {
                    Section {
                        Toggle("maintenance.done.scheduleNext", isOn: $draft.scheduleNext)
                            .tint(Color.forestPrimary)
                        if draft.scheduleNext, let next = nextLine {
                            Text(next)
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
                    }
                }
                if let errorKey {
                    Text(LocalizedStringKey(errorKey))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                }
            }
            .navigationTitle("maintenance.done.title")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: load)
            .keyboardDismissable()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        if isDirty { isAskingToDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                        .disabled(isSaving)
                }
            }
            .discardChangesGuard(isDirty: isDirty, isAsking: $isAskingToDiscard) { dismiss() }
        }
    }

    /// Changed fields, added lines, or photos picked before Save.
    private var isDirty: Bool {
        guard loaded, let baseline else { return false }
        return current != baseline || photos.count != baselinePhotos
    }

    /// "Next: 442,150 mi · Jun 9, 2027"
    private var nextLine: String? {
        let preview = MaintenanceRollover.next(
            after: task,
            doneDate: current.doneDate,
            odometer: current.parsedOdometer(),
            nowMillis: 0,
            calendar: calendar
        )
        var parts: [String] = []
        if let step = preview.intervalMiles, step > 0, let base = current.parsedOdometer() {
            parts.append(format.distance(base + step))
        }
        if (preview.repeatIntervalDays ?? 0) > 0, let due = preview.dueDate {
            parts.append(format.date(due))
        }
        guard !parts.isEmpty else { return nil }
        return String(localized: "maintenance.done.next \(parts.joined(separator: " · "))")
    }

    private func warningKey(_ warning: MaintenanceDoneDraft.Warning) -> LocalizedStringKey {
        switch warning {
        case .belowPrevious: return "maintenance.done.warning.below"
        case .farFromEstimate: return "maintenance.done.warning.far"
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let today = MaintenanceMileage.isoDay(Date(), calendar: calendar)
        draft = MaintenanceDoneDraft(task: task, today: today, estimate: estimate)
        if let estimate { odometer = format.fieldText(Double(estimate)) }
        baseline = current
        baselinePhotos = photos.count
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let form = current
        if let failure = form.validationError(task: task) {
            errorKey = failure.catalogKey(system: system)
            return
        }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        guard let outcome = form.apply(to: task, nowMillis: now, calendar: calendar) else {
            errorKey = "maintenance.error.save"
            return
        }
        do {
            try onSave(outcome, MaintenancePendingPhotos.jpegs(photos))
            FeedbackManager.play(.navSelect)
            dismiss()
        } catch {
            errorKey = "maintenance.error.save"
        }
    }
}

/// "Update odometer": the truck's real reading. Later estimates start from it.
struct MaintenanceOdometerSheet: View {
    var estimate: Int64?
    var onSave: (OdometerCalibration) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    @State private var text = ""
    @State private var invalid = false
    @State private var isAskingToDiscard = false

    /// The field starts empty, so anything typed would be lost on Cancel or swipe-down.
    private var isDirty: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var format: MaintenanceFormat {
        MaintenanceFormat(appState.settings)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SoftTextField(
                        title: UnitCopy.maintenanceOdometer(appState.settings.measurementSystem),
                        text: $text,
                        keyboard: .numberPad
                    )
                    if let estimate {
                        Text(String(localized: "maintenance.done.estimate \(format.distance(Double(estimate)))"))
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    if invalid {
                        Text(LocalizedStringKey(UnitCopy.maintenanceOdometerError(appState.settings.measurementSystem)))
                            .font(.appCaption)
                            .foregroundStyle(Color.forestError)
                    }
                } footer: {
                    Text("maintenance.odometer.footer")
                }
            }
            .navigationTitle("maintenance.odometer.update")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDismissable()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        if isDirty { isAskingToDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                }
            }
            .discardChangesGuard(isDirty: isDirty, isAsking: $isAskingToDiscard) { dismiss() }
        }
    }

    private func save() {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        guard let calibration = MaintenanceOdometer.calibration(text: format.storageText(text), nowMillis: now) else {
            invalid = true
            return
        }
        onSave(calibration)
        dismiss()
    }
}

extension MaintenanceTaskDraft.Failure {
    func catalogKey(system: MeasurementSystem) -> String {
        switch self {
        case .emptyTitle: return "maintenance.error.title"
        case .invalidInterval:
            return UnitCopy.maintenanceIntervalError(system)
        case .invalidOdometer:
            return UnitCopy.maintenanceOdometerError(system)
        case .invalidDueDate: return "maintenance.error.due"
        case .invalidRepeatDays: return "maintenance.error.repeatDays"
        }
    }
}

extension MaintenanceArchiveDraft.Failure {
    func catalogKey(system: MeasurementSystem) -> String {
        switch self {
        case .emptyLines: return "maintenance.error.lines"
        case .emptyDescription: return "maintenance.error.description"
        case .invalidAmount: return "maintenance.error.amount"
        case .invalidOdometer: return UnitCopy.maintenanceOdometerError(system)
        }
    }
}

extension MaintenanceDoneDraft.Failure {
    func catalogKey(system: MeasurementSystem) -> String {
        switch self {
        case .invalidOdometer, .missingOdometer: return UnitCopy.maintenanceOdometerError(system)
        case .invalidAmount: return "maintenance.error.amount"
        case .emptyDescription: return "maintenance.error.description"
        }
    }
}

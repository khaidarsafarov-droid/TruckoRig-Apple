import SwiftUI
import UIKit

/// ТО: mileage and date reminders, completed items, and receipt history.
struct MaintenanceListView: View {

    @Environment(AppState.self) private var appState

    @State private var showsTaskEditor = false
    @State private var showsArchiveEditor = false
    @State private var editingTask: MaintenanceTask?
    @State private var editingVisit: MaintenanceVisit?
    @State private var doneRequest: MaintenanceDoneRequest?
    @State private var visitAfterDone: MaintenanceArchiveDraft?
    @State private var viewingReceipt: ReceiptPath?
    @State private var pendingDeletion: MaintenanceDeletion?
    @State private var isReadingReceipt = false
    @State private var photoError = false
    @State private var didRestorePending = false
    @State private var archiveSeed = MaintenanceArchiveDraft(serviceDate: "")
    @State private var page = MaintenancePage.reminders
    @State private var truckOdometer: TruckOdometerState?
    @State private var showsCalibration = false
    @State private var historyText = ""
    @State private var historyYear: Int?
    @State private var historyCategory: String?
    @State private var maintenanceDay = Date()
    @State private var sharePDF: ExportedBackup?

    private var week: TruckingWeek { appState.settings.truckingWeek }

    private var progress: [MaintenanceProgress] {
        let loads = mileageLoads
        return appState.catalog.maintenance
            .filter { !$0.isCompleted }
            .map { task in
                MaintenanceMileage.progress(
                    task: task,
                    loads: loads,
                    today: maintenanceDay,
                    week: week,
                    untrackedMiles: TruckOdometerCalibration.untrackedMiles(
                        taskStart: task.startDate,
                        state: truckOdometer,
                        calendar: week.calendar
                    )
                )
            }
    }

    private var spend: MaintenanceSpendSummary {
        MaintenanceSpend.summary(
            entries: appState.catalog.maintenanceArchive,
            loads: mileageLoads,
            today: maintenanceDay,
            calendar: week.calendar
        )
    }

    private var filteredVisits: [MaintenanceVisit] {
        MaintenanceHistory.matching(
            visits,
            query: MaintenanceHistoryQuery(text: historyText, year: historyYear, categoryID: historyCategory)
        )
    }

    private var completed: [MaintenanceTask] {
        Array(appState.catalog.maintenance.filter(\.isCompleted).prefix(10))
    }

    private var visits: [MaintenanceVisit] {
        MaintenanceVisits.group(appState.catalog.maintenanceArchive)
    }

    private var mileageLoads: [MaintenanceMileage.LoadInput] {
        appState.catalog.loads.map { load in
            MaintenanceMileage.LoadInput(
                tripId: load.tripId,
                id: load.id.uuidString,
                miles: load.totalMiles,
                date: MaintenanceMileage.isoDay(load.date, calendar: week.calendar),
                actualFinishDate: load.actualFinishDate.map {
                    MaintenanceMileage.isoDay($0, calendar: week.calendar)
                },
                lastDeliveryAt: load.lastDeliveryAt
            )
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Spacing.section) {
                Picker("screen.maintenance", selection: $page) {
                    Text("maintenance.tab.reminders").tag(MaintenancePage.reminders)
                    Text("maintenance.tab.history").tag(MaintenancePage.history)
                }
                .pickerStyle(.segmented)
                if page == .reminders {
                    taskSection
                    truckOdometerCard
                } else {
                    summaryCard
                    archiveSection
                }
            }
            .padding(Spacing.standard)
        }
        .forestBackground()
        .navigationTitle("screen.maintenance")
        .task(id: maintenanceDay) {
            let calendar = week.calendar
            let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) ?? Date()
            let delay = next.timeIntervalSinceNow
            if delay > 1 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            maintenanceDay = Date()
        }
        .onAppear {
            truckOdometer = try? appState.persistence.database.truckOdometer()
            openSharedOrPendingReceipt()
        }
        .sheet(isPresented: $showsTaskEditor, onDismiss: { editingTask = nil }) {
            MaintenanceTaskEditor(
                existing: editingTask,
                suggestedOdometer: editingTask == nil ? truckOdometer?.reading : nil
            ) { task in
                try MaintenanceReminderCenter.save(task, previous: editingTask, in: appState)
            }
        }
        .sheet(isPresented: $showsArchiveEditor, onDismiss: { editingVisit = nil }) {
            MaintenanceArchiveEditor(
                existing: editingVisit,
                draft: archiveSeed,
                onSave: { entries in
                    let previous = editingVisit?.ids ?? []
                    let kept = Set(entries.map(\.id))
                    let removed = previous.filter { !kept.contains($0) }
                    try appState.financeRepository().saveVisit(
                        entries,
                        removing: removed,
                        store: MediaStore(scope: appState.persistence.scope)
                    )
                    PendingReceiptStore.clear()
                },
                onCancel: { path in
                    discardUnsavedPhoto(path)
                },
                onPhotoFailed: { photoError = true }
            )
        }
        .sheet(item: $doneRequest, onDismiss: {
            truckOdometer = try? appState.persistence.database.truckOdometer()
            openVisitAfterDone()
        }) { request in
            MaintenanceDoneSheet(request: request) { miles in
                MaintenanceReminderCenter.complete(
                    request.task,
                    in: appState,
                    confirmedOdometer: miles
                )
            } onLogVisit: { miles in
                MaintenanceReminderCenter.complete(
                    request.task,
                    in: appState,
                    confirmedOdometer: miles
                )
                visitAfterDone = MaintenanceArchiveDraft(
                    serviceDate: todayISO,
                    lines: [MaintenanceArchiveLineDraft(description: request.task.title)]
                )
            }
        }
        .sheet(item: $viewingReceipt) { receipt in
            ReceiptViewer(relativePath: receipt.path, store: MediaStore(scope: appState.persistence.scope))
        }
        .sheet(isPresented: $showsCalibration) {
            MaintenanceCalibrationSheet(estimates: rawEstimates) { state in
                try appState.financeRepository().save(state)
                truckOdometer = state
            }
        }
        .sheet(item: $sharePDF) { exported in
            ShareSheet(items: [exported.url])
        }
        .alert("maintenance.error.photo", isPresented: $photoError) {
            Button("action.ok") {}
        }
        .alert(
            pendingDeletion?.kind == .visit ? "maintenance.delete.visit.title" : "maintenance.delete.task.title",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            presenting: pendingDeletion
        ) { deletion in
            Button("action.delete", role: .destructive) {
                deletion.perform()
                pendingDeletion = nil
            }
            Button("action.cancel", role: .cancel) { pendingDeletion = nil }
        } message: { deletion in
            Text(deletion.kind == .visit ? "maintenance.delete.visit.message" : "maintenance.delete.task.message")
        }
    }

    private var taskSection: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            header("maintenance.active") {
                editingTask = nil
                showsTaskEditor = true
            }
            if appState.maintenanceAlertsDenied && !progress.isEmpty {
                MaintenanceNotificationDeniedCard()
            }
            if progress.isEmpty {
                empty("maintenance.empty.tasks", action: "maintenance.empty.addTask") {
                    editingTask = nil
                    showsTaskEditor = true
                }
            } else {
                ForEach(progress, id: \.task.id) { item in
                    activeCard(item)
                }
            }
            if !completed.isEmpty {
                Text("maintenance.completed")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestTextSecondary)
                    .padding(.top, Spacing.tight)
                ForEach(completed) { task in
                    completedCard(task)
                }
            }
        }
    }

    private var archiveSection: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            header("maintenance.archive.section") {
                editingVisit = nil
                archiveSeed = MaintenanceArchiveDraft(serviceDate: todayISO, odometer: prefilledOdometer)
                showsArchiveEditor = true
            }
            Text("maintenance.archive.hint")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            historyFilters
            HStack {
                Spacer()
                Button("maintenance.export.pdf") { exportHistory() }
                    .buttonStyle(.softSecondary)
                    .disabled(filteredVisits.isEmpty)
            }
            if isReadingReceipt {
                ProgressView()
                Text("maintenance.ocr")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            if filteredVisits.isEmpty {
                empty("maintenance.empty.archive", action: "maintenance.empty.addVisit") {
                    editingVisit = nil
                    archiveSeed = MaintenanceArchiveDraft(serviceDate: todayISO, odometer: prefilledOdometer)
                    showsArchiveEditor = true
                }
            } else {
                ForEach(filteredVisits, id: \.ids) { visit in
                    visitCard(visit)
                }
            }
        }
    }

    private func header(_ title: LocalizedStringKey, add: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
                .font(.appTitle)
                .foregroundStyle(Color.forestText)
            Spacer()
            Button(action: add) {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.forestPrimary)
            }
            .accessibilityLabel(title)
        }
    }

    private var historyFilters: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            SoftTextField(title: "maintenance.search", text: $historyText, placeholder: "maintenance.search.hint")
            HStack {
                Menu {
                    Button("maintenance.filter.allYears") { historyYear = nil }
                    ForEach(MaintenanceHistory.years(in: visits), id: \.self) { year in
                        Button(String(year)) { historyYear = year }
                    }
                } label: {
                    Text(historyYear.map(String.init) ?? String(localized: "maintenance.filter.year"))
                        .font(.appCaption)
                }
                Menu {
                    Button("maintenance.filter.allCategories") { historyCategory = nil }
                    ForEach(MaintenanceHistory.categories) { category in
                        Button(categoryTitle(category.id)) { historyCategory = category.id }
                    }
                } label: {
                    Text(historyCategory.map(categoryTitle) ?? String(localized: "maintenance.filter.category"))
                        .font(.appCaption)
                }
            }
        }
    }

    private func exportHistory() {
        let data = MaintenanceHistoryPDF.data(
            visits: filteredVisits,
            title: String(localized: "maintenance.export.title")
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("maintenance-history.pdf")
        do {
            try data.write(to: url, options: .atomic)
            sharePDF = ExportedBackup(url: url)
        } catch {
            photoError = true
        }
    }

    private func empty(
        _ message: LocalizedStringKey,
        action: LocalizedStringKey,
        add: @escaping () -> Void
    ) -> some View {
        SoftCard {
            Text(message)
                .font(.appBody)
                .foregroundStyle(Color.forestTextSecondary)
            Button(action, action: add)
                .buttonStyle(.softSecondary)
        }
    }

    private func activeCard(_ item: MaintenanceProgress) -> some View {
        let urgency = MaintenanceStatus.urgency(for: item)
        let accent = urgencyColor(urgency)
        return SoftCard {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "wrench.and.screwdriver")
                    .foregroundStyle(accent)
                Text(item.task.title)
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                Spacer()
                if urgency == .due {
                    Text("maintenance.due")
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.forestError)
                } else if urgency == .soon {
                    Text("maintenance.soon")
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.forestWarning)
                }
            }
            Text(serviceDate(item.task.startDate, calendar: week.calendar))
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            if item.task.reminderType != .miles, let due = item.task.dueDate {
                Text(dueDateLine(due, calendar: week.calendar))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            switch item.task.reminderType {
            case .miles:
                milesBody(item, urgency: urgency)
            case .date:
                dateBody(item)
            case .milesOrDate:
                milesBody(item, urgency: urgency)
                dateBody(item)
            }
            HStack {
                Button("maintenance.mark.done") {
                    doneRequest = MaintenanceDoneRequest(
                        task: item.task,
                        suggestedMiles: item.estimatedOdometer ?? item.task.odometerAtStart
                    )
                }
                .buttonStyle(.softSecondary)
                Spacer()
                editButton { beginEdit(item.task) }
                deleteButton(.task) { try? appState.financeRepository().delete(item.task) }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                .strokeBorder(urgency == .onTrack ? Color.clear : accent, lineWidth: 1.5)
        )
    }

    @ViewBuilder
    private func milesBody(_ item: MaintenanceProgress, urgency: MaintenanceUrgency) -> some View {
        let system = appState.settings.measurementSystem
        let driven = USMoneyFormat.number(MeasurementUnits.displayDistance(item.milesDrivenSinceStart, system: system))
        let distance = MeasurementUnits.displayDistance(max(0, item.milesRemaining ?? 0), system: system)
        let remaining = USMoneyFormat.number(distance)
        Text(
            UnitCopy.maintenanceProgress(
                driven: driven,
                loads: item.loadsCounted,
                remaining: remaining,
                system: system
            )
        )
            .font(.appBody)
            .foregroundStyle(urgency == .due ? Color.forestError : Color.forestText)
        if urgency == .due {
            Text("maintenance.urgent.message")
                .font(.appCallout)
                .foregroundStyle(Color.forestError)
        }
        Text(odometerLine(item, system: appState.settings.measurementSystem))
            .font(.appCaption)
            .foregroundStyle(Color.forestTextSecondary)
        ProgressView(value: min(1, max(0, item.progressFraction)))
            .tint(urgencyColor(urgency))
    }

    @ViewBuilder
    private func dateBody(_ item: MaintenanceProgress) -> some View {
        let urgency = MaintenanceStatus.urgency(for: item)
        Text(dateStatus(item))
            .font(.appBody)
            .foregroundStyle(urgencyColor(urgency))
        if urgency == .due {
            Text("maintenance.urgent.message")
                .font(.appCallout)
                .foregroundStyle(Color.forestError)
        }
    }

    private var summaryCard: some View {
        SoftCard {
            Text("maintenance.summary.title")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            summaryRow(
                "maintenance.summary.year",
                amount: spend.yearTotal,
                miles: spend.yearMiles,
                perMile: spend.yearPerMile
            )
            summaryRow(
                "maintenance.summary.month",
                amount: spend.monthTotal,
                miles: spend.monthMiles,
                perMile: spend.monthPerMile
            )
        }
    }

    private func summaryRow(_ title: LocalizedStringKey, amount: Double, miles: Double, perMile: Double?) -> some View {
        let system = appState.settings.measurementSystem
        let rate = perMile.map { USMoneyFormat.currency($0, fractionDigits: 2) } ?? "—"
        let distance = USMoneyFormat.number(MeasurementUnits.displayDistance(miles, system: system))
        let money = USMoneyFormat.currency(amount, fractionDigits: 2)
        return VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Text(summaryLine(money: money, miles: distance, perMile: rate, system: system))
                .font(.appBody)
                .foregroundStyle(Color.forestText)
        }
    }

    private var truckOdometerCard: some View {
        SoftCard {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("maintenance.odometer.truck")
                        .font(.appHeadline)
                        .foregroundStyle(Color.forestText)
                    Text(truckReadingLine)
                        .font(.appBody)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                Spacer()
                Button("maintenance.odometer.calibrate") { showsCalibration = true }
                    .buttonStyle(.softSecondary)
            }
        }
    }

    private var truckReadingLine: String {
        guard let truckOdometer else { return String(localized: "maintenance.odometer.unset") }
        let system = appState.settings.measurementSystem
        let reading = USMoneyFormat.number(MeasurementUnits.displayDistance(truckOdometer.reading, system: system))
        let day = MaintenanceDates.localized(
            millis: truckOdometer.calibratedAt,
            locale: AppLocale.locale,
            calendar: week.calendar
        )
        return String(localized: "maintenance.odometer.reading \(reading) \(day)")
    }

    private var prefilledOdometer: String {
        guard let reading = truckOdometer?.reading else { return "" }
        let shown = MeasurementUnits.displayDistance(reading, system: appState.settings.measurementSystem)
        return UnitEntry.fieldText(shown)
    }

    private func urgencyColor(_ urgency: MaintenanceUrgency) -> Color {
        switch urgency {
        case .onTrack: return Color.forestPrimary
        case .soon: return Color.forestWarning
        case .due: return Color.forestError
        }
    }

    private func completedCard(_ task: MaintenanceTask) -> some View {
        SoftCard {
            HStack {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.forestPrimary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                        .font(.appBody)
                        .foregroundStyle(Color.forestText)
                    Text(completedDate(task, calendar: week.calendar))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                Spacer()
                editButton { beginEdit(task) }
                deleteButton(.task) { try? appState.financeRepository().delete(task) }
            }
        }
    }

    private func visitCard(_ visit: MaintenanceVisit) -> some View {
        let store = MediaStore(scope: appState.persistence.scope)
        let path = visit.photoPath
        return SoftCard {
            HStack(alignment: .top, spacing: Spacing.tight) {
                if let path, let image = store.receiptImage(relativePath: path) {
                    Button {
                        viewingReceipt = ReceiptPath(path: path)
                    } label: {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .accessibilityLabel("maintenance.receipt.photo")
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(visitTitle(visit))
                            .font(.appCallout)
                            .foregroundStyle(Color.forestText)
                        if path != nil {
                            Text("maintenance.hasReceipt")
                                .font(.appCaption)
                                .foregroundStyle(Color.forestPrimary)
                        }
                    }
                    Text(localizedDay(visit.serviceDate, calendar: week.calendar))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                    if let miles = visit.odometer {
                        Text(odometerReading(miles))
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    if let notes = visit.notes, !notes.isEmpty {
                        Text(notes)
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    if visit.lines.count > 1 || !visit.shopName.isEmpty {
                        ForEach(visit.lines) { line in
                            HStack {
                                Text(
                                    line.description.isEmpty
                                        ? String(localized: "maintenance.line.name")
                                        : line.description
                                )
                                    .font(.appCaption)
                                    .foregroundStyle(Color.forestTextSecondary)
                                Spacer()
                                Text(USMoneyFormat.currency(line.amount.dollars, fractionDigits: 2))
                                    .font(.appCaption)
                                    .foregroundStyle(Color.forestTextSecondary)
                            }
                        }
                    }
                    Text(linesTotal(visit.total))
                        .font(.appHeadline)
                        .foregroundStyle(Color.forestError)
                }
                Spacer(minLength: 0)
                editButton { beginEdit(visit) }
                deleteButton(.visit) {
                    try? appState.financeRepository().deleteVisit(
                        ids: visit.ids,
                        store: MediaStore(scope: appState.persistence.scope)
                    )
                }
            }
        }
    }

    private func editButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "pencil")
                .foregroundStyle(Color.forestPrimary)
        }
        .accessibilityLabel("maintenance.action.edit")
    }

    private func beginEdit(_ task: MaintenanceTask) {
        editingTask = task
        showsTaskEditor = true
    }

    private func beginEdit(_ visit: MaintenanceVisit) {
        editingVisit = visit
        archiveSeed = MaintenanceArchiveDraft.fromVisit(visit)
        showsArchiveEditor = true
    }

    /// Nothing is deleted until the driver confirms (Android audit A5).
    private func deleteButton(_ kind: MaintenanceDeletion.Kind, _ action: @escaping () -> Void) -> some View {
        Button(role: .destructive) {
            pendingDeletion = MaintenanceDeletion(kind: kind, perform: action)
        } label: {
            Image(systemName: "trash")
                .foregroundStyle(Color.forestError)
        }
        .accessibilityLabel("action.delete")
    }

    private var rawEstimates: [Double] {
        appState.catalog.maintenance
            .filter { !$0.isCompleted && $0.reminderType == .miles }
            .map { task in
                MaintenanceMileage.progress(
                    task: task,
                    loads: mileageLoads,
                    today: maintenanceDay,
                    week: week
                ).estimatedOdometer ?? 0
            }
    }

    private var todayISO: String {
        MaintenanceMileage.isoDay(Date(), calendar: week.calendar)
    }

    private func visitTitle(_ visit: MaintenanceVisit) -> String {
        if !visit.shopName.isEmpty { return visit.shopName }
        return visit.lines.first?.description ?? ""
    }

    private func openVisitAfterDone() {
        guard let seed = visitAfterDone else { return }
        visitAfterDone = nil
        editingVisit = nil
        archiveSeed = seed
        showsArchiveEditor = true
    }

    private func openSharedOrPendingReceipt() {
        if let image = appState.pendingMaintenanceImage {
            didRestorePending = true
            appState.pendingMaintenanceImage = nil
            guard let data = image.jpegData(compressionQuality: 0.85) else {
                photoError = true
                return
            }
            isReadingReceipt = true
            let ingest = MaintenanceReceiptIngest(appState: appState)
            Task {
                if let result = await ingest.ingest(
                    data: data,
                    replacing: nil,
                    editingVisit: nil,
                    todayISO: todayISO
                ) {
                    editingVisit = nil
                    archiveSeed = result.draft
                    if result.ocrFailed { photoError = true }
                    showsArchiveEditor = true
                } else {
                    photoError = true
                }
                isReadingReceipt = false
            }
            return
        }
        Task { await restorePendingReceipt() }
    }

    private func restorePendingReceipt() async {
        guard !didRestorePending else { return }
        didRestorePending = true
        guard let pending = PendingReceiptStore.load() else { return }
        let store = MediaStore(scope: appState.persistence.scope)
        if appState.catalog.maintenanceArchive.contains(where: { $0.photoPath == pending.path }) {
            PendingReceiptStore.clear()
            return
        }
        guard let file = store.receiptFile(relativePath: pending.path),
              let data = try? Data(contentsOf: file),
              let jpeg = ReceiptImagePrep.jpegData(from: data),
              let image = UIImage(data: jpeg)
        else {
            PendingReceiptStore.clear()
            return
        }
        try? jpeg.write(to: file, options: .atomic)
        if let created = pending.createdAt {
            editingVisit = visits.first { $0.createdAt == created && Set($0.ids) == Set(pending.visitIDs) }
        }
        isReadingReceipt = true
        let recognition = await OCRService.recognizeText(in: image)
        if recognition == nil { photoError = true }
        let parsed = ServiceReceiptParser.parse(recognition?.text ?? "", defaultDate: todayISO)
        archiveSeed = MaintenanceReceiptIngest.draft(from: parsed, path: pending.path, text: recognition?.text)
        isReadingReceipt = false
        showsArchiveEditor = true
    }

    private func discardUnsavedPhoto(_ path: String?) {
        guard let path, !path.isEmpty, path != editingVisit?.photoPath else { return }
        let used = appState.catalog.maintenanceArchive.contains { $0.photoPath == path }
        if !used {
            MediaStore(scope: appState.persistence.scope).deleteReceipt(relativePath: path)
        }
        if PendingReceiptStore.load()?.path == path {
            PendingReceiptStore.clear()
        }
    }

}

protocol ReceiptTextRecognizing {
    func recognize(in image: UIImage) async -> String?
}

struct LiveReceiptRecognizer: ReceiptTextRecognizing {
    func recognize(in image: UIImage) async -> String? {
        await OCRService.recognizeText(in: image)?.text
    }
}

/// Copies a receipt into app storage at a display size and reads it.
@MainActor
struct MaintenanceReceiptIngest {
    var appState: AppState
    var recognizer: any ReceiptTextRecognizing = LiveReceiptRecognizer()

    struct Result {
        var draft: MaintenanceArchiveDraft
        var ocrFailed: Bool
    }

    func ingest(
        data: Data,
        replacing: String?,
        editingVisit: MaintenanceVisit?,
        todayISO: String
    ) async -> Result? {
        let store = MediaStore(scope: appState.persistence.scope)
        guard let jpeg = ReceiptImagePrep.jpegData(from: data) else { return nil }
        let name = "receipt_\(Int64(Date().timeIntervalSince1970 * 1000)).jpg"
        guard let path = try? store.writeReceipt(data: jpeg, fileName: name) else { return nil }
        if let replacing, replacing != path {
            discard(replacing, keeping: editingVisit?.photoPath, store: store)
        }
        PendingReceiptStore.save(PendingMaintenanceReceipt(
            path: path,
            visitIDs: editingVisit?.ids ?? [],
            createdAt: editingVisit?.createdAt
        ))
        guard let image = UIImage(data: jpeg) else {
            let empty = ServiceReceiptParser.parse("", defaultDate: todayISO)
            return Result(draft: Self.draft(from: empty, path: path, text: nil), ocrFailed: true)
        }
        let text = await recognizer.recognize(in: image)
        let parsed = ServiceReceiptParser.parse(text ?? "", defaultDate: todayISO)
        return Result(
            draft: Self.draft(from: parsed, path: path, text: text),
            ocrFailed: text == nil
        )
    }

    static func draft(from parsed: ServiceReceiptParse, path: String, text: String?) -> MaintenanceArchiveDraft {
        MaintenanceArchiveDraft(
            serviceName: parsed.serviceName ?? "",
            serviceDate: parsed.date ?? "",
            lines: lines(parsed),
            photoPath: path,
            ocrText: text
        )
    }

    private static func lines(_ parsed: ServiceReceiptParse) -> [MaintenanceArchiveLineDraft] {
        if !parsed.lineItems.isEmpty {
            var rows = parsed.lineItems.map {
                MaintenanceArchiveLineDraft(
                    description: $0.description,
                    amount: MaintenanceArchiveDraft.formatAmount($0.amount)
                )
            }
            if let fees = MaintenanceSpend.uncountedFees(items: parsed.lineItems, total: parsed.amount) {
                rows.append(MaintenanceArchiveLineDraft(
                    description: String(localized: "maintenance.taxLine"),
                    amount: MaintenanceArchiveDraft.formatAmount(fees)
                ))
            }
            return rows
        }
        return [
            MaintenanceArchiveLineDraft(
                description: parsed.descriptionHint ?? "",
                amount: MaintenanceArchiveDraft.formatAmount(parsed.amount ?? 0)
            ),
        ]
    }

    private func discard(_ path: String, keeping savedPath: String?, store: MediaStore) {
        guard path != savedPath else { return }
        let used = appState.catalog.maintenanceArchive.contains { $0.photoPath == path }
        if !used { store.deleteReceipt(relativePath: path) }
        if PendingReceiptStore.load()?.path == path { PendingReceiptStore.clear() }
    }
}

struct ReceiptPath: Identifiable {
    var path: String
    var id: String { path }
}

func categoryTitle(_ id: String) -> String {
    switch id {
    case "oil": return String(localized: "maintenance.category.oil")
    case "pm": return String(localized: "maintenance.category.pm")
    case "tires": return String(localized: "maintenance.category.tires")
    case "airDryer": return String(localized: "maintenance.category.airDryer")
    case "dot": return String(localized: "maintenance.category.dot")
    case "dpf": return String(localized: "maintenance.category.dpf")
    default: return id
    }
}

private func serviceDate(_ iso: String, calendar: Calendar) -> String {
    String(localized: "maintenance.serviceDate \(localizedDay(iso, calendar: calendar))")
}

private func dueDateLine(_ iso: String, calendar: Calendar) -> String {
    String(localized: "maintenance.targetDate \(localizedDay(iso, calendar: calendar))")
}

private func localizedDay(_ iso: String, calendar: Calendar) -> String {
    MaintenanceDates.localized(iso, locale: AppLocale.locale, calendar: calendar)
}

private func completedDate(_ task: MaintenanceTask, calendar: Calendar) -> String {
    let day: String
    if let millis = task.completedAt {
        day = MaintenanceDates.localized(millis: millis, locale: AppLocale.locale, calendar: calendar)
    } else {
        day = localizedDay(task.startDate, calendar: calendar)
    }
    return String(localized: "maintenance.completedOn \(day)")
}

private func odometerReading(_ miles: Double) -> String {
    let shown = USMoneyFormat.number(miles)
    return String(localized: "maintenance.visit.odometer \(shown)")
}

private func summaryLine(money: String, miles: String, perMile: String, system: MeasurementSystem) -> String {
    switch system {
    case .miles:
        return String(localized: "maintenance.summary.line \(money) \(miles) \(perMile)")
    case .kilometers:
        return String(localized: "maintenance.summary.line.km \(money) \(miles) \(perMile)")
    }
}

private enum MaintenancePage: Hashable {
    case reminders
    case history
}

private func odometerLine(_ item: MaintenanceProgress, system: MeasurementSystem) -> String {
    let estimated = USMoneyFormat.number(MeasurementUnits.displayDistance(item.estimatedOdometer ?? 0, system: system))
    let target = USMoneyFormat.number(MeasurementUnits.displayDistance(item.targetOdometer ?? 0, system: system))
    return UnitCopy.maintenanceOdometerEstimate(current: estimated, target: target, system: system)
}

private func dateStatus(_ item: MaintenanceProgress) -> String {
    guard let days = item.daysRemaining else { return item.task.dueDate ?? "" }
    if days < 0 { return String(localized: "maintenance.overdue \(-days)") }
    if days == 0 { return String(localized: "maintenance.due.today") }
    return String(localized: "maintenance.days.left \(days)")
}

/// A delete waiting for the driver's yes.
private struct MaintenanceDeletion {
    enum Kind { case task, visit }
    let kind: Kind
    let perform: () -> Void
}

func linesTotal(_ amount: Double) -> String {
    String(localized: "maintenance.lines.total \(USMoneyFormat.number(amount, fractionDigits: 2))")
}

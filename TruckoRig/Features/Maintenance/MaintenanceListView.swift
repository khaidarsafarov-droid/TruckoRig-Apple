import SwiftUI
import UIKit

/// ТО: summary, reminders and the history of shop visits.
///
/// "Done" opens a short form that files a visit and restarts the reminder from the entered
/// odometer. Delete lives in each card's ⋯ menu. A visit opens into a full detail view.
struct MaintenanceListView: View {
    /// Presented over the tabs from a ТО alert: shows a close button.
    var showsClose = false

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var taskEditor: TaskEditorRequest?
    @State private var archiveEditor: ArchiveEditorRequest?
    @State private var doneRequest: DoneRequest?
    @State private var detail: VisitSelection?
    @State private var showsOdometer = false
    @State private var filter: MaintenanceHistoryFilter = .all
    @State private var pendingDeletion: MaintenanceDeletion?
    @State private var snoozeRevision = 0
    @State private var saveFailed = false

    private var week: TruckingWeek { appState.settings.truckingWeek }
    private var format: MaintenanceFormat {
        MaintenanceFormat(system: appState.settings.measurementSystem, calendar: week.calendar)
    }

    private var progress: [MaintenanceProgress] {
        let loads = MaintenanceMileage.loads(appState)
        let calibration = appState.settings.odometerCalibration
        return appState.catalog.maintenance
            .filter { !$0.isCompleted }
            .map {
                MaintenanceMileage.progress(task: $0, loads: loads, today: Date(), week: week, calibration: calibration)
            }
            .sorted { MaintenanceStatus.urgency($0) < MaintenanceStatus.urgency($1) }
    }

    private var visits: [MaintenanceVisit] {
        MaintenanceVisits.group(appState.catalog.maintenanceArchive)
    }

    private var estimatedOdometer: Int64? {
        MaintenanceOdometer.estimate(
            calibration: appState.settings.odometerCalibration,
            tasks: appState.catalog.maintenance,
            entries: appState.catalog.maintenanceArchive,
            loads: MaintenanceMileage.loads(appState),
            now: Date(),
            calendar: week.calendar
        )
    }

    var body: some View {
        let items = progress
        let allVisits = visits
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.section) {
                summarySection(items, visits: allVisits)
                Group {
                    if horizontalSizeClass == .regular {
                        HStack(alignment: .top, spacing: Spacing.standard) {
                            reminderSection(items)
                                .frame(maxWidth: .infinity, alignment: .top)
                            historySection(allVisits)
                                .frame(maxWidth: .infinity, alignment: .top)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: Spacing.section) {
                            reminderSection(items)
                            historySection(allVisits)
                        }
                    }
                }
            }
            .padding(Spacing.standard)
        }
        .forestBackground()
        .navigationTitle("screen.maintenance")
        .toolbar { toolbarContent }
        .onAppear(perform: openPendingDone)
        .onChange(of: appState.pendingMaintenanceDoneTaskID) { _, _ in openPendingDone() }
        .sheet(item: $taskEditor) { request in
            MaintenanceTaskEditor(draft: request.draft, editing: request.editing) { task in
                try appState.financeRepository().addTask(task)
            }
        }
        .sheet(item: $archiveEditor) { request in
            MaintenanceArchiveEditor(
                draft: request.draft,
                isEditing: request.replacingIDs != nil
            ) { entries, photos in
                let repository = appState.financeRepository()
                if let ids = request.replacingIDs {
                    try repository.updateVisit(ids: ids, with: entries)
                } else {
                    let store = MediaStore(scope: appState.persistence.scope)
                    try repository.addVisit(entries, photos: photos, store: store)
                }
            }
        }
        .sheet(item: $doneRequest) { request in
            MaintenanceDoneSheet(task: request.task, estimate: request.estimate) { outcome, photos in
                try appState.financeRepository().logService(
                    entries: outcome.entries,
                    task: outcome.task,
                    photos: photos,
                    store: MediaStore(scope: appState.persistence.scope)
                )
                MaintenanceSnoozeStore.clear(request.task.id)
            }
        }
        .sheet(isPresented: $showsOdometer) {
            MaintenanceOdometerSheet(estimate: estimatedOdometer) { calibration in
                appState.settings.odometerCalibration = calibration
                appState.scheduleReminders()
            }
        }
        .fullScreenCover(item: $detail) { selection in
            MaintenanceVisitDetailView(createdAt: selection.createdAt)
        }
        .alert("maintenance.error.save", isPresented: $saveFailed) {
            Button("action.ok") {}
        }
        .alert(
            deletionTitle,
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            presenting: pendingDeletion
        ) { deletion in
            Button("action.delete", role: .destructive) {
                deletion.perform()
                pendingDeletion = nil
            }
            Button("action.cancel", role: .cancel) { pendingDeletion = nil }
        } message: { deletion in
            Text(deletionMessage(deletion))
        }
    }

    private var deletionTitle: LocalizedStringKey {
        pendingDeletion?.kind == .visit ? "maintenance.delete.visit.title" : "maintenance.delete.task.title"
    }

    private func deletionMessage(_ deletion: MaintenanceDeletion) -> LocalizedStringKey {
        deletion.kind == .visit ? "maintenance.delete.visit.message" : "maintenance.delete.task.message"
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if showsClose {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.done") { dismiss() }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button { taskEditor = .new(todayISO) } label: {
                    Label("maintenance.add.task", systemImage: "bell.badge")
                }
                Button { archiveEditor = newVisitRequest } label: {
                    Label("maintenance.add.archive", systemImage: "wrench.and.screwdriver")
                }
                Button { showsOdometer = true } label: {
                    Label("maintenance.odometer.update", systemImage: "gauge.with.dots.needle.33percent")
                }
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.forestPrimary)
            }
            .accessibilityLabel("maintenance.add")
        }
    }

    // MARK: - Summary

    private func summarySection(_ items: [MaintenanceProgress], visits: [MaintenanceVisit]) -> some View {
        let year = week.calendar.component(.year, from: Date())
        let spend = MaintenanceSummary.spend(in: year, visits: visits)
        return VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(alignment: .top, spacing: Spacing.tight) {
                nextDueCard(MaintenanceStatus.mostUrgent(items))
                spendCard(spend)
            }
            odometerCard
        }
    }

    private func nextDueCard(_ item: MaintenanceProgress?) -> some View {
        SoftCard(padding: 12) {
            Text("maintenance.summary.next")
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestTextSecondary)
            if let item {
                let state = MaintenanceStatus.state(item)
                Text(item.task.title)
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
                    .lineLimit(2)
                Text(format.statusLine(item))
                    .font(.appCaption)
                    .foregroundStyle(state == .overdue ? Color.forestError : Color.forestTextSecondary)
                    .lineLimit(2)
                ProgressView(value: min(1, max(0, item.progressFraction)))
                    .tint(state.accent)
            } else {
                Text("maintenance.summary.none")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private func spendCard(_ spend: MaintenanceSummary.Spend) -> some View {
        SoftCard(padding: 12) {
            Text("maintenance.summary.spend")
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestTextSecondary)
            Text(format.money(spend.total))
                .font(.appNumber)
                .foregroundStyle(Color.forestPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(String(localized: "maintenance.summary.visits \(spend.visits)"))
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private var odometerCard: some View {
        SoftCard(padding: 12) {
            HStack(spacing: Spacing.tight) {
                Image(systemName: "gauge.with.dots.needle.33percent")
                    .foregroundStyle(Color.forestPrimary)
                VStack(alignment: .leading, spacing: 2) {
                    if let estimate = estimatedOdometer {
                        Text(String(localized: "maintenance.odometer.now \(format.distance(Double(estimate)))"))
                            .font(.appBodyMedium)
                            .foregroundStyle(Color.forestText)
                    } else {
                        Text("maintenance.odometer.unknown")
                            .font(.appBodyMedium)
                            .foregroundStyle(Color.forestText)
                    }
                    Text("maintenance.odometer.hint")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                Spacer(minLength: 0)
                Button("maintenance.odometer.update.short") { showsOdometer = true }
                    .font(.appCaptionMedium)
                    .buttonStyle(.softSecondary)
                    .fixedSize()
            }
        }
    }

    // MARK: - Reminders

    private func reminderSection(_ items: [MaintenanceProgress]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            header("maintenance.active") { taskEditor = .new(todayISO) }
            if appState.maintenanceAlertsDenied && !items.isEmpty {
                MaintenanceNotificationDeniedCard()
            }
            if items.isEmpty {
                SoftCard {
                    Text("maintenance.empty.tasks")
                        .font(.appBody)
                        .foregroundStyle(Color.forestTextSecondary)
                    presetChips
                }
            } else {
                ForEach(items, id: \.task.id) { item in
                    reminderCard(item)
                }
            }
        }
    }

    private var presetChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.tight) {
                ForEach(MaintenancePreset.all) { preset in
                    MaintenanceChip(title: preset.titleKey, systemImage: "plus") {
                        taskEditor = .preset(preset, today: todayISO, odometer: estimatedOdometer, format: format)
                    }
                }
            }
        }
    }

    private func reminderCard(_ item: MaintenanceProgress) -> some View {
        let state = MaintenanceStatus.state(item)
        let snoozedUntil = snoozeDate(item.task.id)
        return SoftCard {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.tight) {
                Image(systemName: "wrench.and.screwdriver")
                    .foregroundStyle(state == .normal ? Color.forestPrimary : state.accent)
                Text(item.task.title)
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                Spacer(minLength: 0)
                stateBadge(state)
                reminderMenu(item.task)
            }
            Text(lastServiceLine(item.task))
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Text(format.statusLine(item))
                .font(.appBodyMedium)
                .foregroundStyle(state == .overdue ? Color.forestError : Color.forestText)
            if MaintenanceMileage.hasMilesPart(item.task) {
                Text(milesDetail(item))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            if let due = item.task.dueDate {
                Text(String(localized: "maintenance.due.on \(format.date(due))"))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            if let repeatLine = format.repeatLine(item.task) {
                Text(repeatLine)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            ProgressView(value: min(1, max(0, item.progressFraction)))
                .tint(state.accent)
            if let snoozedUntil {
                let day = snoozedUntil.formatted(date: .abbreviated, time: .omitted)
                Label(String(localized: "maintenance.snoozed.until \(day)"), systemImage: "moon.zzz")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            Button {
                FeedbackManager.play(.navSelect)
                doneRequest = DoneRequest(task: item.task, estimate: estimatedOdometer ?? estimateOf(item))
            } label: {
                Label("maintenance.mark.done", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.softPrimary)
        }
        .overlay(
            RoundedRectangle(cornerRadius: Spacing.cardRadius)
                .stroke(state == .normal ? Color.clear : state.accent.opacity(0.7), lineWidth: 1.5)
        )
        .id("\(item.task.id)-\(snoozeRevision)")
    }

    @ViewBuilder
    private func stateBadge(_ state: MaintenanceDueState) -> some View {
        switch state {
        case .normal:
            EmptyView()
        case .dueSoon:
            badge("maintenance.state.soon", color: Color.forestPrimary)
        case .overdue:
            badge("maintenance.state.overdue", color: Color.forestError)
        }
    }

    private func badge(_ key: LocalizedStringKey, color: Color) -> some View {
        Text(key)
            .font(.appCaptionMedium)
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
    }

    private func reminderMenu(_ task: MaintenanceTask) -> some View {
        Menu {
            Button { taskEditor = .edit(task) } label: {
                Label("action.edit", systemImage: "pencil")
            }
            Button { snooze(task) } label: {
                Label("maintenance.snooze.week", systemImage: "moon.zzz")
            }
            Button(role: .destructive) {
                pendingDeletion = MaintenanceDeletion(kind: .task) {
                    MaintenanceSnoozeStore.clear(task.id)
                    if (try? appState.financeRepository().delete(task)) == nil { saveFailed = true }
                }
            } label: {
                Label("action.delete", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.forestTextSecondary)
                .minimumHitTarget()
        }
        .accessibilityLabel("action.more")
    }

    private func lastServiceLine(_ task: MaintenanceTask) -> String {
        let day = format.date(task.startDate)
        if let odometer = task.odometerAtStart, odometer > 0 {
            let reading = format.distance(odometer)
            return String(localized: "maintenance.last.service.odometer \(day) \(reading)")
        }
        return String(localized: "maintenance.last.service \(day)")
    }

    private func milesDetail(_ item: MaintenanceProgress) -> String {
        let estimate = format.distance(item.estimatedOdometer ?? 0)
        let target = format.distance(item.targetOdometer ?? 0)
        return String(localized: "maintenance.odometer.target \(estimate) \(target)")
    }

    private func estimateOf(_ item: MaintenanceProgress) -> Int64? {
        guard MaintenanceMileage.hasMilesPart(item.task), let estimate = item.estimatedOdometer, estimate > 0 else {
            return nil
        }
        return Int64(estimate.rounded(.toNearestOrAwayFromZero))
    }

    private func snoozeDate(_ id: String) -> Date? {
        _ = snoozeRevision
        guard let until = MaintenanceSnoozeStore.all()[id], until > Date() else { return nil }
        return until
    }

    private func snooze(_ task: MaintenanceTask) {
        let until = MaintenanceSnooze.until(now: Date(), calendar: week.calendar)
        MaintenanceReminderCenter.snooze(taskID: task.id, in: appState, until: until)
        snoozeRevision += 1
    }

    private func openPendingDone() {
        guard let id = appState.pendingMaintenanceDoneTaskID else { return }
        appState.pendingMaintenanceDoneTaskID = nil
        guard let task = appState.catalog.maintenance.first(where: { $0.id == id && !$0.isCompleted }) else { return }
        let item = MaintenanceMileage.progress(
            task: task,
            loads: MaintenanceMileage.loads(appState),
            today: Date(),
            week: week,
            calibration: appState.settings.odometerCalibration
        )
        doneRequest = DoneRequest(task: task, estimate: estimatedOdometer ?? estimateOf(item))
    }

    // MARK: - History

    private func historySection(_ all: [MaintenanceVisit]) -> some View {
        let shown = all.filter(filter.matches)
        return VStack(alignment: .leading, spacing: Spacing.tight) {
            header("maintenance.archive.section") {
                archiveEditor = ArchiveEditorRequest(draft: MaintenanceArchiveDraft(serviceDate: todayISO))
            }
            if all.isEmpty {
                SoftCard {
                    Text("maintenance.empty.archive")
                        .font(.appBody)
                        .foregroundStyle(Color.forestTextSecondary)
                    Button {
                        archiveEditor = ArchiveEditorRequest(draft: MaintenanceArchiveDraft(serviceDate: todayISO))
                    } label: {
                        Label("maintenance.add.archive", systemImage: "plus")
                    }
                    .buttonStyle(.softSecondary)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Spacing.tight) {
                        ForEach(MaintenanceHistoryFilter.allCases, id: \.self) { option in
                            MaintenanceChip(title: option.titleKey, selected: filter == option) {
                                filter = option
                            }
                        }
                    }
                }
                if shown.isEmpty {
                    Text("maintenance.filter.empty")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                        .padding(.vertical, Spacing.tight)
                }
                ForEach(shown, id: \.ids) { visit in
                    visitRow(visit)
                }
            }
        }
    }

    private func visitRow(_ visit: MaintenanceVisit) -> some View {
        SoftCard {
            HStack(alignment: .top, spacing: Spacing.tight) {
                Button {
                    detail = VisitSelection(createdAt: visit.createdAt)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: visit.category.systemImage)
                                .foregroundStyle(Color.forestPrimary)
                            Text(visitTitle(visit))
                                .font(.appBodyMedium)
                                .foregroundStyle(Color.forestText)
                                .multilineTextAlignment(.leading)
                            if !visit.photoPaths.isEmpty {
                                receiptBadge
                            }
                        }
                        Text(visitSummaryLine(visit))
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                        ForEach(visit.lines) { line in
                            HStack {
                                Text(line.description.isEmpty ? String(localized: "maintenance.line.name") : line.description)
                                Spacer()
                                Text(format.money(line.amount))
                            }
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                VStack(spacing: Spacing.tight) {
                    visitMenu(visit)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
            }
        }
    }

    private var receiptBadge: some View {
        Label("maintenance.receipt.badge", systemImage: "doc.text.image")
            .font(.appCaptionMedium)
            .foregroundStyle(Color.forestSuccess)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.forestSuccess.opacity(0.15), in: Capsule())
    }

    private func visitMenu(_ visit: MaintenanceVisit) -> some View {
        Menu {
            Button {
                archiveEditor = ArchiveEditorRequest(
                    draft: MaintenanceArchiveDraft(visit: visit),
                    replacingIDs: visit.ids
                )
            } label: {
                Label("action.edit", systemImage: "pencil")
            }
            Button(role: .destructive) {
                pendingDeletion = MaintenanceDeletion(kind: .visit) {
                    let store = MediaStore(scope: appState.persistence.scope)
                    if (try? appState.financeRepository().deleteVisit(ids: visit.ids, store: store)) == nil {
                        saveFailed = true
                    }
                }
            } label: {
                Label("action.delete", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.forestTextSecondary)
                .minimumHitTarget()
        }
        .accessibilityLabel("action.more")
    }

    /// "Dec 11, 2026 · 427,150 mi · $245.00"
    private func visitSummaryLine(_ visit: MaintenanceVisit) -> String {
        var parts = [format.date(visit.serviceDate)]
        if let odometer = visit.odometer { parts.append(format.distance(Double(odometer))) }
        parts.append(format.money(visit.totalCents))
        return parts.joined(separator: " · ")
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
                    .minimumHitTarget()
            }
            .accessibilityLabel(title)
        }
    }

    private var newVisitRequest: ArchiveEditorRequest {
        ArchiveEditorRequest(draft: MaintenanceArchiveDraft(serviceDate: todayISO))
    }

    private var todayISO: String {
        MaintenanceMileage.isoDay(Date(), calendar: week.calendar)
    }
}

func visitTitle(_ visit: MaintenanceVisit) -> String {
    if !visit.shopName.isEmpty { return visit.shopName }
    return visit.lines.first?.description ?? ""
}

/// What the reminder editor opens with.
struct TaskEditorRequest: Identifiable {
    let id = UUID()
    var draft: MaintenanceTaskDraft
    var editing: MaintenanceTask?

    static func new(_ today: String) -> TaskEditorRequest {
        TaskEditorRequest(draft: MaintenanceTaskDraft(startDate: today, dueDate: ""))
    }

    static func edit(_ task: MaintenanceTask) -> TaskEditorRequest {
        TaskEditorRequest(draft: MaintenanceTaskDraft(task: task), editing: task)
    }

    static func preset(
        _ preset: MaintenancePreset,
        today: String,
        odometer: Int64?,
        format: MaintenanceFormat
    ) -> TaskEditorRequest {
        let draft = MaintenanceTaskDraft(
            title: preset.title,
            startDate: today,
            intervalMiles: preset.intervalMiles.map { format.fieldText(Double($0)) } ?? "",
            odometerAtStart: odometer.map { format.fieldText(Double($0)) } ?? "",
            dueDate: "",
            repeatDays: preset.repeatDays.map(String.init) ?? ""
        )
        return TaskEditorRequest(draft: draft)
    }
}

/// What the visit editor opens with. `replacingIDs` is set when a saved visit is edited.
struct ArchiveEditorRequest: Identifiable {
    let id = UUID()
    var draft: MaintenanceArchiveDraft
    var replacingIDs: [String]?
}

private struct DoneRequest: Identifiable {
    let id = UUID()
    var task: MaintenanceTask
    var estimate: Int64?
}

private struct VisitSelection: Identifiable {
    let id = UUID()
    var createdAt: Int64
}

/// A delete waiting for the driver's yes.
struct MaintenanceDeletion {
    enum Kind { case task, visit }
    let kind: Kind
    let perform: () -> Void
}

func linesTotal(_ amount: Double) -> String {
    String(localized: "maintenance.lines.total \(USMoneyFormat.number(amount, fractionDigits: 2))")
}

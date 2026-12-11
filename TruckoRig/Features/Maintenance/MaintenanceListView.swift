import SwiftUI
import UIKit

/// ТО: mileage and date reminders, completed items, and the history of shop visits.
struct MaintenanceListView: View {

    @Environment(AppState.self) private var appState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var showsTaskEditor = false
    @State private var archiveEditor: ArchiveEditorRequest?
    @State private var viewingPhotos: MaintenancePhotoSelection?
    @State private var photoVisitIDs: [String] = []
    @State private var showsPhotoSource = false
    @State private var showsCamera = false
    @State private var showsLibrary = false
    @State private var photoFailed = false
    @State private var pendingDeletion: MaintenanceDeletion?

    private var week: TruckingWeek { appState.settings.truckingWeek }

    private var progress: [MaintenanceProgress] {
        let loads = mileageLoads
        return appState.catalog.maintenance
            .filter { !$0.isCompleted }
            .map { MaintenanceMileage.progress(task: $0, loads: loads, today: Date(), week: week) }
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
            Group {
                if horizontalSizeClass == .regular {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)],
                        alignment: .leading,
                        spacing: 16
                    ) {
                        taskSection
                        archiveSection
                    }
                } else {
                    LazyVStack(alignment: .leading, spacing: Spacing.section) {
                        taskSection
                        archiveSection
                    }
                }
            }
            .padding(Spacing.standard)
        }
        .forestBackground()
        .navigationTitle("screen.maintenance")
        .sheet(isPresented: $showsTaskEditor) {
            MaintenanceTaskEditor { task in
                try appState.financeRepository().addTask(task)
            }
        }
        .sheet(item: $archiveEditor) { request in
            MaintenanceArchiveEditor(draft: request.draft, isEditing: request.replacingIDs != nil) { entries in
                if let ids = request.replacingIDs {
                    try appState.financeRepository().updateVisit(ids: ids, with: entries)
                } else {
                    try appState.financeRepository().addArchive(entries)
                }
            }
        }
        .sheet(item: $viewingPhotos) { selection in
            MaintenancePhotoViewer(
                selection: selection,
                store: MediaStore(scope: appState.persistence.scope)
            ) { ids, path in
                removePhoto(ids: ids, path: path)
            }
        }
        .confirmationDialog("maintenance.photo.add", isPresented: $showsPhotoSource, titleVisibility: .visible) {
            Button("maintenance.camera") { showsCamera = true }
            Button("maintenance.gallery") { showsLibrary = true }
            Button("action.cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showsCamera) {
            MaintenancePhotoCameraSheet { image in
                attach([image])
            }
        }
        .sheet(isPresented: $showsLibrary) {
            MaintenancePhotoLibraryPicker { images in
                attach(images)
            }
        }
        .alert("maintenance.error.save", isPresented: $photoFailed) {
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
            header("maintenance.active") { showsTaskEditor = true }
            if appState.maintenanceAlertsDenied && !progress.isEmpty {
                MaintenanceNotificationDeniedCard()
            }
            if progress.isEmpty {
                hint("maintenance.empty.tasks")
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
                archiveEditor = ArchiveEditorRequest(draft: MaintenanceArchiveDraft(serviceDate: todayISO))
            }
            Text("maintenance.archive.hint")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            if visits.isEmpty {
                hint("maintenance.empty.archive")
            } else {
                ForEach(visits, id: \.ids) { visit in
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

    private func hint(_ key: LocalizedStringKey) -> some View {
        SoftCard {
            Text(key)
                .font(.appBody)
                .foregroundStyle(Color.forestTextSecondary)
        }
    }

    private func activeCard(_ item: MaintenanceProgress) -> some View {
        let urgent = item.isDue && item.task.reminderType == .miles
        return SoftCard {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "wrench.and.screwdriver")
                    .foregroundStyle(urgent ? Color.forestError : Color.forestPrimary)
                Text(item.task.title)
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                Spacer()
                if item.isDue {
                    Text(urgent ? LocalizedStringKey("maintenance.urgent") : LocalizedStringKey("maintenance.due"))
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.forestError)
                }
            }
            Text(serviceDate(item.task.startDate))
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            switch item.task.reminderType {
            case .miles:
                milesBody(item, urgent: urgent)
            case .date:
                dateBody(item)
            }
            HStack {
                Button("maintenance.mark.done") {
                    MaintenanceReminderCenter.complete(item.task, in: appState)
                }
                .buttonStyle(.softSecondary)
                Spacer()
                deleteButton(.task) { try? appState.financeRepository().delete(item.task) }
            }
        }
    }

    @ViewBuilder
    private func milesBody(_ item: MaintenanceProgress, urgent: Bool) -> some View {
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
            .foregroundStyle(urgent ? Color.forestError : Color.forestText)
        if urgent {
            Text("maintenance.urgent.message")
                .font(.appCallout)
                .foregroundStyle(Color.forestError)
        }
        Text(odometerLine(item, system: appState.settings.measurementSystem))
            .font(.appCaption)
            .foregroundStyle(Color.forestTextSecondary)
        ProgressView(value: min(1, max(0, item.progressFraction)))
            .tint(urgent ? Color.forestError : Color.forestPrimary)
    }

    private func dateBody(_ item: MaintenanceProgress) -> some View {
        Text(dateStatus(item))
            .font(.appBody)
            .foregroundStyle(item.isDue ? Color.forestError : Color.forestText)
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
                    Text(task.startDate)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                Spacer()
                deleteButton(.task) { try? appState.financeRepository().delete(task) }
            }
        }
    }

    private func visitCard(_ visit: MaintenanceVisit) -> some View {
        SoftCard {
            HStack(alignment: .top, spacing: Spacing.tight) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(visitTitle(visit))
                        .font(.appCallout)
                        .foregroundStyle(Color.forestText)
                    Text(visit.serviceDate)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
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
                    Text(linesTotal(visit.total))
                        .font(.appHeadline)
                        .foregroundStyle(Color.forestError)
                    photoStrip(visit)
                }
                Spacer(minLength: 0)
                VStack(spacing: Spacing.tight) {
                    Button {
                        archiveEditor = ArchiveEditorRequest(
                            draft: MaintenanceArchiveDraft(visit: visit),
                            replacingIDs: visit.ids
                        )
                    } label: {
                        Image(systemName: "pencil")
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    .accessibilityLabel("maintenance.edit.visit")
                    deleteButton(.visit) {
                        try? appState.financeRepository().deleteVisit(
                            ids: visit.ids,
                            store: MediaStore(scope: appState.persistence.scope)
                        )
                    }
                }
            }
        }
    }

    /// Thumbnails of the visit's photos and the button that adds one more.
    private func photoStrip(_ visit: MaintenanceVisit) -> some View {
        let store = MediaStore(scope: appState.persistence.scope)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.tight) {
                ForEach(Array(visit.photoPaths.enumerated()), id: \.element) { index, path in
                    Button {
                        viewingPhotos = MaintenancePhotoSelection(
                            visitIDs: visit.ids,
                            paths: visit.photoPaths,
                            index: index
                        )
                    } label: {
                        thumbnail(store.receiptThumbnail(relativePath: path))
                    }
                    .accessibilityLabel("maintenance.receipt.photo")
                }
                Button {
                    photoVisitIDs = visit.ids
                    showsPhotoSource = true
                } label: {
                    Image(systemName: "photo.badge.plus")
                        .font(.title3)
                        .foregroundStyle(Color.forestPrimary)
                        .frame(width: 56, height: 56)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.forestPrimary, lineWidth: 1)
                        )
                }
                .accessibilityLabel("maintenance.photo.add")
            }
        }
    }

    @ViewBuilder
    private func thumbnail(_ image: UIImage?) -> some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            Image(systemName: "photo")
                .foregroundStyle(Color.forestTextSecondary)
                .frame(width: 56, height: 56)
        }
    }

    /// Saves each picked or captured image as its own JPEG copy in the app's storage.
    private func attach(_ images: [UIImage]) {
        let ids = photoVisitIDs
        let store = MediaStore(scope: appState.persistence.scope)
        for image in images {
            guard let data = image.jpegData(compressionQuality: 0.85),
                  (try? appState.financeRepository().addVisitPhoto(ids: ids, jpeg: data, store: store)) != nil
            else {
                photoFailed = true
                continue
            }
        }
    }

    private func removePhoto(ids: [String], path: String) {
        let store = MediaStore(scope: appState.persistence.scope)
        if (try? appState.financeRepository().removeVisitPhoto(ids: ids, path: path, store: store)) == nil {
            photoFailed = true
        }
    }

    /// Nothing is deleted until the driver confirms (Android audit A5).
    private func deleteButton(_ kind: MaintenanceDeletion.Kind, _ action: @escaping () -> Void) -> some View {
        Button(role: .destructive) {
            pendingDeletion = MaintenanceDeletion(kind: kind, perform: action)
        } label: {
            Image(systemName: "trash")
                .foregroundStyle(Color.forestTextSecondary)
        }
        .accessibilityLabel("action.delete")
    }

    private var todayISO: String {
        MaintenanceMileage.isoDay(Date(), calendar: week.calendar)
    }

    private func visitTitle(_ visit: MaintenanceVisit) -> String {
        if !visit.shopName.isEmpty { return visit.shopName }
        return visit.lines.first?.description ?? ""
    }
}

/// What the visit editor opens with. `replacingIDs` is set when a saved visit is edited.
private struct ArchiveEditorRequest: Identifiable {
    let id = UUID()
    var draft: MaintenanceArchiveDraft
    var replacingIDs: [String]?
}

private func serviceDate(_ iso: String) -> String {
    String(localized: "maintenance.serviceDate \(iso)")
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

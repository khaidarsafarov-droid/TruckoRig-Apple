import SwiftUI
import UIKit

/// Shown when a ТО reminder exists and notification permission was refused.
struct MaintenanceNotificationDeniedCard: View {
    @AppStorage("truckorig.maintenance.notifyBannerCollapsed") private var collapsed = false

    var body: some View {
        SoftCard {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color.forestWarning)
                Text("maintenance.notify.denied.title")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                Spacer()
                Button {
                    collapsed.toggle()
                } label: {
                    Image(systemName: collapsed ? "chevron.down" : "chevron.up")
                        .foregroundStyle(Color.forestTextSecondary)
                }
                .accessibilityLabel("maintenance.banner.toggle")
            }
            if !collapsed {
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
        .overlay(
            RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                .strokeBorder(Color.forestWarning, lineWidth: 1)
        )
    }
}

/// New or existing mileage or date reminder. Validation matches `MaintenanceTaskDraft`.
struct MaintenanceTaskEditor: View {
    var existing: MaintenanceTask?
    var suggestedOdometer: Double?
    var onSave: (MaintenanceTask) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    @State private var title = ""
    @State private var start = Date()
    @State private var due = Date()
    @State private var reminderType = MaintenanceReminderType.miles
    @State private var interval = ""
    @State private var odometer = ""
    @State private var repeatDays = ""
    @State private var errorKey: String?
    @State private var isSaving = false

    private var system: MeasurementSystem { appState.settings.measurementSystem }

    var body: some View {
        NavigationStack {
            Form {
                SoftTextField(
                    title: "maintenance.field.title",
                    text: $title,
                    placeholder: "maintenance.field.titleHint"
                )
                DatePicker("maintenance.field.date", selection: $start, displayedComponents: .date)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(MaintenancePresets.all) { preset in
                            Button(preset.title(languageCode: presetLanguage)) {
                                apply(preset)
                            }
                            .buttonStyle(.softSecondary)
                        }
                    }
                }
                Picker("maintenance.add.task", selection: $reminderType) {
                    Text(UnitCopy.maintenanceBasis(system))
                        .tag(MaintenanceReminderType.miles)
                    Text("maintenance.byDate").tag(MaintenanceReminderType.date)
                    Text("maintenance.byMilesOrDate").tag(MaintenanceReminderType.milesOrDate)
                }
                .pickerStyle(.segmented)
                if reminderType != .date {
                    SoftTextField(
                        title: UnitCopy.maintenanceInterval(system),
                        text: $interval,
                        keyboard: .decimalPad
                    )
                }
                if reminderType != .miles {
                    DatePicker("maintenance.dueDate", selection: $due, displayedComponents: .date)
                    SoftTextField(
                        title: "maintenance.field.repeat",
                        text: $repeatDays,
                        placeholder: "maintenance.field.repeatHint",
                        keyboard: .numberPad
                    )
                }
                SoftTextField(
                    title: odometerTitle,
                    text: $odometer,
                    keyboard: .decimalPad
                )
                if let errorKey {
                    Text(LocalizedStringKey(errorKey))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                }
            }
            .navigationTitle(existing == nil ? "maintenance.add.task" : "maintenance.edit.task")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: fillExisting)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                        .disabled(isSaving)
                }
            }
        }
    }

    private var odometerTitle: LocalizedStringKey {
        reminderType == .date
            ? "maintenance.odometer.optional"
            : UnitCopy.maintenanceOdometer(system)
    }

    private var presetLanguage: String {
        AppLocale.resolvedCode(for: appState.settings.language)
    }

    private func apply(_ preset: MaintenancePreset) {
        title = preset.title(languageCode: presetLanguage)
        reminderType = preset.reminderType
        if let miles = preset.intervalMiles {
            interval = UnitEntry.fieldText(MeasurementUnits.displayDistance(miles, system: system))
        }
        if let days = preset.repeatIntervalDays {
            repeatDays = String(days)
            let calendar = appState.settings.truckingWeek.calendar
            due = calendar.date(byAdding: .day, value: days, to: start) ?? due
        }
    }

    private func fillExisting() {
        guard let existing else {
            if let suggestedOdometer {
                odometer = UnitEntry.fieldText(
                    MeasurementUnits.displayDistance(suggestedOdometer, system: system)
                )
            }
            return
        }
        let calendar = appState.settings.truckingWeek.calendar
        title = existing.title
        reminderType = existing.reminderType
        start = MaintenanceMileage.parseDay(existing.startDate, calendar: calendar) ?? Date()
        if let dueText = existing.dueDate {
            due = MaintenanceMileage.parseDay(dueText, calendar: calendar) ?? due
        }
        if let miles = existing.intervalMiles {
            interval = UnitEntry.fieldText(MeasurementUnits.displayDistance(miles, system: system))
        }
        if let reading = existing.odometerAtStart {
            odometer = UnitEntry.fieldText(MeasurementUnits.displayDistance(reading, system: system))
        }
        if let days = existing.repeatIntervalDays, days > 0 {
            repeatDays = String(days)
        }
    }

    private func save() {
        if isSaving { return }
        isSaving = true
        let calendar = appState.settings.truckingWeek.calendar
        let draft = MaintenanceTaskDraft(
            title: title,
            startDate: MaintenanceMileage.isoDay(start, calendar: calendar),
            reminderType: reminderType,
            intervalMiles: UnitEntry.storageDistanceText(interval, system: system),
            odometerAtStart: UnitEntry.storageDistanceText(odometer, system: system),
            dueDate: reminderType == .miles ? "" : MaintenanceMileage.isoDay(due, calendar: calendar),
            repeatDays: reminderType == .miles ? "" : repeatDays
        )
        switch draft.validated(nowMillis: Int64(Date().timeIntervalSince1970 * 1000)) {
        case .success(let task):
            do {
                try onSave(task)
                dismiss()
            } catch {
                isSaving = false
                errorKey = "maintenance.error.save"
            }
        case .failure(let failure):
            isSaving = false
            errorKey = failure.catalogKey(system: system)
        }
    }
}

/// Completed service lines, entered by hand or filled from a receipt scan.
struct MaintenanceArchiveEditor: View {
    var existing: MaintenanceVisit?
    @State var draft: MaintenanceArchiveDraft
    var onSave: ([MaintenanceArchiveEntry]) throws -> Void
    var onCancel: (String?) -> Void
    var onPhotoFailed: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    @State private var serviceDate = Date()
    @State private var errorKey: String?
    @State private var isSaving = false
    @State private var isProcessingPhoto = false
    @State private var showsSourcePicker = false
    @State private var showsCamera = false
    @State private var showsLibrary = false

    var body: some View {
        NavigationStack {
            Form {
                if draft.photoPath != nil {
                    Text("maintenance.receipt.review")
                        .font(.appHeadline)
                    Text("maintenance.receipt.hint")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                if isProcessingPhoto {
                    ProgressView()
                    Text("maintenance.ocr")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                Button(scanTitle) { showsSourcePicker = true }
                    .disabled(isProcessingPhoto || isSaving)
                SoftTextField(
                    title: "maintenance.shop",
                    text: $draft.serviceName,
                    placeholder: "maintenance.shop.hint"
                )
                SoftTextField(
                    title: UnitCopy.maintenanceOdometer(system),
                    text: $draft.odometer,
                    keyboard: .decimalPad,
                    errorMessage: odometerError
                )
                DatePicker("maintenance.when", selection: $serviceDate, displayedComponents: .date)
                Picker("maintenance.filter.category", selection: $draft.category) {
                    Text("maintenance.filter.none").tag("")
                    ForEach(MaintenanceHistory.categories) { category in
                        Text(categoryTitle(category.id)).tag(category.id)
                    }
                }
                SoftTextField(
                    title: "maintenance.notes",
                    text: $draft.notes,
                    placeholder: "maintenance.notes.hint"
                )
                ForEach($draft.lines) { $line in
                    lineFields($line)
                }
                Button("maintenance.add.line") {
                    draft.lines.append(MaintenanceArchiveLineDraft())
                }
                Text(linesTotal(draftTotal))
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestError)
                if let errorKey, (
                    errorKey == "maintenance.error.lines"
                        || errorKey == "maintenance.error.save"
                        || errorKey == "maintenance.error.photo"
                ) {
                    Text(LocalizedStringKey(errorKey))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                }
            }
            .navigationTitle(archiveTitle)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                let calendar = appState.settings.truckingWeek.calendar
                serviceDate = MaintenanceMileage.parseDay(draft.serviceDate, calendar: calendar) ?? Date()
                if let miles = existing?.odometer {
                    draft.odometer = UnitEntry.fieldText(
                        MeasurementUnits.displayDistance(miles, system: system)
                    )
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        onCancel(draft.photoPath)
                        dismiss()
                    }
                    .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                        .disabled(isSaving || isProcessingPhoto)
                }
            }
            .confirmationDialog("maintenance.scan.title", isPresented: $showsSourcePicker, titleVisibility: .visible) {
                Button("maintenance.camera") { showsCamera = true }
                Button("maintenance.gallery") { showsLibrary = true }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("maintenance.scan.hint")
            }
            .sheet(isPresented: $showsCamera) {
                ReceiptCameraSheet { data in
                    accept(data)
                }
            }
            .sheet(isPresented: $showsLibrary) {
                ReceiptLibraryPicker { data, _ in
                    accept(data)
                }
            }
        }
    }

    private func accept(_ data: Data) {
        let replacing = draft.photoPath
        let visit = existing
        let calendar = appState.settings.truckingWeek.calendar
        let today = MaintenanceMileage.isoDay(Date(), calendar: calendar)
        let ingest = MaintenanceReceiptIngest(appState: appState)
        isProcessingPhoto = true
        errorKey = nil
        Task {
            if let updated = await ingest.ingest(
                data: data,
                replacing: replacing,
                editingVisit: visit,
                todayISO: today
            ) {
                draft = updated.draft
                serviceDate = MaintenanceMileage.parseDay(updated.draft.serviceDate, calendar: calendar) ?? serviceDate
                if updated.ocrFailed {
                    errorKey = "maintenance.error.photo"
                    onPhotoFailed()
                }
            } else {
                errorKey = "maintenance.error.photo"
                onPhotoFailed()
            }
            isProcessingPhoto = false
        }
    }

    private var system: MeasurementSystem { appState.settings.measurementSystem }

    private var odometerError: String? {
        guard draft.validationError() == .invalidOdometer else { return nil }
        switch system {
        case .miles:
            return String(localized: "maintenance.error.odometer")
        case .kilometers:
            return String(localized: "maintenance.error.odometer.kilometers")
        }
    }

    private func lineFields(_ line: Binding<MaintenanceArchiveLineDraft>) -> some View {
        let failure = draft.failure(for: line.wrappedValue)
        return VStack(alignment: .leading) {
            SoftTextField(
                title: "maintenance.line.name",
                text: line.description,
                errorMessage: failure == .emptyDescription
                    ? String(localized: "maintenance.error.description")
                    : nil
            )
            SoftTextField(
                title: "maintenance.line.price",
                text: line.amount,
                keyboard: .decimalPad,
                errorMessage: failure == .invalidAmount
                    ? String(localized: "maintenance.error.amount")
                    : nil
            )
            if draft.lines.count > 1 {
                Button("action.delete", role: .destructive) {
                    draft.lines.removeAll { $0.id == line.wrappedValue.id }
                }
                .font(.appCaption)
                .foregroundStyle(Color.forestError)
            }
        }
    }

    private var scanTitle: LocalizedStringKey {
        draft.photoPath == nil ? "maintenance.scan" : "maintenance.retake"
    }

    private var archiveTitle: LocalizedStringKey {
        if existing != nil { return "maintenance.edit.visit" }
        return draft.photoPath == nil ? "maintenance.add.archive" : "maintenance.receipt.review"
    }

    private var draftTotal: Double {
        draft.filledLines().compactMap { $0.parsedAmount() }.reduce(0, +)
    }

    private func save() {
        if isSaving || isProcessingPhoto { return }
        isSaving = true
        let calendar = appState.settings.truckingWeek.calendar
        draft.serviceDate = MaintenanceMileage.isoDay(serviceDate, calendar: calendar)
        draft.odometer = UnitEntry.storageDistanceText(draft.odometer, system: system)
        if let failure = draft.validationError() {
            isSaving = false
            errorKey = failure.catalogKey
            return
        }
        let createdAt = existing?.createdAt ?? Int64(Date().timeIntervalSince1970 * 1000)
        let entries = draft.toEntries(createdAt: createdAt)
        do {
            try onSave(entries)
            dismiss()
        } catch {
            isSaving = false
            errorKey = "maintenance.error.save"
        }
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
        case .invalidRepeat: return "maintenance.error.repeat"
        }
    }
}

extension MaintenanceArchiveDraft.Failure {
    var catalogKey: String {
        switch self {
        case .emptyLines: return "maintenance.error.lines"
        case .emptyDescription: return "maintenance.error.description"
        case .invalidAmount: return "maintenance.error.amount"
        case .invalidOdometer: return "maintenance.error.odometer"
        }
    }
}

struct ReceiptViewer: View {
    var relativePath: String
    var store: MediaStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let image = store.receiptImage(relativePath: relativePath) {
                    ReceiptZoom(image: image)
                        .accessibilityLabel("maintenance.receipt.photo")
                } else {
                    Text("maintenance.error.save")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .forestBackground()
            .navigationTitle("maintenance.receipt.photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
        }
    }
}

struct ReceiptCameraSheet: View {
    var onData: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var captureID = 0

    var body: some View {
        NavigationStack {
            ZStack {
                if CameraPreviewController.isCameraAvailable {
                    CameraCaptureController(
                        flash: .off,
                        captureID: captureID,
                        onImage: { _ in },
                        onPhotoData: { data in
                            onData(data)
                            dismiss()
                        },
                        onFailure: {}
                    )
                    .ignoresSafeArea()
                } else {
                    Text("camera.unavailable")
                        .foregroundStyle(Color.forestTextSecondary)
                }
            }
            .forestBackground()
            .navigationTitle("maintenance.camera")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        captureID += 1
                    } label: {
                        Image(systemName: "record.circle")
                    }
                    .disabled(!CameraPreviewController.isCameraAvailable)
                }
            }
        }
    }
}

struct ReceiptLibraryPicker: UIViewControllerRepresentable {
    var onImage: (Data, UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onImage: onImage, dismiss: dismiss)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var onImage: (Data, UIImage) -> Void
        var dismiss: DismissAction

        init(onImage: @escaping (Data, UIImage) -> Void, dismiss: DismissAction) {
            self.onImage = onImage
            self.dismiss = dismiss
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let image = (info[.originalImage] as? UIImage) ?? UIImage()
            let data = (info[.imageURL] as? URL).flatMap { try? Data(contentsOf: $0) }
                ?? image.jpegData(compressionQuality: 0.92)
                ?? Data()
            onImage(data, image)
            dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }
    }
}

/// Confirms the odometer, then either rolls the reminder or also opens a visit.
struct MaintenanceDoneRequest: Identifiable, Equatable {
    var task: MaintenanceTask
    var suggestedMiles: Double?
    var id: String { task.id }
}

struct MaintenanceDoneSheet: View {
    var request: MaintenanceDoneRequest
    var onDone: (Double?) -> Void
    var onLogVisit: (Double?) -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var odometer = ""
    @State private var errorKey: String?

    private var system: MeasurementSystem { appState.settings.measurementSystem }

    var body: some View {
        NavigationStack {
            Form {
                Text("maintenance.done.body")
                    .font(.appBody)
                    .foregroundStyle(Color.forestText)
                SoftTextField(title: odometerTitle, text: $odometer, keyboard: .decimalPad)
                if let errorKey {
                    Text(LocalizedStringKey(errorKey))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                }
                SoftButton(title: "maintenance.done.log") { commit(log: true) }
                SoftButton(title: "maintenance.mark.done", role: .secondary) { commit(log: false) }
            }
            .navigationTitle("maintenance.done.title")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: fill)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
        }
    }

    private var odometerTitle: LocalizedStringKey {
        request.task.reminderType == .date
            ? "maintenance.odometer.optional"
            : UnitCopy.maintenanceOdometer(system)
    }

    private func fill() {
        guard let miles = request.suggestedMiles else { return }
        odometer = UnitEntry.fieldText(MeasurementUnits.displayDistance(miles, system: system))
    }

    private func commit(log: Bool) {
        let trimmed = odometer.trimmingCharacters(in: .whitespacesAndNewlines)
        let miles: Double?
        if trimmed.isEmpty {
            miles = request.task.reminderType == .date ? nil : request.suggestedMiles
        } else if let stored = UnitEntry.commitDistance(
            text: trimmed,
            originalMiles: request.suggestedMiles,
            system: system
        ), stored >= 0 {
            miles = stored
        } else {
            errorKey = UnitCopy.maintenanceOdometerError(system)
            return
        }
        if log {
            onLogVisit(miles)
        } else {
            onDone(miles)
        }
        dismiss()
    }
}

/// Pinch and pan for a receipt. The close button stays in the navigation bar.
struct ReceiptZoom: UIViewRepresentable {
    var image: UIImage

    func makeUIView(context: Context) -> ReceiptZoomView {
        ReceiptZoomView(image: image)
    }

    func updateUIView(_ view: ReceiptZoomView, context: Context) {
        view.imageView.image = image
    }
}

final class ReceiptZoomView: UIScrollView, UIScrollViewDelegate {
    let imageView = UIImageView()

    init(image: UIImage) {
        super.init(frame: .zero)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 5
        bouncesZoom = true
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        backgroundColor = .clear
        imageView.image = image
        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        if zoomScale <= 1 {
            imageView.frame = bounds
            contentSize = bounds.size
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
}

/// One dash reading. Every miles reminder picks up the deadhead from this offset.
struct MaintenanceCalibrationSheet: View {
    var estimates: [Double]
    var onSave: (TruckOdometerState) throws -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var reading = ""
    @State private var errorKey: String?
    @State private var isSaving = false

    private var system: MeasurementSystem { appState.settings.measurementSystem }

    var body: some View {
        NavigationStack {
            Form {
                Text("maintenance.odometer.calibrateHint")
                    .font(.appBody)
                    .foregroundStyle(Color.forestText)
                SoftTextField(
                    title: UnitCopy.maintenanceOdometer(system),
                    text: $reading,
                    keyboard: .decimalPad
                )
                if let errorKey {
                    Text(LocalizedStringKey(errorKey))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                }
            }
            .navigationTitle("maintenance.odometer.calibrate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                        .disabled(isSaving)
                }
            }
        }
    }

    private func save() {
        if isSaving { return }
        let stored = UnitEntry.commitDistance(text: reading, originalMiles: nil, system: system)
        guard let stored, stored >= 0 else {
            errorKey = UnitCopy.maintenanceOdometerError(system)
            return
        }
        isSaving = true
        let state = TruckOdometerCalibration.calibrate(
            dashMiles: stored,
            appEstimates: estimates,
            nowMillis: Int64(Date().timeIntervalSince1970 * 1000)
        )
        do {
            try onSave(state)
            dismiss()
        } catch {
            isSaving = false
            errorKey = "maintenance.error.save"
        }
    }
}

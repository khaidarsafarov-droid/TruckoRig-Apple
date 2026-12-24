import SwiftUI
import UniformTypeIdentifiers

/// Sheet for adding a trip, either by pasting Relay text or by typing it in.
struct AddLoadView: View {

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var initialText: String? = nil
    /// A scan the Scanner already saved ("Create load from scan"): its text is parsed and the row is linked.
    var scannedSource: LoadSourceFile? = nil
    var onSaved: (() -> Void)? = nil
    @State private var viewModel = AddLoadViewModel()
    @State private var editingStop: StopEditTarget?
    @State private var relayFocused = false
    @State private var isImportingDocument = false
    @State private var documentMessage: String?
    @State private var source: LoadSourceFile?
    @State private var isReadingDocument = false
    @State private var isAskingToDiscard = false
    /// Set after a new load is saved with a pickup still ahead; the form closes once the driver answers.
    @State private var alarmOffer: LoadAlarmOffer?
    /// Second-look warnings for the pasted or read text (RPM, revised, stop order, broker, windows).
    @State private var review: LoadReview?
    /// The draft date when it came from a pickup-only document; the notice hides once the driver changes it.
    @State private var pickupOnlyDate: Date?
    /// "Save an incomplete load?" before a load without addresses or miles is saved (GB-138 1.5).
    @State private var confirmIncomplete = false

    var body: some View {
        @Bindable var model = viewModel

        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    Section {
                        RelayTextInputView(
                            text: $model.relayText,
                            parseMessage: viewModel.parseMessage,
                            errorMessage: viewModel.errorMessage,
                            onParse: { viewModel.parseRelayText() },
                            onClear: { viewModel.clearRelayText() },
                            onFocusChange: { relayFocused = $0 }
                        )
                    }

                    Section {
                        Text("load.document.hint")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                        ReceiptCaptureButtons { image in
                            Task { await importSource { await LoadSourceReader.read(image: image) } }
                        }
                        Button("load.document.import") { isImportingDocument = true }
                        if isReadingDocument { ProgressView("load.document.reading") }
                        if let documentMessage {
                            Text(documentMessage)
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
                        LoadDocumentNotices(
                            draftDate: viewModel.draft.date,
                            pickupOnlyDate: pickupOnlyDate,
                            hasSource: source != nil
                        )
                    }

                    if let review, LoadReviewSection.shows(review) {
                        LoadReviewSection(review: review)
                    }

                    LoadFormFields(draft: $model.draft, missing: viewModel.missingFields)
                    LoadExtraFields(draft: $model.draft, system: appState.settings.measurementSystem)

                    StopsSection(
                        stops: $model.draft.stops,
                        missing: viewModel.missingFields,
                        onEdit: { editingStop = StopEditTarget(index: $0) },
                        onAdd: { viewModel.addStop($0) },
                        onDelete: {
                            editingStop = nil
                            viewModel.removeStops(at: $0)
                        },
                        onMove: {
                            editingStop = nil
                            viewModel.moveStops(from: $0, to: $1)
                        }
                    )

                    if !viewModel.draft.isValid, !viewModel.draft.tripId.isEmpty {
                        Section {
                            ForEach(viewModel.draft.validationErrors, id: \.self) { error in
                                Label(error.localizedMessage, systemImage: "exclamationmark.circle")
                                    .font(.appCaption)
                                    .foregroundStyle(Color.forestError)
                            }
                        }
                    }
                }
                .task(id: reviewKey) { await refreshReview() }
                .onChange(of: relayFocused) { _, focused in
                    guard focused else { return }
                    KeyboardAvoidance.scroll(proxy, to: KeyboardField.relayPaste, anchor: .center)
                }
            }
            .keyboardDone()
            .fileImporter(
                isPresented: $isImportingDocument,
                allowedContentTypes: Self.documentTypes,
                allowsMultipleSelection: false
            ) { result in
                importDocument(result)
            }
            .navigationTitle("journal.addLoad")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") {
                        if viewModel.draft.isIncomplete {
                            confirmIncomplete = true
                        } else {
                            save()
                        }
                    }
                        .disabled(!viewModel.canSave)
                        .accessibilityIdentifier("addLoad.save")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        if isDirty { isAskingToDiscard = true } else { dismiss() }
                    }
                    .accessibilityIdentifier("addLoad.cancel")
                }
            }
            .discardChangesGuard(isDirty: isDirty, isAsking: $isAskingToDiscard) { dismiss() }
            .overlay {
                if let alarmOffer {
                    AddLoadAlarmOfferView(
                        prompt: alarmOffer,
                        onChoose: { triggerAt in
                            PickupAlarmCenter.choose(
                                for: alarmOffer.load,
                                triggerAt: triggerAt,
                                pickup: alarmOffer.offer.pickup
                            )
                            self.alarmOffer = nil
                            dismiss()
                        },
                        onSkip: {
                            self.alarmOffer = nil
                            dismiss()
                        }
                    )
                }
            }
            .sheet(item: $editingStop) { target in
                if model.draft.stops.indices.contains(target.index) {
                    StopEditorView(stop: $model.draft.stops[target.index])
                }
            }
            .alert(
                "load.duplicate.title",
                isPresented: .isPresented($model.duplicateTripId),
                actions: {
                    Button("action.cancel", role: .cancel) {}
                    // A revised rate con (detention, layover, new miles) updates the saved trip (GB-138 1.4).
                    Button("load.duplicate.update") { updateExisting() }
                },
                message: { Text("load.duplicate.updateMessage \(viewModel.duplicateTripId ?? "")") }
            )
            .confirmationDialog(
                "load.incomplete.title",
                isPresented: $confirmIncomplete,
                titleVisibility: .visible
            ) {
                Button("load.incomplete.save") { save() }
                Button("load.incomplete.fill", role: .cancel) {}
            } message: {
                Text("load.incomplete.message")
            }
            .loadingOverlay(viewModel.isSaving, message: "status.saving")
            .onAppear {
                if let scannedSource, source == nil {
                    Task { await importSource { scannedSource } }
                    return
                }
                guard let initialText, !initialText.isEmpty, viewModel.relayText.isEmpty else { return }
                viewModel.importInboundText(initialText)
            }
        }
    }

    private static var documentTypes: [UTType] {
        // Same file kinds as Android: PDF, photos, text, CSV, JSON, HTML, Word, Excel.
        var types: [UTType] = [.pdf, .image, .plainText, .text, .commaSeparatedText, .json, .html]
        if let docx = UTType(filenameExtension: "docx") { types.append(docx) }
        if let xlsx = UTType(filenameExtension: "xlsx") { types.append(xlsx) }
        return types
    }

    private func importDocument(_ result: Result<[URL], Error>) {
        // A failure means the driver closed the picker. The form stays as it was.
        guard case .success(let urls) = result, let url = urls.first else { return }
        Task { await importSource { await LoadSourceReader.read(url: url) } }
    }

    /// Reads a picked file, a photo or a handed-over scan, fills the form and dates the load by delivery.
    private func importSource(_ read: () async -> LoadSourceFile?) async {
        isReadingDocument = true
        documentMessage = nil
        let file = await read()
        isReadingDocument = false
        guard let file, !file.text.isEmpty else {
            source = nil
            pickupOnlyDate = nil
            documentMessage = String(localized: "load.document.empty")
            return
        }
        viewModel.replaceWithDocument()
        viewModel.relayText = file.text
        // Wait for the parse so it cannot overwrite the delivery date set below (GB-138 1.2).
        await viewModel.parseRelayTextAsync()
        source = file
        let business = LoadBusinessDate.resolve(text: file.text, draftDate: viewModel.draft.date)
        viewModel.draft.date = business.date
        pickupOnlyDate = business.pickupOnly ? business.date : nil
        documentMessage = String(localized: "load.document.imported")
    }

    private var reviewText: String {
        let pasted = viewModel.relayText.trimmed
        return pasted.isEmpty ? (source?.text ?? "") : pasted
    }

    private var reviewKey: String {
        let draft = viewModel.draft
        let parts = [draft.tripId, "\(draft.totalRate)", "\(draft.totalMiles)", draft.pointA, draft.pointB]
        return "\(reviewText.hashValue)|" + parts.joined(separator: "|")
    }

    /// GB-138 1.3 / parity 13: the Android review flags, worked out off the main thread.
    private func refreshReview() async {
        let text = reviewText
        guard !text.trimmed.isEmpty else {
            review = nil
            return
        }
        let draft = viewModel.draft
        let fields = LoadFields(
            tripId: draft.tripId, rate: draft.totalRate, miles: draft.totalMiles,
            pointA: draft.pointA, pointB: draft.pointB, date: draft.date
        )
        let result = await Task.detached(priority: .utility) {
            LoadReviewAnalyzer.analyze(text, fields: fields)
        }.value
        guard !Task.isCancelled else { return }
        review = result
        // Android BookingText.fromReview: what the text names fills only fields the driver left blank.
        if viewModel.draft.broker.trimmed.isEmpty, let broker = result.broker {
            viewModel.draft.broker = broker
        }
        if viewModel.draft.pickupWindow.trimmed.isEmpty {
            viewModel.draft.pickupWindow = LoadBooking.windowValue(result.pickupWindow)
        }
        if viewModel.draft.deliveryWindow.trimmed.isEmpty {
            viewModel.draft.deliveryWindow = LoadBooking.windowValue(result.deliveryWindow)
        }
    }

    private var isDirty: Bool {
        !viewModel.isSaving && (viewModel.isDirty || source != nil)
    }


    private func updateExisting() {
        let repository = appState.loadRepository()
        if viewModel.updateExisting(using: repository) {
            finishSaved(repository, offerAlarm: false)
        }
    }

    private func save() {
        let repository = appState.loadRepository()
        if viewModel.save(using: repository) {
            // Only a newly saved load offers an alarm; updating an existing trip does not (like Android).
            finishSaved(repository, offerAlarm: true)
        }
    }

    private func finishSaved(_ repository: LoadRepository, offerAlarm: Bool) {
        onSaved?()
        appState.noteCabinWin(onSaved == nil ? .loadSaved : .imported)
        if let source, let load = viewModel.savedLoad {
            let fileName = LoadSourceAttachment.attach(source, to: load, appState: appState)
            // The pickup day printed on the rate con drives the pickup alarm (Android does the same).
            let pickupDate = LoadPickupDate.fromDocument(source.text)
            if pickupDate != nil || fileName != nil {
                try? repository.setDocumentFields(load, pickupDate: pickupDate, rateConFileName: fileName)
            }
        }
        // Area 1 parity 10: a new load with a pickup still ahead asks which alarm to set, like Android.
        if offerAlarm, let load = viewModel.savedLoad, !load.isCancelled {
            let stops = (load.stops ?? []).filter { $0.type == .pickup }.compactMap(\.scheduledTime).min()
            let pickup = LoadAlarmPlanner.pickupInstant(
                firstPickupStop: stops ?? load.firstPickupAt,
                pickupDate: load.pickupDate,
                loadDate: FinanceDate.of(date: load.date).iso
            )
            if let offer = LoadAlarmPlanner.buildOffer(pickup: pickup) {
                alarmOffer = LoadAlarmOffer(load: load, offer: offer)
                return
            }
        }
        dismiss()
    }
}

/// Trip ID, money and date fields shared by add and edit.
struct LoadFormFields: View {
    @Binding var draft: LoadDraft
    /// Required keys a partial paste left empty ("trip", "rate"); outlined in gold. Empty on the edit screen.
    var missing: Set<String> = []
    @Environment(AppState.self) private var appState

    private var system: MeasurementSystem { appState.settings.measurementSystem }

    var body: some View {
        Section("load.details") {
            SoftTextField(
                title: "load.tripId",
                text: $draft.tripId,
                placeholder: "LD-4821",
                autocapitalization: .characters,
                fieldID: "addLoad.tripId"
            )
            .missingOutline(missing.contains("trip"))
            SoftNumberField(title: "load.totalRate", value: $draft.totalRate, money: true, fieldID: "addLoad.rate")
                .missingOutline(missing.contains("rate"))
            SoftNumberField(
                title: UnitCopy.totalDistance(system),
                value: UnitEntry.distance(stored: $draft.totalMiles, system: system),
                fieldID: "addLoad.miles"
            )
            DatePicker("load.date", selection: $draft.date, displayedComponents: .date)

            LabeledContent("stat.rpm") {
                Text(Formatters.ratePerMile(draft.ratePerMile, system: system))
                    .font(.appCaptionMedium)
                    .foregroundStyle(RPMCalculator.band(for: draft.ratePerMile).tint)
            }
        }
    }
}

/// Stop list with add, reorder and delete.
struct StopsSection: View {
    @Binding var stops: [StopDraft]
    /// "pickup" / "delivery" when a partial paste found no such stop: the add button is outlined in gold.
    var missing: Set<String> = []
    let onEdit: (Int) -> Void
    let onAdd: (StopType) -> Void
    let onDelete: (IndexSet) -> Void
    let onMove: (IndexSet, Int) -> Void

    var body: some View {
        Section("load.stops") {
            ForEach(stops) { stop in
                Button {
                    if let index = stops.firstIndex(where: { $0.id == stop.id }) {
                        onEdit(index)
                    }
                } label: {
                    StopRowView(stop: stop)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("uitest.stopRow")
            }
            .onDelete(perform: onDelete)
            .onMove(perform: onMove)

            HStack {
                Button { onAdd(.pickup) } label: {
                    Label("stop.addPickup", systemImage: "plus.circle")
                }
                .buttonStyle(.borderless)
                .missingOutline(missing.contains("pickup"))
                .accessibilityIdentifier("uitest.addPickup")
                Spacer()
                Button { onAdd(.delivery) } label: {
                    Label("stop.addDelivery", systemImage: "plus.circle")
                }
                .buttonStyle(.borderless)
                .missingOutline(missing.contains("delivery"))
            }
            .font(.appCaptionMedium)
            .accessibilityElement(children: .contain)
        }
    }
}

/// Identifies which stop the editor sheet is showing.
struct StopEditTarget: Identifiable, Hashable {
    let index: Int
    var id: Int { index }
}

#if DEBUG
#Preview {
    PreviewHost {
        AddLoadView()
    }
}
#endif

private extension View {
    /// Gold outline (Midnight & Gold accent) around a field a paste could not fill.
    @ViewBuilder
    func missingOutline(_ active: Bool) -> some View {
        if active {
            self
                .padding(4)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.brandGold, lineWidth: 1.5))
        } else {
            self
        }
    }
}

/// Swipe-down and Cancel on an edited form ask before the changes are thrown away
/// (GB-138 1.10, same as Android rememberFormBack). Shared by the load, maintenance, diesel,
/// paycheck and expense forms.
private struct DiscardChangesGuard: ViewModifier {
    let isDirty: Bool
    @Binding var isAsking: Bool
    let onDiscard: () -> Void

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(isDirty)
            .confirmationDialog("action.discard.title", isPresented: $isAsking, titleVisibility: .visible) {
                Button("action.discard.confirm", role: .destructive, action: onDiscard)
                Button("action.discard.keep", role: .cancel) {}
            } message: {
                Text("action.discard.message")
            }
    }
}

extension View {
    func discardChangesGuard(isDirty: Bool, isAsking: Binding<Bool>, onDiscard: @escaping () -> Void) -> some View {
        modifier(DiscardChangesGuard(isDirty: isDirty, isAsking: isAsking, onDiscard: onDiscard))
    }
}

/// Warnings worth a second look before saving, same wording as Android add_load_review_*.
private struct LoadReviewSection: View {
    let review: LoadReview

    private static let order: [ReviewFlag] = [.rpmLow, .rpmHigh, .revised, .pickupAfterDelivery, .stopOrder]

    static func shows(_ review: LoadReview) -> Bool {
        !review.flags.isEmpty || review.broker != nil
            || review.pickupWindow?.summary != nil || review.deliveryWindow?.summary != nil
    }

    var body: some View {
        Section("load.review.title") {
            ForEach(Self.order.filter { review.flags.contains($0) }, id: \.self) { flag in
                Label(Self.message(flag), systemImage: "exclamationmark.triangle")
                    .font(.appCaption)
                    .foregroundStyle(Color.brandGold)
            }
            if let broker = review.broker {
                Text("load.review.broker \(broker)")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            if let window = review.pickupWindow?.summary {
                Text("load.review.pickupWindow \(window)")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            if let window = review.deliveryWindow?.summary {
                Text("load.review.deliveryWindow \(window)")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
        .accessibilityIdentifier("qa.addLoad.review")
    }

    private static func message(_ flag: ReviewFlag) -> LocalizedStringKey {
        switch flag {
        case .rpmLow: return "load.review.flag.rpmLow"
        case .rpmHigh: return "load.review.flag.rpmHigh"
        case .revised: return "load.review.flag.revised"
        case .pickupAfterDelivery: return "load.review.flag.pickupAfterDelivery"
        case .stopOrder: return "load.review.flag.stopOrder"
        }
    }
}

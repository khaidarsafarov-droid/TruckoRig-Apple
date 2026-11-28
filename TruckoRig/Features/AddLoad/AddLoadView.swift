import SwiftUI
import UniformTypeIdentifiers

/// Sheet for adding a trip, either by pasting Relay text or by typing it in.
struct AddLoadView: View {

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel = AddLoadViewModel()
    @State private var editingStop: StopEditTarget?
    @State private var relayFocused = false
    @State private var isImportingDocument = false
    @State private var documentMessage: String?

    /// Localized names of the filled fields the parser is unsure about, for the review card.
    private var checkNames: [String] {
        let miles = appState.settings.measurementSystem == .miles
            ? String(localized: "load.totalMiles") : String(localized: "load.totalKilometers")
        let names: [(String, String)] = [
            ("trip", String(localized: "load.tripId")),
            ("rate", String(localized: "load.totalRate")),
            ("miles", miles),
            ("pickup", String(localized: "stop.type.pickup")),
            ("delivery", String(localized: "stop.type.delivery")),
        ]
        return names.filter { viewModel.checkFields.contains($0.0) }.map(\.1)
    }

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
                        Button("load.document.import") { isImportingDocument = true }
                        if let documentMessage {
                            Text(documentMessage)
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
                    }

                    if let review = viewModel.review {
                        LoadReviewSection(review: review, checkNames: checkNames)
                    }

                    LoadFormFields(draft: $model.draft, missing: viewModel.missingFields,
                                   check: viewModel.checkFields)
                    LoadExtraFields(draft: $model.draft)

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
                    Button("action.save") { save() }
                        .disabled(!viewModel.canSave)
                        .accessibilityIdentifier("addLoad.save")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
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
                actions: { Button("action.ok") {} },
                message: { Text("load.duplicate.message \(viewModel.duplicateTripId ?? "")") }
            )
            .loadingOverlay(viewModel.isSaving, message: "status.saving")
        }
    }

    private static var documentTypes: [UTType] {
        var types: [UTType] = [.pdf, .plainText, .text]
        if let docx = UTType(filenameExtension: "docx") { types.append(docx) }
        if let xlsx = UTType(filenameExtension: "xlsx") { types.append(xlsx) }
        return types
    }

    private func importDocument(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            documentMessage = error.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                let text = try LoadDocumentText.read(url: url)
                viewModel.relayText = text
                viewModel.parseRelayText()
                documentMessage = String(localized: "load.document.imported")
            } catch {
                documentMessage = String(localized: "load.document.empty")
            }
        }
    }

    private func save() {
        let repository = appState.loadRepository()
        if viewModel.save(using: repository) {
            dismiss()
        }
    }
}

/// Trip ID, money and date fields shared by add and edit.
struct LoadFormFields: View {
    @Binding var draft: LoadDraft
    /// Required keys a partial paste left empty ("trip", "rate"); outlined in gold. Empty on the edit screen.
    var missing: Set<String> = []
    /// Filled keys the parser is unsure about ("trip", "rate", "miles"); outlined in amber until edited.
    var check: Set<String> = []
    @Environment(AppState.self) private var appState

    private var system: MeasurementSystem { appState.settings.measurementSystem }

    var body: some View {
        Section("load.details") {
            SoftTextField(
                title: "load.tripId",
                text: $draft.tripId,
                placeholder: "T-116KYL6KW",
                autocapitalization: .characters,
                fieldID: "addLoad.tripId"
            )
            .missingOutline(missing.contains("trip"))
            .checkOutline(check.contains("trip"))
            SoftNumberField(title: "load.totalRate", value: $draft.totalRate, money: true, fieldID: "addLoad.rate")
                .missingOutline(missing.contains("rate"))
                .checkOutline(check.contains("rate"))
            SoftNumberField(
                title: UnitCopy.totalDistance(system),
                value: UnitEntry.distance(stored: $draft.totalMiles, system: system),
                fieldID: "addLoad.miles"
            )
            .checkOutline(check.contains("miles"))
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

    /// Amber outline around a filled field the parser is not sure about.
    @ViewBuilder
    func checkOutline(_ active: Bool) -> some View {
        if active {
            self
                .padding(4)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.forestWarning, lineWidth: 1.5))
        } else {
            self
        }
    }
}

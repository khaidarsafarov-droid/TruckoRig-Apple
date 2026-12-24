import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Fuel purchases with running cost and fuel economy.
struct DieselListView: View {

    @Environment(AppState.self) private var appState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.suppressesJournalSplit) private var suppressesJournalSplit

    private var showsSplit: Bool { horizontalSizeClass == .regular && !suppressesJournalSplit }
    private var showsInlineSplit: Bool { horizontalSizeClass == .regular && suppressesJournalSplit }
    private var showsColumns: Bool { showsSplit || showsInlineSplit }

    private var fills: [Diesel] { appState.catalog.diesel }

    @State private var editing: Diesel?
    @State private var isAdding = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var isImportingFile = false
    @State private var importDraft: DieselImportDraft?
    @State private var scope: DieselScope = .all

    private enum DieselScope: String, CaseIterable, Identifiable {
        case all
        case thisWeek
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .all: return "diesel.scope.all"
            case .thisWeek: return "diesel.scope.week"
            }
        }
    }

    private var visibleFills: [Diesel] {
        guard scope == .thisWeek else { return fills }
        let week = appState.settings.dieselWeek
        let current = week.currentWeek()
        let rows = fills.map {
            DieselJournalRow(id: $0.id.uuidString, recordedAt: $0.date, sourceFileName: $0.sourceFileName)
        }
        let kept = Set(
            DieselJournalFilter.forWeek(
                rows, weekNumber: current.weekNumber, year: current.year, week: week
            ).map(\.id)
        )
        return fills.filter { kept.contains($0.id.uuidString) }
    }

    private var totalCost: Double { visibleFills.reduce(0) { $0 + $1.totalCost } }
    private var totalGallons: Double { visibleFills.reduce(0) { $0 + $1.gallons } }

    private var mpg: Double {
        AnalyticsCalculator.milesPerGallon(
            odometers: visibleFills.compactMap { fill in
                fill.odometer.map { (odometer: $0, gallons: fill.gallons) }
            }
        )
    }

    var body: some View {
        if showsSplit {
            NavigationSplitView { listPane } detail: { detailPane }
                .navigationSplitViewStyle(.balanced)
        } else if showsInlineSplit {
            HStack(spacing: 0) {
                listPane
                    .frame(minWidth: 320, idealWidth: 400, maxWidth: 440)
                Divider()
                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            listPane
        }
    }

    private var listPane: some View {
        let system = appState.settings.measurementSystem
        return List {
            if !fills.isEmpty {
                Section {
                    CabinPillPicker(
                        selection: $scope,
                        options: DieselScope.allCases.map { CabinPillOption($0, title: $0.title) },
                        accessibilityName: "diesel.scope"
                    )
                    .accessibilityIdentifier("qa.diesel.scope")
                    HStack {
                        StatTile(title: "diesel.totalCost", value: Formatters.money(totalCost))
                        StatTile(
                            title: system == .kilometers ? "diesel.totalLiters" : "diesel.totalGallons",
                            value: Formatters.gallons(totalGallons, system: system)
                        )
                        StatTile(title: "diesel.mpg", value: Formatters.mpg(mpg, system: system))
                    }
                    if mpg == 0 {
                        Text(system == .kilometers ? "diesel.mpg.hint.metric" : "diesel.mpg.hint")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                .listRowBackground(Color.forestCard)
            }

            ForEach(Array(visibleFills.enumerated()), id: \.element.id) { index, fill in
                Button {
                    isAdding = false
                    editing = fill
                } label: {
                    row(fill)
                }
                .buttonStyle(.borderless)
                .cabinStagger(index: index, id: fill.id)
                .accessibilityIdentifier("qa.diesel.row")
                .listRowBackground(Color.forestCard)
                .swipeActions {
                    Button(role: .destructive) { delete(fill) } label: {
                        Label("action.delete", systemImage: "trash")
                    }
                }
            }

            if visibleFills.isEmpty {
                EmptyStateView(
                    systemImage: "fuelpump",
                    title: "diesel.empty.title",
                    message: "diesel.empty.message",
                    actionTitle: "diesel.add",
                    action: { isAdding = true },
                    actionIdentifier: "qa.diesel.add"
                )
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .forestBackground()
        .cabinEntranceScope()
        .cabinResultsReveal(id: scope)
        .navigationTitle("screen.diesel")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { isImportingFile = true } label: {
                    Label("diesel.import.action", systemImage: "tablecells")
                }
                .accessibilityLabel("diesel.import.action")
                Button {
                    editing = nil
                    isAdding = true
                } label: {
                    Label("diesel.add", systemImage: "plus")
                }
                .accessibilityLabel("diesel.add")
                .accessibilityIdentifier("qa.diesel.add")
            }
        }
        .sheet(isPresented: phoneAdding) { DieselEditorView(fill: nil) }
        .sheet(item: phoneEditing) { fill in DieselEditorView(fill: fill) }
        .sheet(item: $importDraft) { draft in
            DieselImportSheet(
                draft: draft,
                system: appState.settings.measurementSystem,
                onAdd: { applyImport(draft, replacing: false) },
                onReplace: { applyImport(draft, replacing: true) },
                onCancel: { importDraft = nil }
            )
        }
        .fileImporter(
            isPresented: $isImportingFile,
            allowedContentTypes: Self.spreadsheetTypes,
            allowsMultipleSelection: false
        ) { result in
            importSpreadsheet(result)
        }
        .alert(
            "error.title",
            isPresented: .isPresented($errorMessage),
            actions: { Button("action.ok") {} },
            message: { Text(errorMessage ?? "") }
        )
        .alert(
            "diesel.import.preview",
            isPresented: .isPresented($statusMessage),
            actions: { Button("action.ok") {} },
            message: { Text(statusMessage ?? "") }
        )
    }

    private var phoneAdding: Binding<Bool> {
        Binding(get: { !showsColumns && isAdding }, set: { isAdding = $0 })
    }

    private var phoneEditing: Binding<Diesel?> {
        Binding(get: { showsColumns ? nil : editing }, set: { editing = $0 })
    }

    @ViewBuilder
    private var detailPane: some View {
        if isAdding {
            DieselEditorView(fill: nil, onFinished: { isAdding = false })
        } else if let editing {
            DieselEditorView(fill: editing, onFinished: { self.editing = nil })
                .id(editing.id)
        } else {
            ContentUnavailableView {
                Label("diesel.select.title", systemImage: "fuelpump")
            } description: {
                Text("diesel.select.message")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .forestBackground()
        }
    }

    private static var spreadsheetTypes: [UTType] {
        var types: [UTType] = [.commaSeparatedText]
        if let xlsx = UTType(filenameExtension: "xlsx") { types.append(xlsx) }
        if let csv = UTType(filenameExtension: "csv") { types.append(csv) }
        return types
    }

    private func importSpreadsheet(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            let ns = error as NSError
            if ns.domain == NSCocoaErrorDomain && ns.code == NSUserCancelledError { return }
            errorMessage = String(localized: "diesel.import.unreadable")
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let rows = try DieselWorkbook.rows(from: data)
                let parsed = try DieselSpreadsheetParser.parse(
                    rows: rows,
                    fileName: url.lastPathComponent,
                    week: appState.settings.dieselWeek,
                    metricFallback: appState.settings.measurementSystem == .kilometers
                )
                let weekRows = fills.map {
                    DieselJournalRow(id: $0.id.uuidString, recordedAt: $0.date, sourceFileName: $0.sourceFileName)
                }
                let kept = DieselJournalFilter.existingIDs(
                    weekRows,
                    weekNumber: parsed.weekNumber,
                    year: parsed.year,
                    week: appState.settings.dieselWeek
                )
                importDraft = DieselImportDraft(
                    spreadsheet: parsed,
                    existing: fills.filter { kept.contains($0.id.uuidString) }
                )
            } catch DieselWorkbook.ReadError.tooLarge {
                errorMessage = String(localized: "diesel.import.tooLarge")
            } catch {
                errorMessage = String(localized: "diesel.import.unreadable")
            }
        }
    }

    private func applyImport(_ draft: DieselImportDraft, replacing: Bool) {
        let week = appState.settings.dieselWeek
        let weekRef = WeekRef(weekNumber: draft.spreadsheet.weekNumber, year: draft.spreadsheet.year)
        let fallback = week.startDate(of: weekRef) ?? Date()
        let created = draft.spreadsheet.fills.map { fill in
            let list = fill.pricePerGallon ?? 0
            return Diesel(
                gallons: fill.gallons ?? 0,
                totalCost: fill.totalAmount,
                pricePerGallon: list,
                location: fill.location,
                date: DieselSpreadsheetParser.transactionDate(fill.transactionDate, week: week, fallback: fallback),
                discountPricePerGallon: fill.discountPricePerGallon,
                rawText: fill.rawLine,
                sourceFileName: draft.spreadsheet.fileName
            )
        }
        do {
            try appState.financeRepository().importDiesel(
                removing: replacing ? draft.existing : [],
                fills: created
            )
            statusMessage = replacing
                ? String(localized: "diesel.import.replaced \(created.count)")
                : String(localized: "diesel.import.added \(created.count)")
            importDraft = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func row(_ fill: Diesel) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(fill.location ?? String(localized: "diesel.untitled"))
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
                Text(
                    DateUtils.mediumDate(fill.date)
                        + " · "
                        + Formatters.gallons(fill.gallons, system: appState.settings.measurementSystem)
                )
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Formatters.moneyPrecise(fill.totalCost))
                    .font(.appCaptionMedium)
                Text(Formatters.unitPrice(fill.pricePerGallon, system: appState.settings.measurementSystem))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                if let saved = DieselPurchaseMath.savings(
                    gallons: fill.gallons,
                    pricePerGallon: fill.pricePerGallon,
                    discountPricePerGallon: fill.discountPricePerGallon
                ), saved > 0 {
                    Text("diesel.saved \(Formatters.moneyPrecise(saved))")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestSuccess)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func delete(_ fill: Diesel) {
        let repository = appState.financeRepository()
        do {
            try repository.delete(fill)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Add or edit one fill-up. Price per gallon is derived when the driver leaves it blank.
struct DieselEditorView: View {

    let fill: Diesel?
    var onFinished: (() -> Void)? = nil
    var onSaved: (() -> Void)? = nil

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var gallons: Double
    @State private var totalCost: Double
    @State private var pricePerGallon: Double
    @State private var discountPrice: Double
    @State private var location: String
    @State private var state: String
    @State private var date: Date
    @State private var odometerText: String
    @State private var rawText: String?
    @State private var receiptFileName: String?
    @State private var sourceFileName: String?
    @State private var pendingImage: UIImage?
    @State private var scanMessage: String?
    @State private var isScanning = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var didPresentOdometer = false
    @State private var isAskingToDiscard = false
    /// The form as it opened (after the odometer is shown in the driver's unit).
    @State private var baseline: Snapshot?

    private var system: MeasurementSystem { appState.settings.measurementSystem }

    init(
        fill: Diesel?,
        locationSeed: String = "",
        receiptSeed: String? = nil,
        textSeed: String? = nil,
        onFinished: (() -> Void)? = nil,
        onSaved: (() -> Void)? = nil
    ) {
        self.fill = fill
        self.onFinished = onFinished
        self.onSaved = onSaved
        let parsed = textSeed.flatMap { DieselTextParser.parse($0) }
        _gallons = State(initialValue: fill?.gallons ?? parsed?.gallons ?? 0)
        _totalCost = State(initialValue: fill?.totalCost ?? parsed?.totalAmount ?? 0)
        _pricePerGallon = State(initialValue: fill?.pricePerGallon ?? parsed?.pricePerGallon ?? 0)
        _discountPrice = State(initialValue: fill?.discountPricePerGallon ?? 0)
        _location = State(initialValue: fill?.location ?? locationSeed)
        _state = State(initialValue: fill?.state ?? "")
        _date = State(initialValue: fill?.date ?? Date())
        _odometerText = State(initialValue: fill?.odometer.map(String.init) ?? "")
        _rawText = State(initialValue: fill?.rawText ?? textSeed)
        _receiptFileName = State(initialValue: fill?.receiptFileName ?? receiptSeed)
        _sourceFileName = State(initialValue: fill?.sourceFileName)
    }

    private var derivedPrice: Double {
        pricePerGallon > 0 ? pricePerGallon : (gallons > 0 ? totalCost / gallons : 0)
    }

    private var paidTotal: Double? {
        DieselPurchaseMath.paidTotal(
            gallons: gallons > 0 ? gallons : nil,
            pricePerGallon: pricePerGallon > 0 ? pricePerGallon : nil,
            discountPricePerGallon: discountPrice > 0 ? discountPrice : nil
        )
    }

    /// A saved fill with the same total on the same or the next day: the receipt was probably sent twice
    /// (camera scan, then shared from Telegram or another app). Android `AddDieselViewModel.duplicateOf`.
    private var duplicate: SavedAmount? {
        guard let total = totalCost > 0 ? totalCost : paidTotal else { return nil }
        let saved = appState.catalog.diesel
            .filter { $0.id != fill?.id }
            .map { saved in
                SavedAmount(
                    id: saved.id.uuidString,
                    date: saved.fillDateISO,
                    totalCents: Int64((saved.totalCost * 100).rounded())
                )
            }
        return ScanDuplicateGuard.find(
            date: FinanceDate.of(date: date).iso,
            totalCents: Int64((total * 100).rounded()),
            saved: saved
        )
    }

    private var savings: Double? {
        DieselPurchaseMath.savings(
            gallons: gallons > 0 ? gallons : nil,
            pricePerGallon: pricePerGallon > 0 ? pricePerGallon : nil,
            discountPricePerGallon: discountPrice > 0 ? discountPrice : nil
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                if let duplicate {
                    Section { ScanDuplicateBanner(match: duplicate) }
                }
                Section("diesel.receipt") {
                    Text(system == .kilometers ? "diesel.scan.hint.metric" : "diesel.scan.hint")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                    ReceiptCaptureButtons { image in
                        Task { await recognize(image) }
                    }
                    if isScanning {
                        ProgressView("diesel.scanning")
                    }
                    if let scanMessage {
                        Text(scanMessage)
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                Section("diesel.amounts") {
                    SoftNumberField(
                        title: system == .kilometers ? "diesel.liters" : "diesel.gallons",
                        value: UnitEntry.volume(stored: $gallons, system: system),
                        fieldID: "qa.diesel.volume"
                    )
                    SoftNumberField(
                        title: system == .kilometers ? "diesel.pricePerLiter" : "diesel.pricePerGallon",
                        value: UnitEntry.unitPrice(stored: $pricePerGallon, system: system),
                        fieldID: "qa.diesel.price"
                    )
                    SoftNumberField(
                        title: "diesel.discount",
                        value: UnitEntry.unitPrice(stored: $discountPrice, system: system)
                    )
                    SoftNumberField(title: "diesel.totalCost", value: $totalCost)
                    if let delta = DieselPurchaseMath.printedDeltaCents(printed: totalCost, calculated: paidTotal),
                       delta != 0 {
                        Text("diesel.printedDelta \(Formatters.moneyPrecise(Double(abs(delta)) / 100))")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestWarning)
                            .accessibilityIdentifier("uitest.dieselPrintedDelta")
                    }
                    if let paidTotal {
                        LabeledContent("diesel.paid") {
                            Text(Formatters.moneyPrecise(paidTotal))
                        }
                    }
                    if let savings, savings > 0 {
                        LabeledContent("diesel.saved.label") {
                            Text(Formatters.moneyPrecise(savings))
                                .foregroundStyle(Color.forestSuccess)
                        }
                    }
                    LabeledContent("diesel.pricePerGallon.derived") {
                        Text(Formatters.unitPrice(derivedPrice, system: system))
                    }
                }

                Section("diesel.where") {
                    SoftTextField(title: "diesel.location", text: $location, fieldID: "qa.diesel.location")
                    SoftTextField(title: "stop.state", text: $state, autocapitalization: .characters)
                    DatePicker("diesel.date", selection: $date, displayedComponents: .date)
                    SoftTextField(title: "diesel.odometer", text: $odometerText, keyboard: .numberPad)
                }
            }
            .navigationTitle(fill == nil ? "diesel.add" : "diesel.edit")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                presentOdometer()
                if baseline == nil { baseline = snapshot }
            }
            .keyboardDismissable()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                        .disabled(isSaving || gallons <= 0 || (pricePerGallon <= 0 && totalCost <= 0))
                        .accessibilityIdentifier("qa.form.save")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        if isDirty { isAskingToDiscard = true } else { close() }
                    }
                }
            }
            .discardChangesGuard(isDirty: isDirty, isAsking: $isAskingToDiscard) { close() }
            .alert(
                "error.title",
                isPresented: .isPresented($errorMessage),
                actions: { Button("action.ok") {} },
                message: { Text(errorMessage ?? "") }
            )
        }
    }

    /// Everything the driver can change on the diesel form, including a scanned receipt.
    private struct Snapshot: Equatable {
        var gallons: Double
        var totalCost: Double
        var pricePerGallon: Double
        var discountPrice: Double
        var location: String
        var state: String
        var day: Date
        var odometerText: String
        var rawText: String?
        var receiptFileName: String?
        var sourceFileName: String?
        var pendingImage: ObjectIdentifier?
    }

    private var snapshot: Snapshot {
        Snapshot(
            gallons: gallons,
            totalCost: totalCost,
            pricePerGallon: pricePerGallon,
            discountPrice: discountPrice,
            location: location,
            state: state,
            day: Calendar.current.startOfDay(for: date),
            odometerText: odometerText,
            rawText: rawText,
            receiptFileName: receiptFileName,
            sourceFileName: sourceFileName,
            pendingImage: pendingImage.map(ObjectIdentifier.init)
        )
    }

    private var isDirty: Bool {
        guard let baseline else { return false }
        return snapshot != baseline
    }

    private func close() {
        if let onFinished {
            onFinished()
        } else {
            dismiss()
        }
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let drafted: DieselFillDraft
        switch DieselPurchaseMath.commit(
            gallons: gallons,
            pricePerGallon: pricePerGallon,
            discountPricePerGallon: discountPrice,
            totalCost: totalCost
        ) {
        case .failure(let failure):
            errorMessage = String(localized: message(for: failure))
            return
        case .success(let draft):
            drafted = draft
        }
        let repository = appState.financeRepository()
        let odometer = commitOdometer()
        let normalizedState = state.trimmed.isEmpty ? nil : USStates.normalize(state)
        let fileName = storedReceipt()
        do {
            if let fill {
                try repository.update(
                    fill,
                    gallons: drafted.gallons,
                    totalCost: drafted.totalCost,
                    pricePerGallon: drafted.pricePerGallon,
                    location: location,
                    state: normalizedState,
                    date: date,
                    odometer: odometer,
                    discountPricePerGallon: drafted.discountPricePerGallon,
                    rawText: rawText,
                    receiptFileName: fileName,
                    sourceFileName: sourceFileName
                )
            } else {
                try repository.addDiesel(
                    gallons: drafted.gallons,
                    totalCost: drafted.totalCost,
                    pricePerGallon: drafted.pricePerGallon,
                    location: location,
                    state: normalizedState,
                    date: date,
                    odometer: odometer,
                    discountPricePerGallon: drafted.discountPricePerGallon,
                    rawText: rawText,
                    receiptFileName: fileName,
                    sourceFileName: sourceFileName
                )
            }
            onSaved?()
            if onSaved != nil { appState.noteCabinWin(.imported) }
            close()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func recognize(_ image: UIImage) async {
        isScanning = true
        scanMessage = nil
        pendingImage = image
        let recognition = await OCRService.recognizeText(in: image, languageCorrection: false)
        isScanning = false
        guard let text = recognition?.text, !text.isEmpty else {
            scanMessage = String(localized: "diesel.scan.failed")
            return
        }
        rawText = text
        guard let parsed = DieselTextParser.parse(text) else {
            scanMessage = String(localized: "diesel.scan.none")
            return
        }
        if let gallons = parsed.gallons { self.gallons = gallons }
        if let price = parsed.pricePerGallon { pricePerGallon = price }
        if let discount = parsed.discountPricePerGallon { discountPrice = discount }
        totalCost = parsed.totalAmount
        if let location = parsed.location { self.location = location }
        if let iso = parsed.date { date = dateFromISO(iso) ?? date }
        let summary = [
            parsed.gallons.map { Formatters.gallons($0, system: system) },
            parsed.pricePerGallon.map { Formatters.unitPrice($0, system: system) },
        ].compactMap { $0 }.joined(separator: ", ")
        scanMessage = String(localized: "diesel.scan.found \(summary)")
    }

    private func storedReceipt() -> String? {
        if let pendingImage, let jpeg = pendingImage.jpegData(compressionQuality: 0.8) {
            // Bare shared name (Android `MediaNames`), not a placeholder: the photo is the proof of the fill.
            let name = MediaNames.bare(prefix: "rcpt", extension: "jpg")
            return try? MediaStore(scope: appState.persistence.scope).writeReceipt(data: jpeg, fileName: name)
        }
        return receiptFileName
    }

    private func presentOdometer() {
        guard !didPresentOdometer else { return }
        didPresentOdometer = true
        guard let miles = fill?.odometer else { return }
        let shown = Int(MeasurementUnits.displayDistance(Double(miles), system: system).rounded())
        odometerText = String(shown)
    }

    /// Whole miles in storage. An unedited reading of the original odometer is kept.
    private func commitOdometer() -> Int? {
        let digits = odometerText.filter(\.isNumber)
        guard let entered = Int(digits) else { return nil }
        if let original = fill?.odometer {
            let shown = Int(MeasurementUnits.displayDistance(Double(original), system: system).rounded())
            if shown == entered { return original }
        }
        return Int(MeasurementUnits.storageDistance(Double(entered), system: system).rounded())
    }

    private func message(for failure: DieselFormError) -> String.LocalizationValue {
        switch failure {
        case .gallons:
            return system == .kilometers ? "diesel.error.liters" : "diesel.error.gallons"
        case .price:
            return system == .kilometers ? "diesel.error.pricePerLiter" : "diesel.error.price"
        case .discountInvalid: return "diesel.error.discount"
        case .discountAbovePrice: return "diesel.error.discountHigh"
        case .amount: return "diesel.error.amount"
        }
    }

    private func dateFromISO(_ iso: String) -> Date? {
        let pieces = iso.split(separator: "-").compactMap { Int($0) }
        guard pieces.count == 3 else { return nil }
        var components = DateComponents()
        components.year = pieces[0]
        components.month = pieces[1]
        components.day = pieces[2]
        return Calendar.current.date(from: components)
    }
}

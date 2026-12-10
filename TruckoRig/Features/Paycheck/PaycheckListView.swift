import QuickLook
import SwiftUI
import UIKit

/// Settlements received, newest first.
struct PaycheckListView: View {

    @Environment(AppState.self) private var appState

    private var paychecks: [Paycheck] { appState.catalog.paychecks }

    @State private var editing: Paycheck?
    @State private var isAdding = false
    @State private var errorMessage: String?
    @State private var preview: PaycheckPreview?

    private var total: Double { paychecks.reduce(0) { $0 + $1.amount } }

    var body: some View {
        List {
            if !paychecks.isEmpty {
                Section {
                    HStack {
                        StatTile(title: "paycheck.total", value: Formatters.money(total))
                            .accessibilityIdentifier("qa.paycheck.total")
                        StatTile(title: "paycheck.count", value: "\(paychecks.count)")
                    }
                }
                .listRowBackground(Color.forestCard)
            }

            ForEach(paychecks) { paycheck in
                VStack(alignment: .leading, spacing: 6) {
                    Button { editing = paycheck } label: {
                        row(paycheck)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("qa.paycheck.row")
                    if let file = paycheck.sourceFileName?.nonEmpty {
                        Button { openFile(paycheck) } label: {
                            Label(URL(fileURLWithPath: file).lastPathComponent, systemImage: "doc")
                                .font(.appCaption)
                                .foregroundStyle(Color.forestPrimary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(openLabel(file))
                    }
                }
                .listRowBackground(Color.forestCard)
                .swipeActions {
                    Button(role: .destructive) { delete(paycheck) } label: {
                        Label("action.delete", systemImage: "trash")
                    }
                }
            }

            if paychecks.isEmpty {
                EmptyStateView(
                    systemImage: "dollarsign.circle",
                    title: "paycheck.empty.title",
                    message: "paycheck.empty.message",
                    actionTitle: "paycheck.add",
                    action: { isAdding = true },
                    actionIdentifier: "qa.paycheck.add"
                )
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .forestBackground()
        .navigationTitle("screen.paycheck")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { isAdding = true } label: {
                    Label("paycheck.add", systemImage: "plus")
                }
                .accessibilityLabel("paycheck.add")
                .accessibilityIdentifier("qa.paycheck.add")
            }
        }
        .sheet(isPresented: $isAdding) {
            PaycheckEditorView(paycheck: nil)
        }
        .sheet(item: $editing) { paycheck in
            PaycheckEditorView(paycheck: paycheck)
        }
        .sheet(item: $preview) { item in
            PaycheckQuickLook(url: item.url)
        }
        .alert(
            "error.title",
            isPresented: .isPresented($errorMessage),
            actions: { Button("action.ok") {} },
            message: { Text(errorMessage ?? "") }
        )
    }

    private func row(_ paycheck: Paycheck) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(paycheck.company ?? String(localized: "paycheck.untitled"))
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
                Text(
                    DateUtils.mediumDate(paycheck.date)
                        + " · "
                        + String(localized: "analytics.weekTick \(paycheck.weekNumber)")
                )
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            Spacer()
            Text(Formatters.moneyPrecise(paycheck.amount))
                .font(.appNumber)
                .foregroundStyle(Color.forestPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private func openLabel(_ file: String) -> String {
        let name = URL(fileURLWithPath: file).lastPathComponent
        return String(localized: "paycheck.open") + ": " + name
    }

    private func openFile(_ paycheck: Paycheck) {
        guard let name = paycheck.sourceFileName,
              let url = MediaStore(scope: appState.persistence.scope).receiptFile(relativePath: name)
        else {
            errorMessage = String(localized: "paycheck.file.missing")
            editing = paycheck
            return
        }
        preview = PaycheckPreview(url: url)
    }

    private func delete(_ paycheck: Paycheck) {
        let repository = appState.financeRepository()
        do {
            try repository.delete(paycheck)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Add or edit one settlement.
struct PaycheckEditorView: View {

    let paycheck: Paycheck?

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var amount: Double
    @State private var gross: Double
    @State private var date: Date
    @State private var company: String
    @State private var driverName: String
    @State private var notes: String
    @State private var rawText: String?
    @State private var sourceFileName: String?
    @State private var pendingImage: UIImage?
    @State private var scanMessage: String?
    @State private var isScanning = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var preview: PaycheckPreview?
    @FocusState private var focus: String?

    private var focusBinding: Binding<String?> {
        Binding(get: { focus }, set: { focus = $0 })
    }

    init(paycheck: Paycheck?, textSeed: String? = nil, sourceSeed: String? = nil) {
        self.paycheck = paycheck
        let parsed = textSeed.flatMap { PaycheckTextParser.parse($0) }
        _amount = State(initialValue: paycheck?.amount ?? parsed?.netAmount ?? 0)
        _gross = State(initialValue: paycheck?.grossAmount ?? 0)
        _date = State(initialValue: paycheck?.date ?? Date())
        _company = State(initialValue: paycheck?.company ?? "")
        _driverName = State(initialValue: paycheck?.driverName ?? "")
        _notes = State(initialValue: paycheck?.notes ?? "")
        _sourceFileName = State(initialValue: paycheck?.sourceFileName ?? sourceSeed)
        _rawText = State(initialValue: paycheck?.rawText ?? textSeed)
    }

    var body: some View {
        NavigationStack {
            FocusedForm(focus: $focus) {
                Section("paycheck.file") {
                    Text("paycheck.file.hint")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                    Text("paycheck.telegram.hint")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                    ReceiptCaptureButtons { image in
                        Task { await recognize(image) }
                    }
                    if let sourceFileName, !sourceFileName.isEmpty {
                        Button { openSavedFile() } label: {
                            Label(URL(fileURLWithPath: sourceFileName).lastPathComponent, systemImage: "doc")
                        }
                        .accessibilityLabel("paycheck.open")
                    }
                    if isScanning { ProgressView("paycheck.parsing") }
                    if let scanMessage {
                        Text(scanMessage)
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                SoftNumberField(title: "paycheck.amount", value: $amount, fieldID: "qa.paycheck.amount")
                SoftNumberField(title: "paycheck.gross", value: $gross, fieldID: "qa.paycheck.gross")
                DatePicker("paycheck.date", selection: $date, displayedComponents: .date)
                SoftTextField(
                    title: "paycheck.driver",
                    text: $driverName,
                    autocapitalization: .words,
                    fieldID: "qa.paycheck.driver"
                )
                SoftTextField(title: "paycheck.company", text: $company, fieldID: "qa.paycheck.company")
                SoftTextField(title: "paycheck.notes", text: $notes, fieldID: "qa.paycheck.notes")
                    .keyboardFocus(KeyboardField.paycheckNotes, in: focusBinding)
            }
            .navigationTitle(paycheck == nil ? "paycheck.add" : "paycheck.edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                        .disabled(isSaving || PaycheckSalaryFields.validate(netText: String(amount)) != nil)
                        .accessibilityIdentifier("qa.form.save")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
            .sheet(item: $preview) { item in
                PaycheckQuickLook(url: item.url)
            }
            .alert(
                "error.title",
                isPresented: .isPresented($errorMessage),
                actions: { Button("action.ok") {} },
                message: { Text(errorMessage ?? "") }
            )
        }
    }

    private func openSavedFile() {
        guard let sourceFileName,
              let url = MediaStore(scope: appState.persistence.scope).receiptFile(relativePath: sourceFileName)
        else {
            errorMessage = String(localized: "paycheck.file.missing")
            return
        }
        preview = PaycheckPreview(url: url)
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        guard PaycheckSalaryFields.validate(netText: String(amount)) == nil else {
            errorMessage = String(localized: "paycheck.error.net")
            return
        }
        let repository = appState.financeRepository()
        let grossValue = gross > 0 ? gross : nil
        do {
            if let paycheck {
                try repository.update(
                    paycheck,
                    amount: amount,
                    date: date,
                    company: company,
                    notes: notes,
                    grossAmount: grossValue,
                    driverName: driverName,
                    rawText: rawText,
                    sourceFileName: sourceFileName
                )
            } else {
                try repository.addPaycheck(
                    amount: amount,
                    date: date,
                    company: company,
                    notes: notes,
                    grossAmount: grossValue,
                    driverName: driverName,
                    rawText: rawText,
                    sourceFileName: sourceFileName
                )
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func recognize(_ image: UIImage) async {
        isScanning = true
        scanMessage = nil
        pendingImage = image
        let recognition = await OCRService.recognizeText(in: image)
        isScanning = false
        guard let text = recognition?.text, !text.isEmpty else {
            scanMessage = String(localized: "paycheck.file.failed")
            return
        }
        rawText = text
        let name = "paycheck-\(UUID().uuidString.prefix(8)).jpg"
        guard let parsed = PaycheckTextParser.parse(text, fileName: name) else {
            scanMessage = String(localized: "paycheck.file.none")
            return
        }
        amount = parsed.netAmount
        if let grossAmount = parsed.grossAmount { gross = grossAmount }
        if let driver = parsed.driverName { driverName = driver }
        if let iso = parsed.weekEndDate ?? parsed.weekStartDate, let parsedDate = Self.date(fromISO: iso) {
            date = parsedDate
        }
        sourceFileName = name
        if let pendingImage {
            sourceFileName = (try? MediaStore(scope: appState.persistence.scope).saveJPEG(pendingImage)) ?? name
        }
        scanMessage = parsed.confidence == "high"
            ? String(localized: "paycheck.file.parsed")
            : String(localized: "paycheck.file.mismatch")
    }

    private static func date(fromISO iso: String) -> Date? {
        let pieces = iso.split(separator: "-").compactMap { Int($0) }
        guard pieces.count == 3 else { return nil }
        var components = DateComponents()
        components.year = pieces[0]
        components.month = pieces[1]
        components.day = pieces[2]
        return Calendar.current.date(from: components)
    }
}

struct PaycheckPreview: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// Opens a saved settlement photo or PDF.
struct PaycheckQuickLook: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

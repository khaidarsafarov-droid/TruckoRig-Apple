import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit

/// Add or edit one settlement. The same fields on Android: net, gross, deductions, miles, pay date,
/// settlement date, company, driver, notes and the statement file.
struct PaycheckEditorView: View {

    let paycheck: Paycheck?
    var onSaved: (() -> Void)? = nil

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var amount: Double
    @State private var gross: Double
    @State private var deductions: Double
    @State private var miles: Double
    @State private var date: Date
    @State private var hasSettlementDate: Bool
    @State private var settlementDate: Date
    @State private var company: String
    @State private var driverName: String
    @State private var notes: String
    @State private var rawText: String?
    @State private var sourceFileName: String?
    @State private var scanMessage: String?
    @State private var isScanning = false
    @State private var isSaving = false
    @State private var isImportingFile = false
    @State private var isScanningDocument = false
    @State private var duplicates: [Paycheck] = []
    @State private var errorMessage: String?
    @State private var preview: PaycheckPreview?
    @State private var isAskingToDiscard = false
    /// The form as it opened (including values parsed from a shared statement).
    @State private var baseline: Snapshot?
    @FocusState private var focus: String?

    private var focusBinding: Binding<String?> {
        Binding(get: { focus }, set: { focus = $0 })
    }

    init(
        paycheck: Paycheck?,
        textSeed: String? = nil,
        sourceSeed: String? = nil,
        dateSeed: Date? = nil,
        onSaved: (() -> Void)? = nil
    ) {
        self.paycheck = paycheck
        self.onSaved = onSaved
        let parsed = paycheck == nil ? textSeed.flatMap { PaycheckTextParser.parse($0, fileName: sourceSeed) } : nil
        let seed = parsed.map(PaycheckStatementFields.init)
        _amount = State(initialValue: paycheck?.amount ?? seed?.net ?? 0)
        _gross = State(initialValue: paycheck?.grossAmount ?? seed?.gross ?? 0)
        _deductions = State(initialValue: paycheck?.deductions ?? seed?.deductions ?? 0)
        _miles = State(initialValue: paycheck?.miles ?? seed?.miles ?? 0)
        _date = State(initialValue: paycheck?.date ?? seed?.payDate ?? dateSeed ?? Date())
        let settlement = paycheck?.settlementDate ?? seed?.settlementDate
        _hasSettlementDate = State(initialValue: settlement != nil)
        _settlementDate = State(initialValue: settlement ?? Date())
        _company = State(initialValue: paycheck?.company ?? seed?.company ?? "")
        _driverName = State(initialValue: paycheck?.driverName ?? seed?.driverName ?? "")
        _notes = State(initialValue: paycheck?.notes ?? "")
        _sourceFileName = State(initialValue: paycheck?.sourceFileName ?? sourceSeed)
        _rawText = State(initialValue: paycheck?.rawText ?? textSeed)
    }

    var body: some View {
        NavigationStack {
            FocusedForm(focus: $focus) {
                statementSection
                Section("paycheck.section.pay") {
                    SoftNumberField(title: "paycheck.amount", value: $amount, money: true)
                    SoftNumberField(title: "paycheck.gross", value: $gross, money: true)
                    SoftNumberField(title: "paycheck.deductions", value: $deductions, money: true)
                    SoftNumberField(title: "paycheck.miles", value: $miles)
                    if let perMile = PaycheckLedger.netPerMile(net: amount, miles: miles), amount > 0 {
                        Text("paycheck.netPerMile.value \(Formatters.ratePerMile(perMile))")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                Section("paycheck.section.details") {
                    DatePicker("paycheck.date", selection: $date, displayedComponents: .date)
                    Toggle("paycheck.settlementDate", isOn: $hasSettlementDate)
                        .tint(Color.forestPrimary)
                    if hasSettlementDate {
                        DatePicker(
                            "paycheck.settlementDate.pick",
                            selection: $settlementDate,
                            displayedComponents: .date
                        )
                    }
                    SoftTextField(title: "paycheck.company", text: $company, autocapitalization: .words)
                    SoftTextField(title: "paycheck.driver", text: $driverName, autocapitalization: .words)
                    SoftTextField(title: "paycheck.notes", text: $notes)
                        .keyboardFocus(KeyboardField.paycheckNotes, in: focusBinding)
                }
            }
            .navigationTitle(paycheck == nil ? "paycheck.add" : "paycheck.edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                        .disabled(isSaving || PaycheckSalaryFields.validate(netText: String(amount)) != nil)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        if isDirty { isAskingToDiscard = true } else { dismiss() }
                    }
                }
            }
            .discardChangesGuard(isDirty: isDirty, isAsking: $isAskingToDiscard) { dismiss() }
            .sheet(item: $preview) { item in
                PaycheckQuickLookSheet(url: item.url)
            }
            .fullScreenCover(isPresented: $isScanningDocument) {
                DocumentScanner { pages in
                    Task { await recognizeScan(pages) }
                }
                .ignoresSafeArea()
            }
            .fileImporter(
                isPresented: $isImportingFile,
                allowedContentTypes: [.pdf, .image],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task { await importFile(url) }
                }
            }
            .confirmationDialog(
                "paycheck.duplicate.title",
                isPresented: Binding(get: { !duplicates.isEmpty }, set: { if !$0 { duplicates = [] } }),
                titleVisibility: .visible
            ) {
                Button("paycheck.duplicate.add") { commit(replacing: []) }
                Button("paycheck.duplicate.replace", role: .destructive) { commit(replacing: duplicates) }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("paycheck.duplicate.message")
            }
            .alert(
                "error.title",
                isPresented: .isPresented($errorMessage),
                actions: { Button("action.ok") {} },
                message: { Text(errorMessage ?? "") }
            )
            .onAppear {
                if baseline == nil { baseline = snapshot }
            }
            .task { await recognizeSeedImageIfNeeded() }
        }
    }

    /// Everything the driver can change on the paycheck form, including an attached statement.
    private struct Snapshot: Equatable {
        var amount: Double
        var gross: Double
        var deductions: Double
        var miles: Double
        var day: Date
        var hasSettlementDate: Bool
        var settlementDay: Date
        var company: String
        var driverName: String
        var notes: String
        var rawText: String?
        var sourceFileName: String?
    }

    private var snapshot: Snapshot {
        Snapshot(
            amount: amount,
            gross: gross,
            deductions: deductions,
            miles: miles,
            day: Calendar.current.startOfDay(for: date),
            hasSettlementDate: hasSettlementDate,
            settlementDay: Calendar.current.startOfDay(for: settlementDate),
            company: company,
            driverName: driverName,
            notes: notes,
            rawText: rawText,
            sourceFileName: sourceFileName
        )
    }

    private var isDirty: Bool {
        guard let baseline else { return false }
        return snapshot != baseline
    }

    private var statementSection: some View {
        Section("paycheck.file") {
            Text("paycheck.file.hint")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            ReceiptCaptureButtons { image in
                Task { await recognize(image) }
            }
            HStack(spacing: Spacing.standard) {
                Button { isImportingFile = true } label: {
                    Label("paycheck.file.pdf", systemImage: "doc.badge.plus")
                }
                if VNDocumentCameraViewController.isSupported {
                    Button { isScanningDocument = true } label: {
                        Label("paycheck.file.scan", systemImage: "doc.viewfinder")
                    }
                }
            }
            .font(.appCaptionMedium)
            .buttonStyle(.borderless)
            if let sourceFileName, !sourceFileName.isEmpty {
                Button { openSavedFile() } label: {
                    Label(URL(fileURLWithPath: sourceFileName).lastPathComponent, systemImage: "doc")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("paycheck.open")
            }
            if isScanning { ProgressView("paycheck.parsing") }
            if let scanMessage {
                Text(scanMessage)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
    }

    // MARK: - Save

    private var input: FinanceRepository.PaycheckInput {
        FinanceRepository.PaycheckInput(
            amount: amount,
            date: date,
            company: company,
            notes: notes,
            grossAmount: gross,
            driverName: driverName,
            rawText: rawText,
            sourceFileName: sourceFileName,
            deductions: deductions,
            miles: miles,
            settlementDate: hasSettlementDate ? settlementDate : nil
        )
    }

    /// Pay week this save lands in. An edit that keeps the date keeps the stored week.
    private var targetWeek: WeekRef {
        if let paycheck, paycheck.date == date, paycheck.weekNumber > 0 { return paycheck.weekRef }
        return appState.settings.truckingWeek.week(for: date)
    }

    private func save() {
        guard !isSaving else { return }
        guard PaycheckSalaryFields.validate(netText: String(amount)) == nil else {
            errorMessage = String(localized: "paycheck.error.net")
            return
        }
        let others = appState.catalog.paychecks
        let ids = Set(
            PaycheckLedger.duplicates(of: targetWeek, excluding: paycheck?.id.uuidString, in: others.map(\.figures))
                .map(\.id)
        )
        if !ids.isEmpty {
            duplicates = others.filter { ids.contains($0.id.uuidString) }
            return
        }
        commit(replacing: [])
    }

    private func commit(replacing: [Paycheck]) {
        isSaving = true
        defer { isSaving = false }
        let repository = appState.financeRepository()
        do {
            if let paycheck {
                try repository.update(paycheck, with: input, replacing: replacing)
            } else {
                try repository.addPaycheck(input, replacing: replacing)
            }
            duplicates = []
            onSaved?()
            if onSaved != nil { appState.noteCabinWin(.imported) }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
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

    // MARK: - Statement import

    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif"]

    private func recognize(_ image: UIImage) async {
        let saved = try? MediaStore(scope: appState.persistence.scope).saveJPEG(image)
        await recognize(images: [image], savedAs: saved)
    }

    private func recognizeScan(_ pages: [UIImage]) async {
        guard !pages.isEmpty else { return }
        let data = ScanPDFWriter.pdf(from: pages)
        let saved = try? MediaStore(scope: appState.persistence.scope)
            .writeReceipt(data: data, fileName: "paycheck_\(UUID().uuidString).pdf")
        await recognize(images: pages, savedAs: saved)
    }

    private func recognize(images: [UIImage], savedAs saved: String?) async {
        isScanning = true
        scanMessage = nil
        var texts: [String] = []
        for image in images {
            if let text = await OCRService.recognizeText(in: image)?.text, !text.isEmpty {
                texts.append(text)
            }
        }
        isScanning = false
        if let saved { sourceFileName = saved }
        apply(text: texts.joined(separator: "\n"), fileName: saved)
    }

    /// PDF or image from Files. A PDF keeps its own text; a scanned PDF falls back to OCR of all its pages.
    private func importFile(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            scanMessage = String(localized: "paycheck.file.failed")
            return
        }
        let ext = url.pathExtension.lowercased()
        if ext != "pdf", let image = UIImage(data: data) {
            await recognize(image)
            return
        }
        let store = MediaStore(scope: appState.persistence.scope)
        guard let saved = try? store.writeReceipt(data: data, fileName: "paycheck_\(UUID().uuidString).pdf") else {
            scanMessage = String(localized: "paycheck.file.failed")
            return
        }
        sourceFileName = saved
        let text = PDFDocument(data: data)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !text.isEmpty {
            apply(text: text, fileName: url.lastPathComponent)
            return
        }
        // Image-only PDF: OCR every page (first eight plus the last), not just page one.
        let pages = ScanPDFWriter.ocrPageImages(data: data)
        if !pages.isEmpty {
            await recognize(images: pages, savedAs: saved)
        } else {
            scanMessage = String(localized: "paycheck.file.failed")
        }
    }

    /// A photo opened from another app arrives without usable text. Read it once when the sheet opens.
    private func recognizeSeedImageIfNeeded() async {
        guard paycheck == nil, let source = sourceFileName,
              Self.imageExtensions.contains(URL(fileURLWithPath: source).pathExtension.lowercased()),
              PaycheckTextParser.parse(rawText ?? "", fileName: source) == nil,
              let image = MediaStore(scope: appState.persistence.scope).receiptImage(relativePath: source)
        else { return }
        await recognize(images: [image], savedAs: nil)
    }

    /// Fills the form from statement text. A new statement replaces the old figures; it never keeps
    /// a stale gross, deduction or mileage from the previous file.
    private func apply(text: String, fileName: String?) {
        guard !text.isEmpty else {
            scanMessage = String(localized: "paycheck.file.failed")
            return
        }
        rawText = text
        guard let parsed = PaycheckTextParser.parse(text, fileName: fileName) else {
            scanMessage = String(localized: "paycheck.file.none")
            return
        }
        let fields = PaycheckStatementFields(parsed)
        amount = fields.net
        gross = fields.gross ?? 0
        deductions = fields.deductions ?? 0
        miles = fields.miles ?? 0
        if let payDate = fields.payDate { date = payDate }
        hasSettlementDate = fields.settlementDate != nil
        if let settlement = fields.settlementDate { settlementDate = settlement }
        if let parsedCompany = fields.company { company = parsedCompany }
        if let driver = fields.driverName { driverName = driver }
        scanMessage = parsed.confidence == "high"
            ? String(localized: "paycheck.file.parsed")
            : String(localized: "paycheck.file.mismatch")
    }
}

/// Parser output in the editor's terms. The pay date is the statement period end, so the paycheck
/// lands in the week it pays for; the printed settlement date is kept on its own.
struct PaycheckStatementFields {
    var net: Double
    var gross: Double?
    var deductions: Double?
    var miles: Double?
    var payDate: Date?
    var settlementDate: Date?
    var company: String?
    var driverName: String?

    init(_ parsed: PaycheckParseResult) {
        net = parsed.netAmount
        gross = parsed.grossAmount
        deductions = parsed.deductionsAmount
        miles = parsed.miles
        let periodDay = (parsed.weekEndDate ?? parsed.weekStartDate).flatMap { PaycheckDates.day(fromISO: $0) }
        settlementDate = parsed.settlementDate.flatMap { PaycheckDates.day(fromISO: $0) }
        payDate = periodDay ?? settlementDate
        company = parsed.company
        driverName = parsed.driverName
    }
}

import SwiftUI
import UIKit

/// Federal estimate from the shared `TaxEngine` (Int64 cents, same vectors as Android): income by
/// driver type, deductions from `FinanceMetrics`, per diem by date overlap at the IRS rate of each day.
struct TaxTrackerView: View {

    @Environment(AppState.self) private var appState
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var month = Calendar.current.component(.month, from: Date())
    @State private var exportURL: ExportedBackup?
    @State private var pdfPreview: PDFPreviewItem?
    @State private var exportFormat: TaxExportFormat = .excel
    @State private var isChoosingExport = false
    @State private var isChoosingProfile = false
    @State private var isRecordingPayment = false
    @State private var isEditingPerDiem = false
    @State private var isExporting = false
    @State private var exportMessage: String?
    @State private var sendAll = true
    @State private var sendLoads = true
    @State private var sendDiesel = true
    @State private var sendPerDiem = true
    @State private var sendMaintenance = true
    @State private var sendExpenses = true

    private var calendar: Calendar { Calendar.current }
    private var reportingWeek: TruckingWeek { appState.settings.truckingWeek }

    /// French captions only when the driver is actually in French. English and Russian
    /// keep the workbook text they already get.
    private var exportLanguage: AccountantWorkbookLanguage {
        AccountantWorkbookLanguage.resolve(
            appLanguageTag: appState.settings.language.localeIdentifier,
            preferredLanguages: Locale.preferredLanguages
        )
    }

    private var records: FinanceRecords { appState.catalog.financeRecords(week: reportingWeek) }

    /// Loads of the year by their own business date (delivery, else load date), like the estimate.
    private var loadsThisYear: [Load] {
        appState.catalog.loads.filter { FinanceRecordsBuilder.financeLoad($0).businessDate.year == year }
    }

    /// Fuel by its own fill date's year (never an instant).
    private var dieselThisYear: [Diesel] {
        appState.catalog.diesel.filter { $0.fillDate.year == year }
    }

    /// Every row of the year with its status; the accountant sheet totals only deductible rows.
    private var expensesThisYearRows: [AccountantWorkbookExpense] {
        appState.catalog.expenses
            .filter { $0.financeDate.year == year }
            .sorted { $0.dateISO < $1.dateISO }
            .map { expense in
                AccountantWorkbookExpense(
                    date: expense.dateISO,
                    description: expense.expenseDescription,
                    amount: MoneyCents(cents: expense.amountCents),
                    status: expense.reimbStatus.rawValue
                )
            }
    }

    private var overrides: PerDiemOverrideSnapshot {
        let rows = appState.catalog.perDiemOverrides
        return PerDiemOverrideSnapshot(
            included: Set(rows.filter(\.included).map(\.isoDate)),
            excluded: Set(rows.filter { !$0.included }.map(\.isoDate))
        )
    }

    /// One pass over the journal per render; every card reads this.
    private var summary: TaxYearSummary {
        TaxYearSummary.compute(
            records: records,
            loads: appState.catalog.loads.map(\.summary),
            year: year,
            profile: appState.taxSettings,
            payments: appState.catalog.taxPayments,
            overrides: overrides,
            today: Date(),
            calendar: calendar
        )
    }

    /// Soft teaser for free drivers: fuel already in the journal this year.
    private var dieselTeaser: String? {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: Date())
        let total = appState.catalog.diesel
            .filter { $0.fillDate.year == year }
            .reduce(0) { $0 + $1.totalCost }
        guard total > 0 else { return nil }
        return String(localized: "premium.teaser.tax \(USMoneyFormat.currency(total, fractionDigits: 0))")
    }

    var body: some View {
        let summary = self.summary
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.standard) {
                yearSelector
                profileChip(summary)
                if summary.result.usesLatestTable {
                    Text("tax.latestTable \(String(summary.result.tableYear)) \(String(year))")
                        .font(.appCaption)
                        .foregroundStyle(Color.brandGold)
                }
                if summary.income.missingGrossCount > 0 {
                    missingGrossBanner(summary)
                }
                if summary.summaryOnly {
                    w2Card(summary)
                } else {
                    if let plan = summary.plan {
                        QuarterlyPlanCard(
                            plan: plan,
                            onMode: setQuarterlyMode,
                            onRecord: { isRecordingPayment = true },
                            onSetPrior: { isChoosingProfile = true }
                        )
                    }
                    estimateCards(summary)
                }
                SoftButton(title: "tax.send", systemImage: "square.and.arrow.up", isLoading: isExporting) {
                    openSendSheet()
                }
                .disabled(isExporting)
                if let exportMessage {
                    Text(exportMessage)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                Text("tax.disclaimer")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            .padding(Spacing.standard)
        }
        .forestBackground()
        .premiumGated("premium.locked.tax", entry: .tax, teaser: dieselTeaser, blurred: true)
        .navigationTitle("screen.tax")
        .toolbar {
            if appState.premium.isActive {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        openSendSheet()
                    } label: {
                        if isExporting {
                            ProgressView()
                                .tint(Color.brandGold)
                        } else {
                            Label("tax.send", systemImage: "square.and.arrow.up")
                        }
                    }
                    .disabled(isExporting)
                    .accessibilityLabel("tax.send")
                }
            }
        }
        .sheet(isPresented: $isChoosingExport) {
            sendSheet
        }
        .sheet(isPresented: $isChoosingProfile) {
            TaxProfileSheet(
                inferred: summary.driverTypeInferred,
                current: summary.driverType,
                taxYear: year,
                showsQuarterly: !summary.summaryOnly
            )
        }
        .sheet(isPresented: $isRecordingPayment) {
            let current = self.summary
            RecordPaymentSheet(
                taxYear: year,
                plan: current.plan,
                payments: current.payments,
                onSave: recordPayment,
                onDelete: deletePayment
            )
        }
        .sheet(isPresented: $isEditingPerDiem) {
            perDiemSheet
        }
        .sheet(item: $exportURL) { export in
            ShareSheet(items: [WorkbookShareSource(url: export.url)])
        }
        .sheet(item: $pdfPreview) { item in
            PDFSharePreviewSheet(item: item)
        }
    }

    // MARK: - Cards

    private func money(_ cents: Int64) -> String { Formatters.moneyPrecise(Double(cents) / 100) }

    private func profileChip(_ summary: TaxYearSummary) -> some View {
        let type = TaxProfileText.short(summary.driverType)
        let filing = TaxProfileText.filing(summary.filingStatus)
        return Button {
            isChoosingProfile = true
        } label: {
            HStack(spacing: Spacing.tight) {
                Image(systemName: "person.text.rectangle")
                Text("tax.profile.chip \(type) \(filing)")
                    .font(.appBodyMedium)
                Image(systemName: "chevron.down").font(.appCaption)
            }
            .foregroundStyle(Color.brandGold)
            .padding(.horizontal, Spacing.standard)
            .frame(minHeight: 44)
            .background(Color.brandGold.opacity(0.12), in: Capsule())
            .overlay(Capsule().stroke(Color.brandGold.opacity(0.45), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("taxProfileChip")
    }

    private func missingGrossBanner(_ summary: TaxYearSummary) -> some View {
        SoftCard {
            Label {
                let net = money(summary.income.missingGrossNetCents)
                Text("tax.missingGross.title \(summary.income.missingGrossCount) \(net)")
                    .font(.appBodyMedium)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .foregroundStyle(Color.forestWarning)
            Text("tax.missingGross.body")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Toggle(isOn: Binding(
                get: { summary.allowNetFallback },
                set: { allow in
                    _ = appState.updateTaxSettings { current in
                        var next = current
                        next.allowNetFallback = allow
                        return next
                    }
                }
            )) {
                Text("tax.missingGross.toggle").font(.appBody)
            }
            .tint(Color.brandGold)
            .frame(minHeight: 44)
            if !summary.allowNetFallback {
                Text("tax.missingGross.excluded")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
    }

    private func w2Card(_ summary: TaxYearSummary) -> some View {
        SoftCard {
            Text("tax.w2.note").font(.appBody)
            Text("tax.w2.gross \(money(summary.income.paychecksGrossCents))").font(.appHeadline)
            Text("tax.w2.net \(money(summary.income.paychecksNetCents))").font(.appBody)
            Text("tax.w2.oop \(money(summary.deductions.otherExpensesCents))").font(.appBody)
            Text("tax.w2.oopHint")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
    }

    @ViewBuilder
    private func estimateCards(_ summary: TaxYearSummary) -> some View {
        let result = summary.result
        SoftCard {
            Text("tax.income").font(.appHeadline)
            Text(money(summary.income.incomeCents))
                .font(.appTitle)
                .foregroundStyle(Color.forestPrimary)
            Group {
                if summary.driverType == .ownerOperatorAuthority {
                    let gross = money(summary.income.loadGrossCents)
                    let penalties = money(summary.income.loadPenaltiesCents)
                    Text("tax.income.loads \(gross) \(penalties)")
                } else {
                    Text("tax.income.paychecks \(summary.income.paycheckCount)")
                }
            }
            .font(.appCaption)
            .foregroundStyle(Color.forestTextSecondary)
            if summary.driverType != .ownerOperatorAuthority {
                YearShiftNote(shifts: summary.yearShifts, year: summary.year)
            }
        }
        SoftCard {
            Text("tax.deductions").font(.appHeadline)
            Text("tax.diesel \(money(summary.deductions.fuelCents))")
            Text("tax.maintenance \(money(summary.deductions.maintenanceCents))")
            Text("tax.expenses \(money(summary.deductions.otherExpensesCents))")
            Text("tax.perDiem \(summary.perDiem.days) \(money(summary.perDiem.deductibleCents))")
            Text("tax.totalDeductions \(money(summary.deductions.totalCents + summary.perDiem.deductibleCents))")
                .font(.appCaptionMedium)
            Button {
                isEditingPerDiem = true
            } label: {
                Label("tax.perDiem.edit", systemImage: "calendar")
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.brandGold)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("taxEditPerDiem")
        }
        .font(.appBody)
        SoftCard {
            LabeledContent("tax.profit") { Text(money(result.scheduleCProfitCents)) }
            LabeledContent("tax.halfSe") { Text("-" + money(result.halfSeDeductionCents)) }
            let filing = TaxProfileText.filing(summary.filingStatus)
            let tableYear = String(result.tableYear)
            LabeledContent("tax.standardDeduction \(filing) \(tableYear)") {
                Text("-" + money(result.standardDeductionCents))
            }
            LabeledContent("tax.taxable") { Text(money(result.taxableIncomeCents)) }
                .font(.appHeadline)
        }
        .font(.appBody)
        SoftCard {
            LabeledContent("tax.se") { Text(money(result.seTaxCents)) }
            LabeledContent("tax.federal") { Text(money(result.federalIncomeTaxCents)) }
            LabeledContent("tax.owed") { Text(money(result.totalEstimatedTaxCents)) }
                .font(.appHeadline)
                .foregroundStyle(Color.brandGold)
        }
        .font(.appBody)
    }

    private var yearSelector: some View {
        HStack {
            Button { shiftYear(-1) } label: { Image(systemName: "chevron.left").minimumHitTarget() }
            Spacer()
            Text(String(year)).font(.appHeadline)
            Spacer()
            Button { shiftYear(1) } label: { Image(systemName: "chevron.right").minimumHitTarget() }
                .disabled(year >= calendar.component(.year, from: Date()))
        }
        .foregroundStyle(Color.forestText)
    }

    /// Per-diem calendar in a sheet (Android `PerDiemCalendarSheet`): tap a day to add or remove it.
    private var perDiemSheet: some View {
        NavigationStack {
            ScrollView {
                calendarCard(self.summary)
                    .padding(Spacing.standard)
            }
            .forestBackground()
            .navigationTitle("tax.calendar.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("tax.profile.done") { isEditingPerDiem = false }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func setQuarterlyMode(_ mode: QuarterlyMode) {
        _ = appState.updateTaxSettings { current in
            var next = current
            next.quarterlyMode = mode
            return next
        }
    }

    private func recordPayment(quarter: Int, amountCents: Int64, paidDate: FinanceDate, note: String) {
        do {
            try appState.financeRepository().recordTaxPayment(
                taxYear: year, quarter: quarter, amountCents: amountCents, paidDate: paidDate, note: note
            )
        } catch {
            exportMessage = error.localizedDescription
        }
    }

    private func deletePayment(_ id: String) {
        do {
            try appState.financeRepository().deleteTaxPayment(id: id)
        } catch {
            exportMessage = error.localizedDescription
        }
    }

    private func calendarCard(_ summary: TaxYearSummary) -> some View {
        SoftCard {
            Text("tax.calendar.title").font(.appHeadline)
            Text("tax.calendar.days \(summary.perDiem.days) \(money(summary.perDiem.deductibleCents))")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Text("tax.calendar.hint")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            monthPager
            let days = monthDays()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 8) {
                ForEach(days, id: \.self) { day in
                    if day == 0 {
                        Color.clear.frame(height: 32)
                    } else {
                        dayButton(day, summary: summary)
                    }
                }
            }
        }
    }

    private var monthPager: some View {
        HStack {
            Button { shiftMonth(-1) } label: {
                Image(systemName: "chevron.left").minimumHitTarget()
            }
            Spacer()
            Text(monthTitle).font(.appBodyMedium)
            Spacer()
            Button { shiftMonth(1) } label: {
                Image(systemName: "chevron.right").minimumHitTarget()
            }
            .disabled(isCurrentOrLaterMonth)
        }
    }

    private var monthTitle: String {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = 1
        let date = calendar.date(from: components) ?? Date()
        return DateUtils.string(date, template: "MMMM y", locale: AppLocale.locale, calendar: calendar)
    }

    private func dayButton(_ day: Int, summary: TaxYearSummary) -> some View {
        let iso = String(format: "%04d-%02d-%02d", year, month, day)
        let on = summary.perDiemDates.contains(iso)
        let future = isFuture(day)
        return Button {
            toggle(iso, summary: summary)
        } label: {
            Text("\(day)")
                .font(.appCaptionMedium)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(
                    on ? AnyShapeStyle(Color.forestPrimary) : AnyShapeStyle(Color.forestSurfaceMuted),
                    in: Circle()
                )
                .foregroundStyle(on ? Color.forestOnPrimary : (future ? Color.forestTextSecondary : Color.forestText))
                .opacity(future ? 0.45 : 1)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(future)
        .accessibilityLabel(iso)
        .accessibilityIdentifier("qa.tax.day.\(day)")
    }

    private func monthDays() -> [Int] {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = 1
        guard let start = calendar.date(from: components),
              let range = calendar.range(of: .day, in: .month, for: start)
        else { return [] }
        let weekday = calendar.component(.weekday, from: start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        return Array(repeating: 0, count: leading) + Array(range)
    }

    private func shiftYear(_ delta: Int) {
        year += delta
        if year == calendar.component(.year, from: Date()) {
            month = calendar.component(.month, from: Date())
        } else {
            month = 1
        }
    }

    /// Per diem is for days already on the road: no marking or paging into the future (Android D57).
    private func isFuture(_ day: Int) -> Bool {
        let today = calendar.dateComponents([.year, .month, .day], from: Date())
        let current = (today.year ?? 0, today.month ?? 0, today.day ?? 0)
        return (year, month, day) > current
    }

    private var isCurrentOrLaterMonth: Bool {
        let today = calendar.dateComponents([.year, .month], from: Date())
        return (year, month) >= (today.year ?? 0, today.month ?? 0)
    }

    private func shiftMonth(_ delta: Int) {
        month += delta
        if month < 1 {
            month = 12
            year -= 1
        } else if month > 12 {
            month = 1
            year += 1
        }
    }

    private func toggle(_ iso: String, summary: TaxYearSummary) {
        guard iso.count == 10, let day = Int(iso.suffix(2)), !isFuture(day) else { return }
        do {
            try appState.financeRepository().togglePerDiem(
                isoDate: iso,
                autoDates: summary.autoPerDiemDates,
                effectiveDates: summary.perDiemDates
            )
        } catch {
            exportMessage = error.localizedDescription
        }
    }

    private var sendSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text("tax.send.hint \(year)")
                        .font(.appBody)
                        .foregroundStyle(Color.forestTextSecondary)
                    Picker("tax.send.format", selection: $exportFormat) {
                        Text("tax.send.format.excel").tag(TaxExportFormat.excel)
                        Text("tax.send.format.pdf").tag(TaxExportFormat.pdf)
                    }
                    .pickerStyle(.segmented)
                    .disabled(isExporting)
                    .padding(.vertical, 4)
                    Text("tax.send.what")
                        .font(.appHeadline)
                        .padding(.top, Spacing.tight)
                    sendCheck("tax.send.all", checked: sendAll, enabled: !isExporting) {
                        // "Everything" is derived from the sections and never locks them (Android D56).
                        let turnOn = !sendAll
                        sendLoads = turnOn
                        sendDiesel = turnOn
                        sendPerDiem = turnOn
                        sendMaintenance = turnOn
                        sendExpenses = turnOn
                        syncAllFromParts()
                    }
                    sendCheck("tax.send.loads", checked: sendLoads, enabled: !isExporting) {
                        sendLoads.toggle()
                        syncAllFromParts()
                    }
                    sendCheck("tax.send.diesel", checked: sendDiesel, enabled: !isExporting) {
                        sendDiesel.toggle()
                        syncAllFromParts()
                    }
                    sendCheck("tax.send.perDiem", checked: sendPerDiem, enabled: !isExporting) {
                        sendPerDiem.toggle()
                        syncAllFromParts()
                    }
                    sendCheck("tax.send.maintenance", checked: sendMaintenance, enabled: !isExporting) {
                        sendMaintenance.toggle()
                        syncAllFromParts()
                    }
                    sendCheck("tax.send.expenses", checked: sendExpenses, enabled: !isExporting) {
                        sendExpenses.toggle()
                        syncAllFromParts()
                    }
                    if !canSend {
                        Text("tax.send.noneSelected")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestError)
                    }
                    Text("tax.send.apps")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                        .padding(.top, Spacing.standard)
                    SoftButton(
                        title: isExporting ? LocalizedStringKey("tax.send.preparing") : LocalizedStringKey("tax.send.action"),
                        isLoading: isExporting
                    ) {
                        share(sections: sendSelection)
                    }
                    .disabled(!canSend || isExporting)
                    if let exportMessage {
                        Text(exportMessage)
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                .padding(Spacing.standard)
            }
            .forestBackground()
            .navigationTitle("tax.send")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { isChoosingExport = false }
                        .disabled(isExporting)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var sendSelection: Set<AccountantExportSection> {
        if sendAll { return [.all] }
        var sections = Set<AccountantExportSection>()
        if sendLoads { sections.insert(.loads) }
        if sendDiesel { sections.insert(.diesel) }
        if sendPerDiem { sections.insert(.perDiem) }
        if sendMaintenance { sections.insert(.maintenance) }
        if sendExpenses { sections.insert(.expenses) }
        return sections
    }

    private var canSend: Bool {
        sendAll || !sendSelection.isEmpty
    }

    private func sendCheck(
        _ title: LocalizedStringKey,
        checked: Bool,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Spacing.tight) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .foregroundStyle(enabled ? Color.forestPrimary : Color.forestTextSecondary)
                Text(title)
                    .font(.appBody)
                    .foregroundStyle(enabled ? Color.forestText : Color.forestTextSecondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func syncAllFromParts() {
        sendAll = sendLoads && sendDiesel && sendPerDiem && sendMaintenance && sendExpenses
    }

    private func openSendSheet() {
        guard appState.premium.isActive else { return }
        sendAll = true
        sendLoads = true
        sendDiesel = true
        sendPerDiem = true
        sendMaintenance = true
        sendExpenses = true
        exportMessage = nil
        isChoosingExport = true
    }

    private func share(sections: Set<AccountantExportSection>) {
        isExporting = true
        let input = workbookInput()
        guard !AccountantWorkbook.isEmpty(input, sections: sections) else {
            isExporting = false
            exportMessage = String(localized: "tax.send.empty")
            return
        }
        if exportFormat == .pdf {
            let system = appState.settings.measurementSystem
            let baseName = AccountantWorkbook.fileName(year: year, sections: sections, calendar: calendar)
            let pdfName = (baseName as NSString).deletingPathExtension + ".pdf"
            let sheetTitle = String(localized: "share.pdf.tax.title \(year)")
            Task {
                let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                    Result {
                        let data = TaxAccountantPDFMapper.pdfData(
                            input: input,
                            sections: sections,
                            system: system
                        )
                        return try PDFShareFiles.write(data: data, fileName: pdfName)
                    }
                }.value
                isExporting = false
                switch result {
                case .success(let url):
                    isChoosingExport = false
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    pdfPreview = PDFPreviewItem(url: url, title: sheetTitle)
                case .failure(let error):
                    exportMessage = String(localized: "tax.export.error \(error.localizedDescription)")
                }
            }
            return
        }
        let bytes = AccountantWorkbook.data(
            input: input,
            sections: sections,
            language: exportLanguage,
            units: appState.settings.measurementSystem
        )
        let name = AccountantWorkbook.fileName(year: year, sections: sections, calendar: calendar)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            try bytes.write(to: url, options: .atomic)
            exportMessage = String(localized: "tax.export.success \(name)")
            isExporting = false
            isChoosingExport = false
            DispatchQueue.main.async {
                exportURL = ExportedBackup(url: url)
            }
        } catch {
            isExporting = false
            exportMessage = String(localized: "tax.export.error \(error.localizedDescription)")
        }
    }

    private func workbookInput() -> AccountantWorkbookInput {
        let summary = self.summary
        let prefix = String(format: "%04d-", year)
        let maintenance = appState.catalog.maintenanceArchive
            .filter { $0.serviceDate.hasPrefix(prefix) }
            .sorted { $0.serviceDate < $1.serviceDate }
            .map { entry in
                AccountantWorkbookMaintenance(
                    serviceDate: entry.serviceDate,
                    serviceName: entry.serviceName,
                    description: entry.description,
                    amount: entry.amount
                )
            }
        return AccountantWorkbookInput(
            year: year,
            loads: loadsThisYear.map(workbookLoad),
            diesel: dieselThisYear.map(workbookDiesel),
            perDiemDates: summary.perDiemDates,
            maintenance: maintenance,
            expenses: expensesThisYearRows,
            grossIncome: Double(summary.income.incomeCents) / 100,
            paychecks: AccountantWorkbookPaycheck.rows(records.paychecks, year: year),
            manualPerDiemDates: summary.manualPerDiemDates.intersection(summary.perDiemDates),
            payments: summary.payments.map {
                AccountantWorkbookPayment(
                    quarter: $0.quarter, paidDate: $0.paidDate, amountCents: $0.amountCents, note: $0.confirmationNote
                )
            },
            estimatedTaxCents: summary.summaryOnly ? nil : summary.result.totalEstimatedTaxCents,
            reconciliationNote: reconciliationNote(summary.yearShifts)
        )
    }

    /// Same lines as the note under Income, joined for the Summary sheet (Android `reconciliationNote`).
    private func reconciliationNote(_ shifts: YearShifts) -> String? {
        guard !shifts.isEmpty else { return nil }
        let shown = String(year)
        var parts: [String] = []
        if shifts.movedOutCount > 0 {
            let amount = money(shifts.movedOutCents)
            parts.append(String(localized: "tax.shift.out \(shifts.movedOutCount) \(amount) \(shown)"))
        }
        if shifts.movedInCount > 0 {
            let amount = money(shifts.movedInCents)
            parts.append(String(localized: "tax.shift.in \(shifts.movedInCount) \(amount) \(shown)"))
        }
        return parts.joined(separator: "\n")
    }

    private func workbookLoad(_ load: Load) -> AccountantWorkbookLoad {
        var summary = load.summary
        if summary.firstPickupAt == nil {
            summary.firstPickupAt = load.date
        }
        if summary.actualFinishAt == nil && summary.lastDeliveryAt == nil {
            summary.lastDeliveryAt = load.date
        }
        let days = PerDiemCalculator.uniqueOnDutyDates(
            loads: [summary],
            year: year,
            today: Date(),
            calendar: calendar
        ).count
        let route = load.route.isEmpty ? "\(load.pointA ?? "") → \(load.pointB ?? "")" : load.route
        return AccountantWorkbookLoad(
            date: DateUtils.isoDay(load.date),
            tripId: load.tripId,
            route: route,
            rate: MoneyCents.fromDollars(load.totalRate),
            miles: load.totalMiles,
            onDutyDays: days
        )
    }

    private func workbookDiesel(_ fill: Diesel) -> AccountantWorkbookDiesel {
        let ref = reportingWeek.week(for: fill.date)
        let start = reportingWeek.startDate(of: ref).map { DateUtils.isoDay($0) } ?? ""
        let end = reportingWeek.endDate(of: ref).map { DateUtils.isoDay($0) } ?? ""
        return AccountantWorkbookDiesel(
            weekNumber: ref.weekNumber,
            year: ref.year,
            weekStartDate: start,
            weekEndDate: end,
            totalAmount: MoneyCents.fromDollars(fill.totalCost),
            gallons: fill.gallons,
            pricePerGallon: fill.pricePerGallon > 0 ? fill.pricePerGallon : nil,
            discountPricePerGallon: fill.discountPricePerGallon.flatMap { $0 > 0 ? $0 : nil },
            location: fill.location ?? ""
        )
    }
}

private enum TaxExportFormat: String, CaseIterable {
    case excel
    case pdf
}

/// Share item that sets the mail subject to the workbook name, matching Android `EXTRA_SUBJECT`.
final class WorkbookShareSource: NSObject, UIActivityItemSource {
    let url: URL

    init(url: URL) {
        self.url = url
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        url
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?
    ) -> Any? {
        url
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        subjectForActivityType activityType: UIActivity.ActivityType?
    ) -> String {
        url.deletingPathExtension().lastPathComponent
    }
}

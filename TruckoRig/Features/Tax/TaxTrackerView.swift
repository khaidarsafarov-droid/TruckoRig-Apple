import SwiftUI
import UIKit

/// Quarterly tax estimate: paycheck gross, diesel, and the deductible 80% of $80 per on-duty day.
struct TaxTrackerView: View {

    @Environment(AppState.self) private var appState
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var month = Calendar.current.component(.month, from: Date())
    @State private var exportURL: ExportedBackup?
    @State private var isChoosingExport = false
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

    /// Reporting week-year, matching Android `getLoadsByWeekYearOnce`.
    private var loadsThisYear: [Load] {
        appState.catalog.loads.filter { $0.year == year }
    }

    /// Fuel by its own fill date's year (never an instant).
    private var dieselThisYear: [Diesel] {
        appState.catalog.diesel.filter { $0.fillDate.year == year }
    }

    private var maintenanceThisYear: Double {
        let prefix = String(format: "%04d-", year)
        return appState.catalog.maintenanceArchive
            .filter { $0.serviceDate.hasPrefix(prefix) }
            .reduce(0) { $0 + $1.amount.dollars }
    }

    /// Deductible other expenses: this year by business date, status `none` only.
    private var expensesThisYear: Double {
        expensesThisYearRows.filter(\.isDeductible).reduce(0) { $0 + $1.amount.dollars }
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

    private var deductionTotal: Double {
        estimate.dieselDeductions + estimate.perDiemAmount + estimate.maintenanceDeductions + estimate.otherDeductions
    }

    private var paychecksThisYear: [Paycheck] {
        appState.catalog.paychecks.filter { $0.year == year }
    }

    private var autoDates: Set<String> {
        PerDiemCalculator.uniqueOnDutyDates(
            loads: loadsThisYear.map(\.summary),
            year: year,
            today: Date(),
            calendar: calendar
        )
    }

    private var effectiveDates: Set<String> {
        let overrides = appState.catalog.perDiemOverrides
        let snapshot = PerDiemOverrideSnapshot(
            included: Set(overrides.filter(\.included).map(\.isoDate)),
            excluded: Set(overrides.filter { !$0.included }.map(\.isoDate))
        )
        return PerDiemDayOverrides.apply(autoDates: autoDates, snapshot: snapshot)
    }

    /// True when at least one paycheck this year has no gross, so the estimate counts its net amount.
    private var usesNetPay: Bool {
        paychecksThisYear.contains { ($0.grossAmount ?? 0) <= 0 }
    }

    private var estimate: TaxEstimate {
        let gross = paychecksThisYear.reduce(0) { partial, paycheck in
            let gross = paycheck.grossAmount.flatMap { $0 > 0 ? $0 : nil } ?? paycheck.amount
            return partial + gross
        }
        let diesel = dieselThisYear.reduce(0) { $0 + $1.totalCost }
        return TaxEstimate.make(
            grossIncome: gross,
            dieselDeductions: diesel,
            perDiemDays: effectiveDates.count,
            maintenanceDeductions: maintenanceThisYear,
            otherDeductions: expensesThisYear,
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
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.standard) {
                yearSelector
                if !estimate.nextQuarterLabel.isEmpty {
                    SoftCard {
                        Text("tax.nextQuarter \(estimate.nextQuarterLabel)")
                            .font(.appHeadline)
                        Group {
                            if estimate.daysUntilNextQuarter == 0 {
                                Text("tax.dueToday")
                            } else {
                                Text("tax.inDays \(estimate.daysUntilNextQuarter)")
                            }
                        }
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                SoftCard {
                    Text("tax.income").font(.appHeadline)
                    Text(Formatters.moneyPrecise(estimate.grossIncome))
                        .font(.appTitle)
                        .foregroundStyle(Color.forestPrimary)
                    if usesNetPay {
                        // Android D55: no Gross field; say honestly that take-home pay stands in for it.
                        Text("tax.income.netNote")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                SoftCard {
                    Text("tax.deductions").font(.appHeadline)
                    Text("tax.diesel \(Formatters.moneyPrecise(estimate.dieselDeductions))")
                    Text("tax.perDiem \(estimate.perDiemDays) \(Formatters.moneyPrecise(estimate.perDiemAmount))")
                    Text("tax.maintenance \(Formatters.moneyPrecise(estimate.maintenanceDeductions))")
                    Text("tax.expenses \(Formatters.moneyPrecise(estimate.otherDeductions))")
                    Text("tax.totalDeductions \(Formatters.moneyPrecise(deductionTotal))")
                        .font(.appCaptionMedium)
                }
                .font(.appBody)
                SoftCard {
                    LabeledContent("tax.taxable") { Text(Formatters.moneyPrecise(estimate.taxableIncome)) }
                    LabeledContent("tax.se") { Text(Formatters.moneyPrecise(estimate.selfEmploymentTax)) }
                    LabeledContent("tax.federal") { Text(Formatters.moneyPrecise(estimate.federalTax)) }
                    LabeledContent("tax.owed") { Text(Formatters.moneyPrecise(estimate.totalOwed)) }
                        .font(.appHeadline)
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
                calendarCard
            }
            .padding(Spacing.standard)
        }
        .forestBackground()
        .premiumGated("premium.locked.tax", entry: .tax, teaser: dieselTeaser, blurred: true)
        .navigationTitle("screen.tax")
        .toolbar {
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
        .sheet(isPresented: $isChoosingExport) {
            sendSheet
        }
        .sheet(item: $exportURL) { export in
            ShareSheet(items: [WorkbookShareSource(url: export.url)])
        }
    }

    private var yearSelector: some View {
        HStack {
            Button { shiftYear(-1) } label: { Image(systemName: "chevron.left") }
            Spacer()
            Text(String(year)).font(.appHeadline)
            Spacer()
            Button { shiftYear(1) } label: { Image(systemName: "chevron.right") }
                .disabled(year >= calendar.component(.year, from: Date()))
        }
        .foregroundStyle(Color.forestText)
    }

    private var calendarCard: some View {
        SoftCard {
            Text("tax.calendar.title").font(.appHeadline)
            Text("tax.calendar.subtitle \(effectiveDates.count) \(Int(PerDiemCalculator.dailyRate))")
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
                        dayButton(day)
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

    private func dayButton(_ day: Int) -> some View {
        let iso = String(format: "%04d-%02d-%02d", year, month, day)
        let on = effectiveDates.contains(iso)
        let future = isFuture(day)
        return Button {
            toggle(iso)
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

    private func toggle(_ iso: String) {
        guard iso.count == 10, let day = Int(iso.suffix(2)), !isFuture(day) else { return }
        do {
            try appState.financeRepository().togglePerDiem(
                isoDate: iso,
                autoDates: autoDates,
                effectiveDates: effectiveDates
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
            perDiemDates: effectiveDates,
            maintenance: maintenance,
            expenses: expensesThisYearRows,
            grossIncome: estimate.grossIncome
        )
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

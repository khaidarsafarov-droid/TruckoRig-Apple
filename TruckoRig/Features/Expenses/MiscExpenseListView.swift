import ImageIO
import SwiftUI
import UIKit

/// Other expenses: period pills, "My cost" hero, category chips, search, receipt cards,
/// soft delete with Undo, and a share menu (text free; CSV and receipts ZIP with Premium).
struct MiscExpenseListView: View {

    @Environment(AppState.self) private var appState

    @State private var period: ExpensePeriod = .month
    @State private var step = 0
    @State private var category: ExpenseCategory?
    @State private var pendingOnly = false
    @State private var search = ""
    @State private var editing: MiscExpense?
    @State private var isAdding = false
    @State private var pendingDelete: MiscExpense?
    @State private var viewer: ExpenseReceiptItem?
    @State private var shareFile: ExportedBackup?
    @State private var shareText: ExpenseShareText?
    @State private var pdfPreview: PDFPreviewItem?
    @State private var paywallEntry: PaywallEntry?
    @State private var errorMessage: String?
    @State private var isExporting = false
    private var undo: ExpenseUndoController { ExpenseUndoController.shared }

    private var today: FinanceDate { FinanceDate.of(date: Date()) }
    private var weekStart: FinanceWeekStart { appState.settings.weekStart.financeWeekStart }

    /// Everything not waiting on an Undo toast.
    private var allExpenses: [MiscExpense] {
        let hidden = undo.hiddenIDs
        return appState.catalog.expenses.filter { !hidden.contains($0.id) }
    }

    private var loadRefs: [UUID: String] {
        Dictionary(appState.catalog.loads.map { ($0.id, $0.tripId) }, uniquingKeysWith: { first, _ in first })
    }

    private func periodWindow(_ expenses: [MiscExpense]) -> FinanceWindow {
        let dates = expenses.map(\.financeDate)
        return FinanceMetrics.window(
            kind: period.kind,
            anchor: today,
            step: step,
            weekStart: weekStart,
            earliest: dates.min(),
            latest: dates.max()
        )
    }

    var body: some View {
        let expenses = allExpenses
        let window = periodWindow(expenses)
        let inPeriod = period == .all ? expenses : expenses.filter { window.contains($0.financeDate) }
        let refs = loadRefs
        let filter = ExpenseListFilter(
            window: nil,
            category: category,
            pendingOnly: pendingOnly,
            search: search
        )
        let rows = inPeriod.filter { filter.matches(filterRow($0, refs: refs)) }
        let summary = FinanceMetrics.expenseSummary(inPeriod.map(FinanceRecordsBuilder.financeExpense), nil)
        let title = ExpenseFormat.title(period, window: window, today: today)

        List {
            if expenses.isEmpty {
                EmptyStateView(
                    systemImage: "receipt",
                    title: "expense.empty.title",
                    message: "expense.empty.message",
                    actionTitle: "expense.add",
                    action: { isAdding = true }
                )
                .listRowBackground(Color.clear)
            } else {
                Section {
                    periodBar(title: title)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                Section {
                    ExpenseHeroCard(title: title, summary: summary, pendingOnly: $pendingOnly)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                Section {
                    categoryChips
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                if rows.isEmpty {
                    VStack(spacing: Spacing.tight) {
                        Text("expense.empty.period \(title)")
                            .font(.appCallout)
                            .foregroundStyle(Color.forestTextSecondary)
                        if filter.narrowsList {
                            Button("expense.filter.clear") { clearFilters() }
                                .buttonStyle(.softSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.section)
                    .listRowBackground(Color.clear)
                }

                ForEach(Array(rows.enumerated()), id: \.element.id) { index, expense in
                    Button { editing = expense } label: {
                        ExpenseCard(
                            expense: expense,
                            loadRef: expense.loadId.flatMap { refs[$0] },
                            receiptURL: media.resolveReceipt(expense.receiptFileName),
                            onOpenReceipt: { url in viewer = ExpenseReceiptItem(url: url) }
                        )
                    }
                    .buttonStyle(.borderless)
                    .cabinStagger(index: index, id: expense.id)
                    .accessibilityIdentifier("expenseRow")
                    .listRowBackground(Color.forestCard)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { pendingDelete = expense } label: {
                            Label("action.delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .forestBackground()
        .cabinEntranceScope()
        .cabinResultsReveal(id: "\(period)-\(step)-\(search)-\(category?.rawValue ?? "")-\(pendingOnly)")
        .searchable(text: $search, prompt: Text("expense.search"))
        .safeAreaInset(edge: .bottom) { bottomBar }
        .navigationTitle("screen.expenses")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                shareMenu(rows: inPeriod, summary: summary, window: window, title: title)
            }
        }
        .overlay {
            if isExporting { LoadingOverlay() }
        }
        .sheet(isPresented: $isAdding) { MiscExpenseEditor(expense: nil) }
        .sheet(item: $editing) { expense in
            MiscExpenseEditor(expense: expense, onDelete: { softDelete($0) })
        }
        .sheet(item: $viewer) { item in ExpenseReceiptViewer(item: item) }
        .sheet(item: $shareFile) { file in ShareSheet(items: [file.url]) }
        .sheet(item: $shareText) { text in ShareSheet(items: [text.text]) }
        .sheet(item: $pdfPreview) { item in PDFSharePreviewSheet(item: item) }
        .sheet(item: $paywallEntry) { entry in
            PremiumPaywallSheet(entry: entry, onClose: { paywallEntry = nil })
        }
        .confirmationDialog(
            "expense.delete.title",
            isPresented: .isPresented($pendingDelete),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { expense in
            Button("action.delete", role: .destructive) { softDelete(expense) }
            Button("action.cancel", role: .cancel) {}
        } message: { _ in
            Text("expense.delete.message")
        }
        .alert(
            "error.title",
            isPresented: .isPresented($errorMessage),
            actions: { Button("action.ok") {} },
            message: { Text(errorMessage ?? "") }
        )
    }

    private var media: MediaStore { MediaStore(scope: appState.persistence.scope) }

    private func filterRow(_ expense: MiscExpense, refs: [UUID: String]) -> ExpenseListFilter.Row {
        ExpenseListFilter.Row(
            date: expense.financeDate,
            category: expense.category,
            reimbStatus: expense.reimbStatus,
            description: expense.expenseDescription,
            categoryLabel: ExpenseFormat.label(expense.category),
            loadRef: expense.loadId.flatMap { refs[$0] },
            amountCents: expense.amountCents
        )
    }

    // MARK: - Period bar and chips

    private func periodBar(title: String) -> some View {
        VStack(spacing: Spacing.tight) {
            CabinPillPicker(
                selection: $period,
                options: ExpensePeriod.allCases.map { CabinPillOption($0, title: $0.label) },
                accessibilityName: "expense.period"
            )
            .onChange(of: period) { step = 0 }

            if period != .all {
                HStack {
                    Button { step -= 1 } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("expense.period.previous")
                    Spacer()
                    Text(title)
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestText)
                    Spacer()
                    Button { step += 1 } label: {
                        Image(systemName: "chevron.right").frame(width: 44, height: 44)
                    }
                    .disabled(step >= 0)
                    .accessibilityLabel("expense.period.next")
                }
                .foregroundStyle(Color.forestPrimary)
            }
        }
        .padding(.vertical, 4)
    }

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.tight) {
                chip(Text("expense.filter.all"), symbol: nil, selected: category == nil) { category = nil }
                ForEach(ExpenseCategory.allCases, id: \.self) { item in
                    let selected = category == item
                    chip(Text(ExpenseFormat.label(item)), symbol: ExpenseFormat.symbol(item), selected: selected) {
                        category = category == item ? nil : item
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func chip(_ text: Text, symbol: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                text
            }
            .font(.appCaptionMedium)
            .foregroundStyle(selected ? Color.forestOnPrimary : Color.forestText)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                selected ? AnyShapeStyle(Color.forestPrimary) : AnyShapeStyle(Color.forestSurfaceMuted),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func clearFilters() {
        category = nil
        pendingOnly = false
        search = ""
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        VStack(spacing: Spacing.tight) {
            if undo.pending != nil {
                HStack {
                    Text("expense.deleted")
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestText)
                    Spacer()
                    Button("expense.undo") { undo.undo() }
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestPrimary)
                        .accessibilityIdentifier("expensesUndo")
                }
                .padding(.horizontal, Spacing.standard)
                .padding(.vertical, 12)
                .background(
                    Color.forestCard,
                    in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                        .stroke(Color.forestSeparator, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack {
                Spacer()
                Button { isAdding = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.forestOnPrimary)
                        .frame(width: 56, height: 56)
                        .background(Color.forestPrimary, in: Circle())
                        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                }
                .accessibilityLabel("expense.add")
                .accessibilityIdentifier("expensesAdd")
            }
        }
        .padding(.horizontal, Spacing.standard)
        .padding(.bottom, Spacing.tight)
    }

    // MARK: - Share

    private func shareMenu(
        rows: [MiscExpense], summary: ExpenseSummary, window: FinanceWindow, title: String
    ) -> some View {
        let premium = appState.premium.isActive
        return Menu {
            Button {
                let csv = ExpenseExport.csvRows(rows, loadRefs: loadRefs)
                shareText = ExpenseShareText(text: ExpenseExport.summaryText(title: title, summary: summary, rows: csv))
            } label: {
                Label("expense.share.text", systemImage: "text.alignleft")
            }
            Button { exportPDF(rows: rows, summary: summary, window: window, title: title) } label: {
                Label("expense.share.pdf", systemImage: premium ? "doc.richtext" : "lock.fill")
            }
            .accessibilityIdentifier("expensesSharePdf")
            Button { exportFile(rows: rows, window: window, zip: false) } label: {
                Label("expense.share.csv", systemImage: premium ? "tablecells" : "lock.fill")
            }
            .accessibilityIdentifier("expensesShareCsv")
            Button { exportFile(rows: rows, window: window, zip: true) } label: {
                Label("expense.share.zip", systemImage: premium ? "doc.zipper" : "lock.fill")
            }
        } label: {
            Label("expense.share", systemImage: "square.and.arrow.up")
        }
        .disabled(rows.isEmpty)
        .accessibilityLabel("expense.share")
        .accessibilityIdentifier("expensesShare")
    }

    private func exportPDF(
        rows: [MiscExpense],
        summary: ExpenseSummary,
        window: FinanceWindow,
        title: String
    ) {
        guard appState.premium.isActive else {
            paywallEntry = .export
            return
        }
        let csvRows = ExpenseExport.csvRows(rows, loadRefs: loadRefs)
        let csvName = ExpenseRecordRules.csvFileName(kind: period.kind, window: window, today: today)
        let pdfName = (csvName as NSString).deletingPathExtension + ".pdf"
        let sheetTitle = String(localized: "share.pdf.expense.title")
        isExporting = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                Result {
                    try ExpenseExport.writePDF(title: title, summary: summary, rows: csvRows, fileName: pdfName)
                }
            }.value
            isExporting = false
            switch result {
            case .success(let url): pdfPreview = PDFPreviewItem(url: url, title: sheetTitle)
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
    }

    private func exportFile(rows: [MiscExpense], window: FinanceWindow, zip: Bool) {
        guard appState.premium.isActive else {
            paywallEntry = .export
            return
        }
        let csvRows = ExpenseExport.csvRows(rows, loadRefs: loadRefs)
        let name = ExpenseRecordRules.csvFileName(kind: period.kind, window: window, today: today)
        var receiptURLs: [Int: URL] = [:]
        if zip {
            let store = media
            for (index, expense) in rows.enumerated() {
                if let url = store.resolveReceipt(expense.receiptFileName) { receiptURLs[index] = url }
            }
        }
        isExporting = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                Result {
                    if zip {
                        return try ExpenseExport.writeZIP(rows: csvRows, receiptURLs: receiptURLs, csvName: name)
                    }
                    return try ExpenseExport.writeCSV(rows: csvRows, fileName: name)
                }
            }.value
            isExporting = false
            switch result {
            case .success(let url): shareFile = ExportedBackup(url: url)
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Delete

    private func softDelete(_ expense: MiscExpense) {
        let repository = appState.financeRepository()
        let store = media
        let catalog = appState.catalog
        undo.start(expense.id) {
            do {
                try repository.delete(expense)
            } catch {
                return
            }
            let name = expense.receiptFileName
            let shared = catalog.expenses.contains { $0.id != expense.id && $0.receiptFileName == name }
            if !shared { store.deleteReceipt(named: name) }
        }
    }
}

struct ExpenseShareText: Identifiable {
    let text: String
    var id: String { text }
}

/// "My cost" for the period in gold, total logged and entry count, and the amber pending pill.
struct ExpenseHeroCard: View {
    let title: String
    let summary: ExpenseSummary
    @Binding var pendingOnly: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text("expense.hero.myCostFor \(title)")
                .font(.appCallout)
                .foregroundStyle(Color.forestTextSecondary)
            Text(ExpenseFormat.money(summary.myCostCents))
                .font(.appNumberLarge)
                .foregroundStyle(Color.forestPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("expense.hero.total \(ExpenseFormat.money(summary.totalLoggedCents)) \(summary.entryCount)")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            if summary.pendingCents > 0 {
                Button { pendingOnly.toggle() } label: {
                    Label {
                        Text("expense.hero.pending \(ExpenseFormat.money(summary.pendingCents))")
                    } icon: {
                        Image(systemName: pendingOnly ? "checkmark.circle.fill" : "clock")
                    }
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.forestWarning)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.forestWarning.opacity(pendingOnly ? 0.28 : 0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(pendingOnly ? .isSelected : [])
            }
        }
        .padding(Spacing.standard)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: Spacing.cardLargeRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Spacing.cardLargeRadius, style: .continuous)
                .stroke(Color.forestSeparator, lineWidth: 1)
        )
    }
}

/// One expense: date and category, amount, description, load pill, status chip and receipt thumb.
struct ExpenseCard: View {
    let expense: MiscExpense
    let loadRef: String?
    let receiptURL: URL?
    let onOpenReceipt: (URL) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.tight) {
            Image(systemName: ExpenseFormat.symbol(expense.category))
                .font(.system(size: 18))
                .foregroundStyle(Color.forestPrimary)
                .frame(width: 32, height: 32)
                .background(Color.forestPrimary.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(ExpenseFormat.shortDate(expense.financeDate) + " · " + ExpenseFormat.label(expense.category))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                        .lineLimit(1)
                    Spacer()
                    Text(ExpenseFormat.money(expense.amountCents))
                        .font(.appNumber)
                        .foregroundStyle(expense.isOutOfPocket ? Color.forestPrimary : Color.forestTextSecondary)
                }
                if !expense.expenseDescription.isEmpty {
                    Text(expense.expenseDescription)
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestText)
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    if let loadRef {
                        pill(Text(loadRef), symbol: "shippingbox", tint: .forestPrimary)
                    }
                    if expense.reimbStatus != .none {
                        pill(
                            Text(ExpenseFormat.status(expense.reimbStatus)),
                            symbol: expense.reimbStatus == .pending ? "clock" : "checkmark.circle",
                            tint: ExpenseFormat.statusTint(expense.reimbStatus)
                        )
                    }
                    if expense.receiptFileName != nil && receiptURL == nil {
                        pill(Text("expense.receipt.missing"), symbol: "exclamationmark.triangle", tint: .forestWarning)
                    }
                }
            }
            if let receiptURL {
                Button { onOpenReceipt(receiptURL) } label: {
                    ExpenseReceiptThumb(url: receiptURL)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("expense.receipt.open")
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func pill(_ text: Text, symbol: String, tint: Color) -> some View {
        Label { text.lineLimit(1) } icon: { Image(systemName: symbol) }
            .font(.appCaptionMedium)
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

/// Small receipt preview decoded without loading the full image.
struct ExpenseReceiptThumb: View {
    let url: URL
    var size: CGFloat = 52

    var body: some View {
        Group {
            if let image = Self.thumbnail(url, maxPixel: size * 3) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").foregroundStyle(Color.forestTextSecondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Spacing.chipRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Spacing.chipRadius).stroke(Color.forestSeparator))
    }

    static func thumbnail(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        if url.pathExtension.lowercased() == "pdf" {
            return ScanPDFWriter.firstPageImage(at: url)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}

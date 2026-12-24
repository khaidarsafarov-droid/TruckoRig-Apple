import SwiftUI
import UIKit

/// Full-height Add/Edit sheet: amount, category, description (required only for Other), date,
/// reimbursement status, optional load, and the receipt (camera, gallery, view, share, remove).
struct MiscExpenseEditor: View {
    let expense: MiscExpense?
    /// Called with the expense after the driver confirms Delete; the list runs the Undo window.
    var onDelete: ((MiscExpense) -> Void)?
    /// Called with a newly added expense (scan -> expense links the scan to it).
    var onAdded: ((MiscExpense) -> Void)?

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var amountText: String
    @State private var category: ExpenseCategory
    @State private var descriptionText: String
    @State private var date: Date
    @State private var status: ReimbursementStatus
    @State private var loadId: UUID?
    @State private var receiptName: String?
    @State private var pendingImage: UIImage?
    @State private var pendingPDF: Data?
    @State private var viewer: ExpenseReceiptItem?
    @State private var formError: ExpenseRecordRules.FormError?
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var confirmDelete = false
    @State private var isAskingToDiscard = false
    /// The form as it opened (including a scanned receipt and its parsed values).
    @State private var baseline: Snapshot?

    init(
        expense: MiscExpense?,
        photo: UIImage? = nil,
        pdfReceipt: Data? = nil,
        onDelete: ((MiscExpense) -> Void)? = nil,
        onAdded: ((MiscExpense) -> Void)? = nil
    ) {
        self.expense = expense
        self.onDelete = onDelete
        self.onAdded = onAdded
        _pendingPDF = State(initialValue: pdfReceipt)
        _amountText = State(initialValue: expense.map { MoneyCents(cents: $0.amountCents).formatPlain() } ?? "")
        _category = State(initialValue: expense?.category ?? .other)
        _descriptionText = State(initialValue: expense?.expenseDescription ?? "")
        _date = State(initialValue: expense?.date ?? Date())
        _status = State(initialValue: expense?.reimbStatus ?? .none)
        _loadId = State(initialValue: expense?.loadId)
        _receiptName = State(initialValue: expense?.receiptFileName)
        _pendingImage = State(initialValue: photo)
    }

    /// Scan -> expense: amount, date, category and vendor read from the receipt; a lumper receipt
    /// starts as "Pending reimbursement". Every field stays editable.
    init(
        seed: ExpenseScanSeed,
        photo: UIImage?,
        pdfReceipt: Data? = nil,
        onAdded: ((MiscExpense) -> Void)?
    ) {
        self.init(expense: nil, photo: photo, pdfReceipt: pdfReceipt)
        self.onAdded = onAdded
        _amountText = State(initialValue: seed.totalCents.map { MoneyCents(cents: $0).formatPlain() } ?? "")
        _category = State(initialValue: ExpenseCategory(raw: seed.categoryKey))
        _descriptionText = State(initialValue: seed.vendor ?? "")
        _date = State(initialValue: seed.date.flatMap { FinanceDate(iso: $0)?.noon() } ?? Date())
        _status = State(initialValue: seed.reimbursable ? .pending : .none)
    }

    private var media: MediaStore { MediaStore(scope: appState.persistence.scope) }

    /// Loads to attach: the newest 40 plus the one already linked.
    private var loadChoices: [Load] {
        let sorted = appState.catalog.loads.filter { !$0.isCancelled }.sorted { $0.date > $1.date }
        var choices = Array(sorted.prefix(40))
        if let loadId, !choices.contains(where: { $0.id == loadId }),
           let linked = appState.catalog.loads.first(where: { $0.id == loadId }) {
            choices.insert(linked, at: 0)
        }
        return choices
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("expense.amount", text: $amountText, prompt: Text("expense.amount.placeholder"))
                        .keyboardType(.decimalPad)
                        .font(.appNumber)
                        .accessibilityIdentifier("expenseEditorAmount")
                    if formError == .amount {
                        errorText("expense.error.amount")
                    }
                }

                Section("expense.category") {
                    categoryGrid
                    if category == .supplies {
                        Text("expense.category.suppliesHint")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }

                Section {
                    TextField(
                        category == .other
                            ? LocalizedStringKey("expense.description.required")
                            : LocalizedStringKey("expense.description"),
                        text: $descriptionText,
                        prompt: Text("expense.description.hint"),
                        axis: .vertical
                    )
                    .lineLimit(1...4)
                    if formError == .description {
                        errorText("expense.error.description")
                    }
                    DatePicker("expense.date", selection: $date, displayedComponents: .date)
                }

                Section("expense.status") {
                    CabinPillPicker(
                        selection: $status,
                        options: ReimbursementStatus.allCases.map {
                            CabinPillOption($0, verbatim: ExpenseFormat.status($0))
                        },
                        accessibilityName: "expense.status"
                    )
                    Text("expense.status.hint")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }

                Section("expense.load") {
                    Picker("expense.load.attach", selection: $loadId) {
                        Text("expense.load.none").tag(UUID?.none)
                        ForEach(loadChoices) { load in
                            Text(load.tripId + " · " + DateUtils.mediumDate(load.date)).tag(UUID?.some(load.id))
                        }
                    }
                }

                receiptSection

                if let errorMessage {
                    Text(errorMessage).font(.appCaption).foregroundStyle(Color.forestError)
                }

                if expense != nil, onDelete != nil {
                    Section {
                        Button("expense.delete", role: .destructive) { confirmDelete = true }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .forestBackground()
            .navigationTitle(expense == nil ? "expense.add" : "expense.edit")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDismissable()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                        .disabled(isSaving)
                        .accessibilityIdentifier("expenseEditorSave")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        if isDirty { isAskingToDiscard = true } else { dismiss() }
                    }
                }
            }
            .discardChangesGuard(isDirty: isDirty, isAsking: $isAskingToDiscard) { dismiss() }
            .onAppear {
                if baseline == nil { baseline = snapshot }
            }
            .sheet(item: $viewer) { item in ExpenseReceiptViewer(item: item) }
            .confirmationDialog("expense.delete.title", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("action.delete", role: .destructive) {
                    guard let expense else { return }
                    dismiss()
                    onDelete?(expense)
                }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("expense.delete.message")
            }
        }
        .presentationDetents([.large])
    }

    /// Everything the driver can change on the expense form, including the receipt.
    private struct Snapshot: Equatable {
        var amountText: String
        var category: ExpenseCategory
        var descriptionText: String
        var day: Date
        var status: ReimbursementStatus
        var loadId: UUID?
        var receiptName: String?
        var pendingImage: ObjectIdentifier?
        var pendingPDF: Data?
    }

    private var snapshot: Snapshot {
        Snapshot(
            amountText: amountText,
            category: category,
            descriptionText: descriptionText,
            day: Calendar.current.startOfDay(for: date),
            status: status,
            loadId: loadId,
            receiptName: receiptName,
            pendingImage: pendingImage.map(ObjectIdentifier.init),
            pendingPDF: pendingPDF
        )
    }

    private var isDirty: Bool {
        guard let baseline else { return false }
        return snapshot != baseline
    }

    private func errorText(_ key: LocalizedStringKey) -> some View {
        Text(key).font(.appCaption).foregroundStyle(Color.forestError)
    }

    private var categoryGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(ExpenseCategory.allCases, id: \.self) { item in
                let selected = item == category
                Button { category = item } label: {
                    VStack(spacing: 4) {
                        Image(systemName: ExpenseFormat.symbol(item))
                            .font(.system(size: 18))
                        Text(ExpenseFormat.label(item))
                            .font(.appCaption)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(selected ? Color.forestOnPrimary : Color.forestText)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(
                        selected ? AnyShapeStyle(Color.forestPrimary) : AnyShapeStyle(Color.forestSurfaceMuted),
                        in: RoundedRectangle(cornerRadius: Spacing.chipRadius, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("expenseCategory_\(item.rawValue)")
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Receipt

    @ViewBuilder
    private var receiptSection: some View {
        let storedURL = media.resolveReceipt(receiptName)
        Section("expense.receipt") {
            if let pendingImage {
                HStack {
                    Image(uiImage: pendingImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: Spacing.chipRadius))
                    Label("expense.receipt.attached", systemImage: "checkmark.circle")
                        .font(.appCaption)
                }
                Button("expense.receipt.remove", role: .destructive) {
                    self.pendingImage = nil
                    self.pendingPDF = nil
                }
            } else if let storedURL {
                HStack(spacing: Spacing.standard) {
                    Button { viewer = ExpenseReceiptItem(url: storedURL) } label: {
                        ExpenseReceiptThumb(url: storedURL, size: 64)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("expense.receipt.open")
                    VStack(alignment: .leading, spacing: 8) {
                        Button("expense.receipt.view") { viewer = ExpenseReceiptItem(url: storedURL) }
                        ShareLink(item: storedURL) {
                            Label("expense.receipt.share", systemImage: "square.and.arrow.up")
                        }
                    }
                    .font(.appCaptionMedium)
                }
                Button("expense.receipt.remove", role: .destructive) { receiptName = nil }
            } else {
                if receiptName != nil {
                    Label("expense.receipt.missing", systemImage: "exclamationmark.triangle")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestWarning)
                    Button("expense.receipt.remove", role: .destructive) { receiptName = nil }
                    Text("expense.receipt.reattach")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                } else {
                    Text("expense.receipt.hint")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                ReceiptCaptureButtons { image in pendingImage = image }
            }
        }
    }

    // MARK: - Save

    private func save() {
        guard !isSaving else { return }
        if let failure = ExpenseRecordRules.validate(
            amountText: amountText,
            category: category,
            description: descriptionText
        ) {
            formError = failure
            return
        }
        guard let cents = ExpenseRecordRules.parseAmountCents(amountText) else {
            formError = .amount
            return
        }
        formError = nil
        isSaving = true
        defer { isSaving = false }
        let store = media
        var fileName = receiptName
        do {
            if let pendingPDF {
                fileName = try store.writeReceipt(
                    data: pendingPDF,
                    fileName: "receipt_\(UUID().uuidString).pdf"
                )
                fileName = ExpenseRecordRules.receiptName(fileName) ?? fileName
            } else if let pendingImage {
                fileName = try store.saveReceiptJPEGName(pendingImage)
            }
            let draft = MiscExpenseDraft(
                amountCents: cents,
                description: descriptionText,
                date: FinanceDate.of(date: date),
                category: category,
                reimbStatus: status,
                loadId: loadId,
                receiptFileName: fileName
            )
            let repository = appState.financeRepository()
            if let expense {
                let previous = expense.receiptFileName
                try repository.update(expense, with: draft)
                let others = appState.catalog.expenses.filter { $0.id != expense.id }
                if let previous, previous != fileName, !others.contains(where: { $0.receiptFileName == previous }) {
                    store.deleteReceipt(named: previous)
                }
            } else {
                let added = try repository.addExpense(draft)
                onAdded?(added)
                if onAdded != nil { appState.noteCabinWin(.imported) }
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

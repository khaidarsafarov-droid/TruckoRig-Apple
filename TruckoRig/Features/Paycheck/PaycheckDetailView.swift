import SwiftUI

/// Read-only view of one paycheck: every field, the loads check, the statement file, Edit and Delete.
struct PaycheckDetailView: View {

    let paycheck: Paycheck
    let check: PaycheckLoadsCheck
    let onDelete: () -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var isEditing = false
    @State private var confirmDelete = false
    @State private var preview: PaycheckPreview?

    private var trucking: TruckingWeek { appState.settings.truckingWeek }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("paycheck.detail.week \(paycheck.weekNumber) \(weekRange)")
                            .font(.appCallout)
                            .foregroundStyle(Color.forestTextSecondary)
                        Text(Formatters.moneyPrecise(paycheck.amount))
                            .font(.appNumberLarge)
                            .foregroundStyle(Color.forestPrimary)
                        Text("paycheck.amount")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                .listRowBackground(Color.forestCard)

                Section("paycheck.detail.amounts") {
                    row("paycheck.gross", paycheck.grossAmount.map(Formatters.moneyPrecise))
                    row("paycheck.deductions", deductionsText)
                    row("paycheck.miles", paycheck.miles.map { Formatters.miles($0) })
                    row(
                        "paycheck.netPerMile",
                        PaycheckLedger.netPerMile(net: paycheck.amount, miles: paycheck.miles)
                            .map { Formatters.ratePerMile($0) }
                    )
                }
                .listRowBackground(Color.forestCard)

                Section("paycheck.detail.loads") {
                    loadsSection
                }
                .listRowBackground(Color.forestCard)

                Section("paycheck.detail.info") {
                    row("paycheck.date", DateUtils.mediumDate(paycheck.date))
                    row("paycheck.settlementDate", paycheck.settlementDate.map { DateUtils.mediumDate($0) })
                    row("paycheck.company", paycheck.company?.nonEmpty)
                    row("paycheck.driver", paycheck.driverName?.nonEmpty)
                    if let notes = paycheck.notes?.nonEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("paycheck.notes")
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                            Text(notes)
                                .font(.appBody)
                                .foregroundStyle(Color.forestText)
                        }
                    }
                }
                .listRowBackground(Color.forestCard)

                if let file = paycheck.sourceFileName?.nonEmpty {
                    Section("paycheck.file") {
                        fileRow(file)
                    }
                    .listRowBackground(Color.forestCard)
                }

                Section {
                    Button("paycheck.edit") { isEditing = true }
                        .buttonStyle(.softPrimary)
                        .listRowBackground(Color.clear)
                    Button("paycheck.delete", role: .destructive) { confirmDelete = true }
                        .buttonStyle(.softSecondary)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .forestBackground()
            .navigationTitle("paycheck.detail.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
            }
            .sheet(isPresented: $isEditing) {
                PaycheckEditorView(paycheck: paycheck)
            }
            .sheet(item: $preview) { item in
                PaycheckQuickLookSheet(url: item.url)
            }
            .confirmationDialog("paycheck.delete.title", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("action.delete", role: .destructive) {
                    dismiss()
                    onDelete()
                }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("paycheck.delete.message")
            }
        }
    }

    private var weekRange: String {
        PaycheckFormat.weekRange(paycheck.weekRef, trucking: trucking)
    }

    private var deductionsText: String? {
        PaycheckLedger.effectiveDeductions(paycheck.figures).map { "−" + Formatters.moneyPrecise($0) }
    }

    @ViewBuilder
    private var loadsSection: some View {
        switch check {
        case .noLoads:
            Text("paycheck.loads.none")
                .font(.appCallout)
                .foregroundStyle(Color.forestTextSecondary)
        case .noGross(let count, let total):
            row("paycheck.loads.logged", loadsSummary(count, total))
            Text("paycheck.loads.addGross")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        case .matches(let count, let total):
            row("paycheck.loads.logged", loadsSummary(count, total))
            PaycheckLoadsBadge(check: check)
        case .differs(let count, let total, let difference):
            row("paycheck.loads.logged", loadsSummary(count, total))
            PaycheckLoadsBadge(check: check)
            Text(
                difference < 0
                    ? LocalizedStringKey("paycheck.loads.hint.less")
                    : LocalizedStringKey("paycheck.loads.hint.more")
            )
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
    }

    private func loadsSummary(_ count: Int, _ total: Double) -> String {
        String(localized: "paycheck.loads.summary \(count) \(Formatters.moneyPrecise(total))")
    }

    private func row(_ title: LocalizedStringKey, _ value: String?) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(Color.forestTextSecondary)
            Spacer()
            Text(value ?? "—")
                .font(.appBodyMedium.monospacedDigit())
                .foregroundStyle(Color.forestText)
                .multilineTextAlignment(.trailing)
        }
        .font(.appBody)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func fileRow(_ file: String) -> some View {
        let name = URL(fileURLWithPath: file).lastPathComponent
        if let url = MediaStore(scope: appState.persistence.scope).receiptFile(relativePath: file) {
            Button { preview = PaycheckPreview(url: url) } label: {
                Label(name, systemImage: "doc.text.magnifyingglass")
                    .foregroundStyle(Color.forestPrimary)
            }
            .accessibilityLabel(String(localized: "paycheck.open") + ": " + name)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Label(name, systemImage: "doc")
                    .foregroundStyle(Color.forestText)
                Text("paycheck.file.notOnPhone")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
    }
}

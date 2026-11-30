import SwiftUI

/// Review before fuel rows from Excel land in the journal.
///
/// Same choices as Android `DieselImportReviewSheet`: keep what is already there and add the
/// file, or replace that diesel week.
struct DieselImportDraft: Identifiable {
    let id = UUID()
    var spreadsheet: DieselSpreadsheetImport
    var existing: [Diesel]
}

struct DieselImportSheet: View {

    let draft: DieselImportDraft
    let system: MeasurementSystem
    var onAdd: () -> Void
    var onReplace: () -> Void
    var onCancel: () -> Void

    @State private var confirmReplace = false
    @State private var editing: Diesel?

    private var comparison: DieselImportComparison {
        DieselImportMath.comparison(
            existingTotals: draft.existing.map(\.totalCost),
            existingGallons: draft.existing.map(\.gallons),
            imported: draft.spreadsheet.fills
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(weekLine)
                        .font(.appBody)
                        .foregroundStyle(Color.forestTextSecondary)
                    if let driver = draft.spreadsheet.driverName, !driver.isEmpty {
                        Text("diesel.import.driver \(driver)")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                .listRowBackground(Color.forestCard)

                Section("diesel.import.compare") {
                    compareRow(
                        "diesel.import.compare.inApp",
                        count: comparison.existingCount,
                        total: comparison.existingTotal,
                        gallons: comparison.existingGallons
                    )
                    compareRow(
                        "diesel.import.compare.file",
                        count: comparison.importedCount,
                        total: comparison.importedTotal,
                        gallons: comparison.importedGallons
                    )
                    Text(deltaLine)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                .listRowBackground(Color.forestCard)

                if !draft.existing.isEmpty {
                    Section("diesel.import.existing") {
                        ForEach(draft.existing) { fill in
                            Button { editing = fill } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    fillRow(location: fill.location, gallons: fill.gallons, total: fill.totalCost)
                                    Text("diesel.import.tapEdit")
                                        .font(.appCaption)
                                        .foregroundStyle(Color.forestTextSecondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowBackground(Color.forestCard)
                }

                Section("diesel.import.fromFile") {
                    ForEach(Array(draft.spreadsheet.fills.enumerated()), id: \.offset) { _, fill in
                        fillRow(location: fill.location, gallons: fill.gallons ?? 0, total: fill.totalAmount)
                    }
                }
                .listRowBackground(Color.forestCard)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .forestBackground()
            .navigationTitle(draft.existing.isEmpty ? "diesel.import.preview" : "diesel.import.conflict")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if draft.existing.isEmpty {
                        Button(action: onAdd) {
                            Text("diesel.import.confirm")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button(action: onAdd) {
                            Text("diesel.import.addKeep")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        Button { confirmReplace = true } label: {
                            Text("diesel.import.replace")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    }
                    Button("action.cancel", action: onCancel)
                        .frame(maxWidth: .infinity)
                }
                .padding()
                .background(Color.forestBackground)
            }
            .sheet(item: $editing) { fill in
                DieselEditorView(fill: fill)
            }
            .alert("diesel.import.replace.title", isPresented: $confirmReplace) {
                Button("diesel.import.replace.confirm", role: .destructive, action: onReplace)
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("diesel.import.replace.body \(draft.existing.count) \(draft.spreadsheet.fills.count)")
            }
        }
    }

    private var weekLine: String {
        let range = "\(draft.spreadsheet.weekStartDate) – \(draft.spreadsheet.weekEndDate)"
        return String(localized: "diesel.import.week \(range) \(draft.spreadsheet.fills.count)")
    }

    private var deltaLine: String {
        let money = Formatters.moneyPrecise(comparison.deltaTotal)
        let gallons = Formatters.gallons(comparison.deltaGallons, system: system)
        return String(localized: "diesel.import.compare.delta \(money) \(gallons)")
    }

    private func compareRow(
        _ title: String.LocalizationValue,
        count: Int,
        total: Double,
        gallons: Double
    ) -> some View {
        let money = Formatters.moneyPrecise(total)
        let volume = Formatters.gallons(gallons, system: system)
        let label = String(localized: title)
        return Text("diesel.import.compare.line \(label) \(count) \(money) \(volume)")
            .font(.appBody)
            .foregroundStyle(Color.forestText)
    }

    private func fillRow(location: String?, gallons: Double, total: Double) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(location ?? String(localized: "diesel.untitled"))
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
                Text(Formatters.gallons(gallons, system: system))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            Spacer()
            Text(Formatters.moneyPrecise(total))
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestText)
        }
    }
}

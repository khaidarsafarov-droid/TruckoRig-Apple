import SwiftUI

/// The journal screen Android opens after the driver confirms a type.
struct InboundRouteScreen: View {
    var route: InboundPresentedRoute

    var body: some View {
        switch route.kind {
        case .addLoad(let text):
            AddLoadView(initialText: text)
        case .dieselSheet(let draft):
            DieselImportRoute(draft: draft)
        case .addDiesel(let location, let receipt, let text):
            DieselEditorView(fill: nil, locationSeed: location, receiptSeed: receipt, textSeed: text)
        case .addPaycheck(let text, let source):
            PaycheckEditorView(paycheck: nil, textSeed: text, sourceSeed: source)
        case .expense(let image):
            MiscExpenseEditor(expense: nil, photo: image)
        case .maintenance:
            NavigationStack { MaintenanceListView() }
        case .gallery:
            NavigationStack { GalleryView() }
        }
    }
}

/// Spreadsheet review. Saving uses the same import the diesel journal already has.
private struct DieselImportRoute: View {
    var draft: DieselImportDraft
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        DieselImportSheet(
            draft: draft,
            system: appState.settings.measurementSystem,
            onAdd: { apply(replacing: false) },
            onReplace: { apply(replacing: true) },
            onCancel: { dismiss() }
        )
    }

    private func apply(replacing: Bool) {
        let week = appState.settings.dieselWeek
        let weekRef = WeekRef(weekNumber: draft.spreadsheet.weekNumber, year: draft.spreadsheet.year)
        let fallback = week.startDate(of: weekRef) ?? Date()
        let created = draft.spreadsheet.fills.map { fill in
            Diesel(
                gallons: fill.gallons ?? 0,
                totalCost: fill.totalAmount,
                pricePerGallon: fill.pricePerGallon ?? 0,
                location: fill.location,
                date: DieselSpreadsheetParser.transactionDate(fill.transactionDate, week: week, fallback: fallback),
                discountPricePerGallon: fill.discountPricePerGallon,
                rawText: fill.rawLine,
                sourceFileName: draft.spreadsheet.fileName
            )
        }
        try? appState.financeRepository().importDiesel(removing: replacing ? draft.existing : [], fills: created)
        dismiss()
    }
}

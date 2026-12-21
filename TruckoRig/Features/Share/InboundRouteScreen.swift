import SwiftUI

/// The journal screen Android opens after the driver confirms a type.
struct InboundRouteScreen: View {
    var route: InboundPresentedRoute
    @Environment(AppState.self) private var appState

    var body: some View {
        let onSaved: () -> Void = { appState.markInboundDone(route.contentHash) }
        switch route.kind {
        case .addLoad(let text):
            AddLoadView(initialText: text, onSaved: onSaved)
        case .dieselSheet(let draft):
            DieselImportRoute(draft: draft, onSaved: onSaved)
        case .addDiesel(let location, let receipt, let text):
            DieselEditorView(
                fill: nil,
                locationSeed: location,
                receiptSeed: receipt,
                textSeed: text,
                onSaved: onSaved
            )
        case .addPaycheck(let text, let source):
            PaycheckEditorView(paycheck: nil, textSeed: text, sourceSeed: source, onSaved: onSaved)
        case .expense(let image):
            MiscExpenseEditor(expense: nil, photo: image, onAdded: { _ in onSaved() })
        case .gallery:
            NavigationStack { GalleryView() }
        }
    }
}

/// Spreadsheet review. Saving uses the same import the diesel journal already has.
private struct DieselImportRoute: View {
    var draft: DieselImportDraft
    var onSaved: (() -> Void)? = nil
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
        if (try? appState.financeRepository().importDiesel(
            removing: replacing ? draft.existing : [],
            fills: created
        )) != nil {
            onSaved?()
            appState.noteCabinWin(.imported)
        }
        dismiss()
    }
}

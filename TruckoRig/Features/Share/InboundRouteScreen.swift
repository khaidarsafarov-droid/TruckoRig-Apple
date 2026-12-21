import SwiftUI
import UIKit

/// The journal screen opened after Auto-fill. Save on that screen is what writes the journal.
struct InboundRouteScreen: View {
    var route: InboundPresentedRoute
    @Environment(AppState.self) private var appState
    @State private var changingCategory = false

    var body: some View {
        let onSaved: () -> Void = { appState.markInboundDone(route.contentHash) }
        VStack(spacing: 0) {
            if let kind = appState.smartImportBannerKind {
                SmartImportBanner(kind: kind) {
                    changingCategory = true
                }
                .padding(.horizontal, Spacing.standard)
                .padding(.top, Spacing.tight)
            }
            destination(onSaved: onSaved)
        }
        .sheet(isPresented: $changingCategory) {
            InboundTypePicker(
                fileName: appState.smartImportFileName ?? "",
                format: appState.smartImportFormat ?? .pdf,
                suggested: appState.smartImportBannerKind,
                looksLike: appState.smartImportBannerKind
            ) { kind in
                changingCategory = false
                guard let bytes = appState.smartImportBytes,
                      let name = appState.smartImportFileName,
                      let format = appState.smartImportFormat,
                      let destination = InboundFileCatalog.destination(kind, format)
                else { return }
                appState.presentSmartImport(
                    destination,
                    bytes: bytes,
                    text: appState.smartImportText ?? "",
                    fileName: name,
                    contentHash: appState.smartImportHash,
                    detected: kind
                )
            }
        }
    }

    @ViewBuilder
    private func destination(onSaved: @escaping () -> Void) -> some View {
        switch route.kind {
        case .addLoad(let text, let source):
            AddLoadView(initialText: text, scannedSource: source, onSaved: onSaved)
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
        case .expense(let image, let pdf, let text):
            MiscExpenseEditor(
                seed: ExpenseScanSeed.from(text),
                photo: image,
                pdfReceipt: pdf,
                onAdded: { _ in onSaved() }
            )
        case .maintenance(let seed, let image, let pdf, _):
            MaintenanceInboundVisit(seed: seed, image: image, pdf: pdf, onSaved: onSaved)
        case .gallery:
            GalleryInboundSave(onSaved: {
                savePendingGallery()
                onSaved()
            })
        }
    }

    private func savePendingGallery() {
        guard let bytes = appState.pendingGalleryBytes,
              let name = appState.pendingGalleryName,
              let category = appState.pendingGalleryCategory
        else { return }
        let media = appState.mediaRepository()
        _ = try? InboundFileCommit.saveGallery(
            bytes: bytes,
            fileName: name,
            text: appState.pendingGalleryText ?? "",
            category: category,
            media: media
        )
        appState.pendingGalleryBytes = nil
        appState.pendingGalleryName = nil
        appState.pendingGalleryText = nil
        appState.pendingGalleryCategory = nil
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

/// Pre-filled shop visit. Save writes the archive row and the original PDF or photo.
private struct MaintenanceInboundVisit: View {
    var seed: MaintenanceScanSeed
    var image: UIImage?
    var pdf: Data?
    var onSaved: () -> Void
    @Environment(AppState.self) private var appState

    var body: some View {
        MaintenanceArchiveEditor(
            draft: draft,
            seedPhotos: image.map { [$0] } ?? [],
            seedPDF: pdf
        ) { entries, photos in
            let store = MediaStore(scope: appState.persistence.scope)
            var files = photos
            if let pdf { files.insert(pdf, at: 0) }
            try appState.financeRepository().addVisit(entries, photos: files, store: store)
            onSaved()
        }
    }

    private var draft: MaintenanceArchiveDraft {
        let calendar = appState.settings.truckingWeek.calendar
        let amount = seed.totalCents.map { MaintenanceArchiveDraft.formatAmount(Double($0) / 100) } ?? ""
        return MaintenanceArchiveDraft(
            serviceName: seed.vendor ?? "",
            serviceDate: seed.date ?? MaintenanceMileage.isoDay(Date(), calendar: calendar),
            lines: [MaintenanceArchiveLineDraft(amount: amount)]
        )
    }
}

/// Other / Truck: the driver still taps Save before the gallery keeps the file.
private struct GalleryInboundSave: View {
    var contentHash: String?
    var onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("share.smart.galleryHint")
                    .font(.appBody)
                    .foregroundStyle(Color.forestText)
                Button("action.save") {
                    onSaved()
                    dismiss()
                }
                .buttonStyle(GoldButtonStyle())
                Spacer()
            }
            .padding(Spacing.section)
            .forestBackground()
            .navigationTitle("screen.gallery")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
        }
    }
}

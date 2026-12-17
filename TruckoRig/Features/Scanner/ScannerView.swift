import PDFKit
import PhotosUI
import SwiftUI
import UIKit
import VisionKit

/// Document scanner. VisionKit supplies the page images; the file on disk is one PDF, named and
/// filed like Android `PDFGenerator` / `ScanRepository`.
struct ScannerView: View {

    var load: Load? = nil
    /// Starts with the photo-library page picker instead of the camera (Gallery empty state "Import").
    var opensLibrary = false

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var session: [ScanPiece] = []
    @State private var pending: ScanPiece?
    @State private var isProcessing = false
    @State private var isPresentingScanner = false
    @State private var showLibrary = false
    @State private var confirmLeave = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var shareURL: URL?
    @State private var isSharing = false
    @State private var didLaunch = false
    @State private var entry: ScanEntry?

    private var attached: Bool { load != nil }
    private var tripId: String? { load?.tripId }
    private var loadDate: String? { load?.attachmentDateISO() }
    private var loadId: String? { load?.id.uuidString }

    var body: some View {
        Group {
            if let pending {
                ScanResultView(
                    pending: pending,
                    sessionCount: session.count,
                    isAttachedToLoad: attached,
                    onCategory: { category in
                        guard self.pending?.savedToDatabase != true else { return }
                        self.pending?.category = category
                    },
                    onSave: { Task { await persist(finishAfter: attached) } },
                    onShare: { shareCurrent() },
                    onSaveToFiles: {
                        shareURL = pending.fileURL
                        isSharing = true
                        Task { await persist(finishAfter: false) }
                    },
                    onAddAnother: { presentScannerAgain() },
                    onLibrary: { showLibrary = true },
                    onClose: { closeResults() },
                    onCreateEntry: attached ? nil : { kind in Task { await createEntry(kind) } },
                    onRetake: { retakeLast() },
                    savedAmounts: savedAmounts
                )
            } else if VNDocumentCameraViewController.isSupported {
                EmptyStateView(
                    systemImage: "doc.viewfinder",
                    title: "scanner.title",
                    message: "scanner.message",
                    actionTitle: "scanner.open",
                    action: { isPresentingScanner = true }
                )
                .padding(Spacing.standard)
            } else {
                EmptyStateView(
                    systemImage: "doc.viewfinder",
                    title: "scanner.unavailable",
                    message: "scanner.unavailableMessage",
                    actionTitle: "camera.openLibrary",
                    action: { showLibrary = true }
                )
                .padding(Spacing.standard)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .forestBackground()
        .premiumGated("premium.locked.scanner", entry: .scanner)
        .navigationTitle(pending == nil ? "scanner.title" : "scanner.results")
        .navigationBarTitleDisplayMode(.inline)
        // A recognized scan stays put. Leaving is the button on the result, not Back (Android C29).
        .navigationBarBackButtonHidden(pending != nil)
        .background(ScanBackSwipe(locked: pending != nil))
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if pending == nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        discardUnsaved()
                        dismiss()
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $isPresentingScanner) {
            DocumentScanner(
                onScan: { pages in Task { await accept(pages) } },
                onCancel: {
                    if session.isEmpty { errorMessage = String(localized: "scanner.cancelled") }
                }
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showLibrary) {
            if UITestLaunch.isEnabled {
                UITestLibraryStandIn { showLibrary = false }
            } else {
                LibraryPagePicker(limit: ScanCapture.pageLimit) { images in
                    Task { await accept(images) }
                }
            }
        }
        .sheet(isPresented: $isSharing) {
            if let shareURL {
                ActivityShare(items: [shareURL])
            }
        }
        .sheet(item: $entry, onDismiss: { dismiss() }) { entry in
            switch entry.kind {
            case .load:
                AddLoadView(scannedSource: entry.source)
            case .diesel:
                DieselEditorView(fill: nil, textSeed: entry.source.text)
            case .paycheck:
                PaycheckEditorView(paycheck: nil, textSeed: entry.source.text)
            case .expense:
                MiscExpenseEditor(
                    seed: ExpenseScanSeed.from(entry.source.text),
                    photo: Self.firstPageImage(entry.source.data)
                ) { expense in
                    linkScan(entry, to: .expense, id: expense.id.uuidString)
                }
            case .maintenance:
                let calendar = appState.settings.truckingWeek.calendar
                MaintenanceArchiveEditor(draft: Self.repairDraft(entry, calendar: calendar)) { entries, photos in
                    let store = MediaStore(scope: appState.persistence.scope)
                    try appState.financeRepository().addVisit(entries, photos: photos, store: store)
                    if let createdAt = entries.first?.createdAt {
                        linkScan(entry, to: .maintenance, id: String(createdAt))
                    }
                }
            }
        }
        .loadingOverlay(isProcessing, message: "scanner.processing")
        .task {
            guard !didLaunch else { return }
            didLaunch = true
            if opensLibrary {
                showLibrary = true
            } else if VNDocumentCameraViewController.isSupported, !UITestLaunch.isEnabled {
                isPresentingScanner = true
            }
        }
        .alert(
            "error.title",
            isPresented: .isPresented($errorMessage),
            actions: { Button("action.ok") {} },
            message: { Text(errorMessage ?? "") }
        )
        .confirmationDialog("scanner.results", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("scanner.saveApp") { Task { await persist(finishAfter: true) } }
            Button("action.delete", role: .destructive) {
                discardUnsaved()
                dismiss()
            }
            Button("action.cancel", role: .cancel) {}
        }
        .alert(
            "scanner.saved",
            isPresented: .isPresented($statusMessage),
            actions: { Button("action.ok") {} },
            message: { Text(statusMessage ?? "") }
        )
    }

    private func shareCurrent() {
        Task {
            await persist(finishAfter: false)
            shareURL = pending?.fileURL
            if shareURL != nil { isSharing = true }
        }
    }

    /// Diesel totals and paycheck nets already in the journal, for the duplicate warning (Android `savedAmounts`).
    private var savedAmounts: [ReceiptKind: [SavedAmount]] {
        let catalog = appState.catalog
        return [
            .diesel: catalog.diesel.map {
                SavedAmount(
                    id: $0.id.uuidString,
                    date: $0.fillDateISO,
                    totalCents: Int64(($0.totalCost * 100).rounded())
                )
            },
            .paycheck: catalog.paychecks.map {
                SavedAmount(
                    id: $0.id.uuidString,
                    date: FinanceDate.of(date: $0.date).iso,
                    totalCents: Int64(($0.amount * 100).rounded())
                )
            },
        ]
    }

    /// Drops the last unsaved scan (and the merged PDF built from it) and reopens the scanner. Android `retakeLast`.
    private func retakeLast() {
        guard let last = session.last, !last.savedToDatabase, !isProcessing else { return }
        let store = MediaStore(scope: appState.persistence.scope)
        store.delete(fileName: last.fileName, filePath: last.filePath, kind: .scan)
        if let pending, pending.isMerged, !pending.savedToDatabase {
            store.delete(fileName: pending.fileName, filePath: pending.filePath, kind: .scan)
        }
        session.removeLast()
        pending = session.isEmpty ? nil : (try? mergeSession(store: store, timestamp: Date()))
        presentScannerAgain()
    }

    private func presentScannerAgain() {
        isPresentingScanner = false
        Task { @MainActor in isPresentingScanner = true }
    }

    private func closeResults() {
        if pending?.savedToDatabase == true {
            dismiss()
        } else {
            confirmLeave = true
        }
    }

    private func accept(_ images: [UIImage]) async {
        let pages = Array(images.prefix(ScanCapture.pageLimit))
        guard !pages.isEmpty, !isProcessing else { return }
        isProcessing = true
        defer { isProcessing = false }
        let timestamp = Date()
        var texts: [String] = []
        for page in pages {
            let recognition = await OCRService.recognizeText(in: page)
            texts.append(recognition?.text ?? "")
        }
        let ocr = ScanCapture.joinPageText(texts)
        let pdf = ScanPDFWriter.pdf(from: pages)
        guard !pdf.isEmpty else {
            errorMessage = String(localized: "scanner.error")
            return
        }
        let fields = StoredScanFields.make(
            tripId: tripId,
            loadDate: loadDate,
            timestamp: timestamp,
            fileSizeBytes: Int64(pdf.count),
            pageCount: pages.count,
            ocrText: ocr,
            loadId: loadId,
            category: nil
        )
        let store = MediaStore(scope: appState.persistence.scope)
        do {
            let url = try store.write(pdf, fileName: fields.fileName, kind: .scan)
            let piece = ScanPiece(
                fileURL: url,
                fileName: fields.fileName,
                filePath: fields.filePath,
                pageCount: pages.count,
                ocrText: ocr,
                timestamp: timestamp,
                fileSizeBytes: Int64(pdf.count),
                category: ScanDocumentCategory.fromStored(fields.category),
                savedToDatabase: false,
                isMerged: false
            )
            session.append(piece)
            pending = try mergeSession(store: store, timestamp: timestamp)
        } catch {
            errorMessage = session.isEmpty
                ? String(localized: "scanner.error")
                : String(localized: "scanner.errorKeep")
        }
    }

    private func mergeSession(store: MediaStore, timestamp: Date) throws -> ScanPiece {
        guard let only = session.first, session.count == 1 else {
            let name = ScanCapture.fileName(timestamp: timestamp, tripId: tripId, loadDate: loadDate)
            guard let destination = store.url(for: name, kind: .scan) else {
                throw MediaStoreError.encodingFailed
            }
            let previous = pending?.isMerged == true && pending?.savedToDatabase != true ? pending?.fileURL : nil
            guard ScanPDFWriter.merge(sources: session.map(\.fileURL), to: destination) else {
                throw MediaStoreError.encodingFailed
            }
            if let previous, previous != destination {
                try? FileManager.default.removeItem(at: previous)
            }
            let bytes = (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? Int64) ?? 0
            let text = ScanCapture.mergedOcrText(session.map(\.ocrText))
            let category = pending?.category ?? ScanDocumentFinder.infer(loadId: loadId, fileName: name, ocrText: text)
            return ScanPiece(
                fileURL: destination,
                fileName: name,
                filePath: ScanCapture.relativePath(fileName: name),
                pageCount: session.reduce(0) { $0 + $1.pageCount },
                ocrText: text,
                timestamp: timestamp,
                fileSizeBytes: bytes,
                category: category,
                savedToDatabase: false,
                isMerged: true
            )
        }
        return only
    }

    private func persist(finishAfter: Bool) async {
        guard var pending else { return }
        if pending.savedToDatabase {
            if finishAfter { dismiss() } else { statusMessage = String(localized: "scanner.saved") }
            return
        }
        isProcessing = true
        defer { isProcessing = false }
        let fields = StoredScanFields(
            fileName: pending.fileName,
            filePath: pending.filePath,
            timestampMillis: MediaClock.epochMillis(pending.timestamp),
            fileSizeBytes: pending.fileSizeBytes,
            pageCount: pending.pageCount,
            ocrText: pending.ocrText,
            loadId: loadId,
            category: pending.category.rawValue
        )
        let fileURL = pending.fileURL
        let data: Data
        do {
            data = try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: fileURL)
            }.value
            _ = try appState.mediaRepository().saveScan(fields: fields, pdf: data, load: load)
        } catch {
            errorMessage = String(localized: "scanner.errorKeep")
            return
        }
        pending.savedToDatabase = true
        self.pending = pending
        if finishAfter {
            dismiss()
        } else {
            statusMessage = String(localized: "scanner.saved")
        }
    }

    /// Saves the scan to Documents first, then opens the matching add screen with its text (scan -> record).
    private func createEntry(_ kind: ScanEntryKind) async {
        await persist(finishAfter: false)
        guard let saved = pending, saved.savedToDatabase else { return }
        let data = (try? Data(contentsOf: saved.fileURL)) ?? Data()
        let source = LoadSourceFile(
            data: data,
            fileExtension: "pdf",
            text: saved.ocrText,
            existingScanFileName: saved.fileName
        )
        entry = ScanEntry(kind: kind, source: source)
    }

    /// After the record is saved, the scan points at it (`scan.linkedEntityType/Id`).
    private func linkScan(_ entry: ScanEntry, to type: ScanLinkType, id: String) {
        guard let name = entry.source.existingScanFileName else { return }
        _ = try? appState.mediaRepository().link(scanFileName: name, to: type, id: id)
    }

    /// The receipt photo for an expense made from a scan: page 1 of the PDF.
    static func firstPageImage(_ data: Data) -> UIImage? {
        guard let page = PDFDocument(data: data)?.page(at: 0) else { return nil }
        let bounds = page.bounds(for: .mediaBox)
        let scale = min(2, 2_000 / max(bounds.width, bounds.height, 1))
        return page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
    }

    /// Scan -> repair: a new visit with the shop, date and total read from the invoice.
    static func repairDraft(_ entry: ScanEntry, calendar: Calendar) -> MaintenanceArchiveDraft {
        let seed = MaintenanceScanSeed.from(entry.source.text)
        let amount = seed.totalCents.map { MaintenanceArchiveDraft.formatAmount(Double($0) / 100) } ?? ""
        return MaintenanceArchiveDraft(
            serviceName: seed.vendor ?? "",
            serviceDate: seed.date ?? MaintenanceMileage.isoDay(Date(), calendar: calendar),
            lines: [MaintenanceArchiveLineDraft(amount: amount)]
        )
    }

    private func discardUnsaved() {
        let store = MediaStore(scope: appState.persistence.scope)
        for piece in session where !piece.savedToDatabase {
            store.delete(fileName: piece.fileName, filePath: piece.filePath, kind: .scan)
        }
        if let pending, pending.isMerged, !pending.savedToDatabase {
            store.delete(fileName: pending.fileName, filePath: pending.filePath, kind: .scan)
        }
        session = []
        self.pending = nil
    }
}

struct ScanPiece: Identifiable {
    let id = UUID()
    var fileURL: URL
    var fileName: String
    var filePath: String
    var pageCount: Int
    var ocrText: String
    var timestamp: Date
    var fileSizeBytes: Int64
    var category: ScanDocumentCategory
    var savedToDatabase: Bool
    var isMerged: Bool
}

/// Result step: name, pages, size, category, recognised text, then save or share.
struct ScanResultView: View {
    let pending: ScanPiece
    var sessionCount: Int
    var isAttachedToLoad: Bool
    var onCategory: (ScanDocumentCategory) -> Void
    var onSave: () -> Void
    var onShare: () -> Void
    var onSaveToFiles: () -> Void
    var onAddAnother: () -> Void
    var onLibrary: () -> Void
    var onClose: () -> Void
    /// Nil when attached to a load; otherwise turns a rate con, fuel receipt or settlement into its record.
    var onCreateEntry: ((ScanEntryKind) -> Void)? = nil
    /// "No text found": drop this scan and open the scanner again.
    var onRetake: (() -> Void)? = nil
    /// Saved diesel totals and paycheck nets for the duplicate warning.
    var savedAmounts: [ReceiptKind: [SavedAmount]] = [:]

    @State private var showText = false

    /// Re-read from the cached OCR text whenever the category chip changes.
    private var review: ScanReview? {
        let kind = ScanReview.kind(for: pending.category)
        let text = pending.ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard kind != .unknown, !text.isEmpty else { return nil }
        return ScanReview.of(ReceiptParsingEngine.read(pending.ocrText, kind: kind))
    }

    private var entryAmount: String? {
        review?.fields.first { $0.key == "totalCents" || $0.key == "netCents" }?.value
            .flatMap(Int64.init)
            .map(ScanReviewFormat.money)
    }

    private var entryKind: ScanEntryKind? {
        onCreateEntry == nil ? nil : ScanEntryKind.forCategory(pending.category)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.section) {
                SoftCard {
                    // Stage 3 polish: no raw file name, byte size or session counter (same as Android).
                    Text("scanner.pages \(pending.pageCount)")
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestText)
                    Text(PhotoMetadataDisplay.dateLine(timestamp: pending.timestamp, locale: AppLocale.locale))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                    if isAttachedToLoad && !pending.savedToDatabase {
                        Text("scanner.sendThenSave")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestPrimary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("scanner.category")
                        .font(.appHeadline)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ScanDocumentCategory.allCases, id: \.self) { category in
                                Button {
                                    onCategory(category)
                                } label: {
                                    Text(category.title)
                                        .font(.appCaptionMedium)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .foregroundStyle(pending.category == category ? Color.forestOnPrimary : Color.forestText)
                                        .background(
                                            pending.category == category
                                                ? AnyShapeStyle(Color.forestPrimary)
                                                : AnyShapeStyle(Color.forestSurfaceMuted),
                                            in: Capsule()
                                        )
                                }
                                .disabled(pending.savedToDatabase)
                            }
                        }
                    }
                }

                if let review {
                    ScanReviewCard(review: review)
                    if !pending.savedToDatabase,
                       let match = ScanDuplicateGuard.find(
                           date: review.businessDate,
                           totalCents: review.amountCents,
                           saved: savedAmounts[review.kind] ?? []
                       ) {
                        ScanDuplicateBanner(match: match)
                    }
                }

                SoftCard {
                    SectionHeader(title: "scanner.recognizedText")
                    Text(languageLine)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                    if pending.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("scanner.noText")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                        if let onRetake, !pending.savedToDatabase {
                            SoftButton(title: "scanner.retake", role: .secondary, action: onRetake)
                                .accessibilityIdentifier("uitest.scanRetake")
                        }
                    } else {
                        Button(showText ? "scanner.hideText" : "scanner.showText") {
                            showText.toggle()
                        }
                        .font(.appCaptionMedium)
                        if showText {
                            Text(pending.ocrText)
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                                .textSelection(.enabled)
                        }
                    }
                }

                if isAttachedToLoad {
                    SoftButton(title: "scanner.share", action: onShare)
                        .disabled(pending.savedToDatabase)
                    SoftButton(
                        title: pending.savedToDatabase ? "scanner.saved" : "scanner.saveApp",
                        role: .secondary,
                        action: onSave
                    )
                    .disabled(pending.savedToDatabase)
                    SoftButton(title: "scanner.addAnother", role: .secondary, action: onAddAnother)
                        .disabled(pending.savedToDatabase)
                } else {
                    if let entryKind, let onCreateEntry {
                        // One gold action: the record. Saving only the PDF is secondary.
                        SoftButton(title: entryKind.createLabel(amount: entryAmount)) { onCreateEntry(entryKind) }
                            .accessibilityIdentifier("uitest.scanCreateEntry")
                    }
                    SoftButton(
                        title: pending.savedToDatabase
                            ? "scanner.saved"
                            : (entryKind == nil ? "scanner.saveApp" : "scanner.saveDocumentOnly"),
                        role: entryKind == nil ? .primary : .secondary,
                        action: onSave
                    )
                    .disabled(pending.savedToDatabase)
                    SoftButton(title: "scanner.addAnother", role: .secondary, action: onAddAnother)
                    SoftButton(title: "scanner.savePhone", role: .secondary, action: onSaveToFiles)
                    HStack(spacing: Spacing.standard) {
                        SoftButton(title: "scanner.share", role: .secondary, action: onShare)
                        SoftButton(title: "camera.openLibrary", role: .secondary, action: onLibrary)
                    }
                }
                SoftButton(
                    title: pending.savedToDatabase ? "action.done" : "action.cancel",
                    role: .secondary,
                    action: onClose
                )
            }
            .padding(Spacing.standard)
        }
    }

    private var languageLine: String {
        switch ScanLanguageDetector.detect(pending.ocrText) {
        case "ru": return String(localized: "scanner.language.ru")
        case "en": return String(localized: "scanner.language.en")
        case "mixed": return String(localized: "scanner.language.mixed")
        default: return String(localized: "scanner.noText")
        }
    }
}

extension ScanDocumentCategory {
    var title: LocalizedStringKey {
        switch self {
        case .load: return "scanner.category.load"
        case .paycheck: return "scanner.category.paycheck"
        case .diesel: return "scanner.category.diesel"
        case .truck: return "scanner.category.truck"
        case .maintenance: return "scanner.category.maintenance"
        case .expense: return "scanner.category.expense"
        case .other: return "scanner.category.other"
        }
    }

    var localizationKey: String.LocalizationValue {
        switch self {
        case .load: return "scanner.category.load"
        case .paycheck: return "scanner.category.paycheck"
        case .diesel: return "scanner.category.diesel"
        case .truck: return "scanner.category.truck"
        case .maintenance: return "scanner.category.maintenance"
        case .expense: return "scanner.category.expense"
        case .other: return "scanner.category.other"
        }
    }
}

/// `VNDocumentCameraViewController` bridged to SwiftUI.
struct DocumentScanner: UIViewControllerRepresentable {

    let onScan: ([UIImage]) -> Void
    var onCancel: () -> Void = {}

    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan, onCancel: onCancel, onFinish: { dismiss() })
    }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let onScan: ([UIImage]) -> Void
        private let onCancel: () -> Void
        private let onFinish: () -> Void

        init(onScan: @escaping ([UIImage]) -> Void, onCancel: @escaping () -> Void, onFinish: @escaping () -> Void) {
            self.onScan = onScan
            self.onCancel = onCancel
            self.onFinish = onFinish
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFinishWith scan: VNDocumentCameraScan
        ) {
            let limit = ScanCapture.cappedPageCount(scan.pageCount)
            let pages = (0..<limit).map { scan.imageOfPage(at: $0) }
            onScan(pages)
            onFinish()
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onCancel()
            onFinish()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            AppLog.media.error("Document scan failed")
            onCancel()
            onFinish()
        }
    }
}

/// Gallery import, the iOS stand-in for ML Kit `setGalleryImportAllowed(true)`.
struct LibraryPagePicker: UIViewControllerRepresentable {
    var limit: Int
    var onImages: ([UIImage]) -> Void

    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .images
        configuration.selectionLimit = limit
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(limit: limit, onImages: onImages, onFinish: { dismiss() })
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let limit: Int
        let onImages: ([UIImage]) -> Void
        let onFinish: () -> Void

        init(limit: Int, onImages: @escaping ([UIImage]) -> Void, onFinish: @escaping () -> Void) {
            self.limit = limit
            self.onImages = onImages
            self.onFinish = onFinish
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            let chosen = Array(results.prefix(limit))
            guard !chosen.isEmpty else {
                onFinish()
                return
            }
            let picked = PickedImages(count: chosen.count)
            let group = DispatchGroup()
            for (index, result) in chosen.enumerated() {
                group.enter()
                result.itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
                    if let image = object as? UIImage {
                        picked.set(image, at: index)
                    }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                self.onImages(picked.inOrder)
                self.onFinish()
            }
        }
    }

    /// Item providers call back on their own queues: one slot per pick, under a lock, keeps the
    /// pages in the order the driver chose them.
    private final class PickedImages: @unchecked Sendable {
        private let lock = NSLock()
        private var slots: [UIImage?]

        init(count: Int) {
            slots = Array(repeating: nil, count: count)
        }

        func set(_ image: UIImage, at index: Int) {
            lock.lock()
            defer { lock.unlock() }
            slots[index] = image
        }

        var inOrder: [UIImage] {
            lock.lock()
            defer { lock.unlock() }
            return slots.compactMap { $0 }
        }
    }
}

/// Keeps the edge swipe from popping a recognized scan away. Leaving is the button on the result.
private struct ScanBackSwipe: UIViewControllerRepresentable {
    var locked: Bool

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.locked = locked
        controller.apply()
    }

    final class Controller: UIViewController {
        var locked = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        }

        func apply() {
            navigationController?.interactivePopGestureRecognizer?.isEnabled = !locked
        }
    }
}


/// The add screen a saved scan opens.
struct ScanEntry: Identifiable {
    let id = UUID()
    let kind: ScanEntryKind
    let source: LoadSourceFile
}

extension ScanEntryKind {
    /// "Create diesel entry · $438.02" when the scan has an amount.
    func createLabel(amount: String?) -> LocalizedStringKey {
        guard let amount else { return createTitle }
        let base: String
        switch self {
        case .load: base = String(localized: "scanner.createLoad")
        case .diesel: base = String(localized: "scanner.createDiesel")
        case .paycheck: base = String(localized: "scanner.createPaycheck")
        case .maintenance: base = String(localized: "scanner.createRepair")
        case .expense: base = String(localized: "scanner.createExpense")
        }
        return LocalizedStringKey(base + " · " + amount)
    }

    var createTitle: LocalizedStringKey {
        switch self {
        case .load: return "scanner.createLoad"
        case .diesel: return "scanner.createDiesel"
        case .paycheck: return "scanner.createPaycheck"
        case .maintenance: return "scanner.createRepair"
        case .expense: return "scanner.createExpense"
        }
    }
}

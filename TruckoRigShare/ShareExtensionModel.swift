import Foundation
import Observation
import PDFKit
import UIKit

/// Preview-first share: show the file, then Auto-fill or Cancel. Nothing is saved here.
@MainActor
@Observable
final class ShareExtensionModel {
    enum Phase: Equatable {
        case checking
        case preview
        case chooseType
        case paywall
        case handedOff
        case unsupported
        case unavailable
        case failed
    }

    var phase: Phase = .checking
    var selectedKind: InboundFileKind?
    var fileFormats: [InboundFileFormat] = []
    var previewText = ""
    var previewName = ""
    var previewFormat: InboundFileFormat = .other
    var previewImage: UIImage?
    var verdict = SmartFileVerdict(kind: nil, confidence: .low)
    var remainingFree: Int?
    var pdfPages: Int?

    private var context: NSExtensionContext?
    private var didFinish = false
    private var didStart = false
    private var piece: SharePiece?
    private var bytes = Data()

    func start(context: NSExtensionContext?) {
        guard !didStart else { return }
        didStart = true
        self.context = context
        Task { await run() }
    }

    func finish() {
        guard !didFinish else { return }
        didFinish = true
        context?.completeRequest(returningItems: [])
    }

    func cancel() {
        pendingStore()?.clear()
        finish()
    }

    func openHost() {
        guard let context, let url = URL(string: ShareImportLocation.openURLString) else {
            finish()
            return
        }
        context.open(url) { [weak self] accepted in
            Task { @MainActor in
                if accepted {
                    self?.finish()
                }
            }
        }
    }

    func autoFill() {
        let defaults = SmartFileQuota.appGroupDefaults() ?? .standard
        let premium = SmartFileQuota.premiumActive(defaults: defaults)
        remainingFree = premium ? nil : SmartFileQuota.remaining(defaults: defaults, premiumActive: false)
        if !SmartFileQuota.canAutoFill(defaults: defaults, premiumActive: premium) {
            markAwaitingPremium()
            phase = .paywall
            openHost()
            return
        }
        _ = SmartFileQuota.consume(defaults: defaults, premiumActive: premium)
        if verdict.confidence == .low || verdict.kind == nil {
            fileFormats = [previewFormat]
            selectedKind = verdict.kind
            phase = .chooseType
            return
        }
        guard let kind = verdict.kind else {
            phase = .chooseType
            return
        }
        Task { await handOff(kind) }
    }

    func select(_ kind: InboundFileKind) {
        let rows = InboundFileCatalog.rows(for: fileFormats)
        guard InboundFileCatalog.selection(rows, preselect: kind) == kind else { return }
        selectedKind = kind
    }

    func confirm() async {
        guard phase == .chooseType, let kind = selectedKind else {
            phase = .failed
            return
        }
        await handOff(kind)
    }

    private func run() async {
        guard ShareImportContainer.rootURL() != nil else {
            phase = .unavailable
            return
        }
        let pieces = await SharePayloadReader.pieces(from: context)
        guard let first = pieces.first else {
            phase = .failed
            return
        }
        piece = first
        bytes = first.fileBytes ?? Data(first.text.utf8)
        previewText = first.text
        previewName = first.fileName ?? "shared"
        previewFormat = Self.format(of: first)
        if InboundFileCatalog.isUnsupported(previewFormat), first.fileBytes != nil {
            phase = .unsupported
            return
        }
        if previewFormat == .pdf {
            pdfPages = PDFDocument(data: bytes)?.pageCount
            previewImage = PDFDocument(data: bytes)?.page(at: 0).map {
                $0.thumbnail(of: CGSize(width: 600, height: 800), for: .mediaBox)
            }
        } else if previewFormat == .image {
            previewImage = UIImage(data: bytes)
        }
        let sheet = previewFormat == .xlsx
            && InboundTypeDetection.spreadsheetParsed(bytes, fileName: previewName)
        verdict = SmartFileClassifier.classify(
            text: previewText,
            fileName: previewName,
            format: previewFormat,
            spreadsheetParsed: sheet
        )
        persistPending(awaitingPremium: false)
        let defaults = SmartFileQuota.appGroupDefaults() ?? .standard
        let premium = SmartFileQuota.premiumActive(defaults: defaults)
        remainingFree = premium ? nil : SmartFileQuota.remaining(defaults: defaults, premiumActive: false)
        phase = .preview
    }

    private func handOff(_ kind: InboundFileKind) async {
        guard let root = ShareImportContainer.rootURL() else {
            phase = .unavailable
            return
        }
        let inbox = ShareImportInbox(root: root)
        let record = ShareTypedRecord(
            kind: kind,
            sourceText: previewText,
            originalFileName: previewName,
            pageCount: pdfPages ?? 1
        )
        let payload = bytes
        let stored = await Task.detached(priority: .userInitiated) {
            (try? inbox.enqueueTyped(record, bytes: payload.isEmpty ? nil : payload)) != nil
        }.value
        guard stored else {
            phase = .failed
            return
        }
        ShareImportNotifier.shared.post()
        phase = .handedOff
        try? await Task.sleep(nanoseconds: 400_000_000)
        openHost()
    }

    private func persistPending(awaitingPremium: Bool) {
        guard let store = pendingStore() else { return }
        let ext = (previewName as NSString).pathExtension
        let pending = SmartFilePending(
            fileName: previewName,
            storedFileName: "pending.\(ext.isEmpty ? "bin" : ext)",
            text: previewText,
            format: previewFormat,
            contentHash: bytes.isEmpty ? previewName : ShareFileHash.sha256Hex(data: bytes),
            suggested: verdict.kind,
            confidence: verdict.confidence,
            awaitingPremium: awaitingPremium
        )
        try? store.save(pending, bytes: bytes)
    }

    private func markAwaitingPremium() {
        persistPending(awaitingPremium: true)
        SmartFileQuota.appGroupDefaults()?.set(true, forKey: SmartFileQuota.pendingResumeKey)
    }

    private func pendingStore() -> SmartFilePendingStore? {
        guard let base = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: ShareImportLocation.appGroupIdentifier
        ) else { return nil }
        return SmartFilePendingStore(
            root: base.appendingPathComponent(SmartFilePendingStore.folderName, isDirectory: true)
        )
    }

    private static func format(of piece: SharePiece) -> InboundFileFormat {
        let header = piece.fileBytes.map { Data($0.prefix(16)) } ?? Data()
        let detected = InboundFileFormats.detect(fileName: piece.fileName, header: header)
        if piece.fileBytes == nil, !piece.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .text
        }
        return detected
    }
}

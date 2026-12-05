import Foundation
import Observation

/// Runs classification in the extension, then either writes the inbox or adds nothing.
@MainActor
@Observable
final class ShareExtensionModel {
    enum Phase: Equatable {
        case checking
        case added(partial: Bool, many: Bool)
        case duplicate
        case chooseType
        case filed
        case unsupported
        case unavailable
        case failed
    }

    var phase: Phase = .checking
    var selectedKind: InboundFileKind?
    var fileFormats: [InboundFileFormat] = []

    private var context: NSExtensionContext?
    private var didFinish = false
    private var didStart = false
    private var waiting: [SharePiece] = []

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

    private func run() async {
        guard let root = ShareImportContainer.rootURL() else {
            phase = .unavailable
            return
        }
        let pieces = await SharePayloadReader.pieces(from: context)
        guard !pieces.isEmpty else {
            phase = .failed
            return
        }

        let inbox = ShareImportInbox(root: root)
        var saved = ShareImportIndexStore.load(from: root)
        if let pending = try? inbox.pending() {
            saved.append(contentsOf: pending.map(\.fingerprint))
        }
        var batch: [ShareImportFingerprint] = []
        var tally = Tally()
        for piece in pieces {
            await accept(piece, inbox: inbox, saved: saved, batch: &batch, tally: &tally)
        }
        if tally.added == 0, pieces.count > 1 {
            let joined = pieces.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n")
            let carrier = pieces.first { $0.fileBytes != nil } ?? pieces[0]
            let combined = SharePiece(
                text: joined,
                fileBytes: carrier.fileBytes,
                fileName: carrier.fileName,
                pageCount: carrier.pageCount
            )
            await accept(combined, inbox: inbox, saved: saved, batch: &batch, tally: &tally)
        }

        if tally.added > 0 {
            ShareImportNotifier.shared.post()
            phase = .added(partial: tally.partial, many: tally.added > 1)
            try? await Task.sleep(nanoseconds: 900_000_000)
            openHost()
            return
        }
        if !waiting.isEmpty {
            let formats = waiting.map { Self.format(of: $0) }
            fileFormats = formats
            let first = waiting[0]
            let sheet = waiting.contains { Self.dieselSheet($0) }
            let guess = InboundTypeDetection.preselect(
                text: first.text,
                fileName: first.fileName,
                format: Self.format(of: first),
                spreadsheetParsed: sheet
            )
            selectedKind = InboundFileCatalog.selection(
                InboundFileCatalog.rows(for: formats),
                preselect: guess
            )
            phase = .chooseType
            return
        }
        if tally.unsupported > 0 {
            phase = .unsupported
            return
        }
        phase = tally.duplicates > 0 ? .duplicate : .failed
    }

    func select(_ kind: InboundFileKind) {
        let rows = InboundFileCatalog.rows(for: fileFormats)
        guard InboundFileCatalog.selection(rows, preselect: kind) == kind else { return }
        selectedKind = kind
    }

    func confirm() async {
        guard phase == .chooseType, let kind = selectedKind,
              let root = ShareImportContainer.rootURL() else {
            phase = .unavailable
            return
        }
        let formats = waiting.map { Self.format(of: $0) }
        guard let kept = InboundFileCatalog.kept(kind, formats: formats) else {
            phase = .failed
            return
        }
        let chosen = kept.indexes.compactMap { waiting.indices.contains($0) ? waiting[$0] : nil }
        guard !chosen.isEmpty else {
            phase = .failed
            return
        }
        let inbox = ShareImportInbox(root: root)
        var storedAny = false
        for piece in chosen {
            let record = ShareTypedRecord(
                kind: kind,
                sourceText: piece.text,
                originalFileName: piece.fileName,
                pageCount: piece.pageCount
            )
            let bytes = piece.fileBytes
            let stored = await Task.detached(priority: .userInitiated) {
                (try? inbox.enqueueTyped(record, bytes: bytes)) != nil
            }.value
            if stored {
                storedAny = true
                if let bytes, let root = ShareImportContainer.rootURL() {
                    InboundOnceStore.mark(ShareFileHash.sha256Hex(data: bytes), root: root)
                }
            }
        }
        guard storedAny else {
            phase = .failed
            return
        }
        waiting = []
        ShareImportNotifier.shared.post()
        phase = .filed
        try? await Task.sleep(nanoseconds: 900_000_000)
        openHost()
    }

    private static func dieselSheet(_ piece: SharePiece) -> Bool {
        guard format(of: piece) == .xlsx, let bytes = piece.fileBytes else { return false }
        let name = piece.fileName ?? "fuel.xlsx"
        return InboundTypeDetection.spreadsheetParsed(bytes, fileName: name)
    }

    private static func format(of piece: SharePiece) -> InboundFileFormat {
        let header = piece.fileBytes.map { Data($0.prefix(16)) } ?? Data()
        let detected = InboundFileFormats.detect(fileName: piece.fileName, header: header)
        if piece.fileBytes == nil, !piece.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .text
        }
        return detected
    }

    private struct Tally {
        var added = 0
        var duplicates = 0
        var partial = false
        var unsupported = 0
    }

    private func accept(
        _ piece: SharePiece,
        inbox: ShareImportInbox,
        saved: [ShareImportFingerprint],
        batch: inout [ShareImportFingerprint],
        tally: inout Tally
    ) async {
        if let bytes = piece.fileBytes, let root = ShareImportContainer.rootURL() {
            let key = ShareFileHash.sha256Hex(data: bytes)
            if InboundOnceStore.isDone(key, root: root) {
                tally.duplicates += 1
                return
            }
        }
        let text = piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let format = Self.format(of: piece)
        if text.isEmpty {
            if piece.fileBytes == nil { return }
            if format == .other { tally.unsupported += 1 } else { waiting.append(piece) }
            return
        }
        switch ShareLoadClassifier.classify(text: text, fileName: piece.fileName) {
        case .rejected:
            if format == .other { tally.unsupported += 1 } else { waiting.append(piece) }
        case .accepted(let loads):
            let hash = await Self.fileHash(piece.fileBytes)
            for fields in loads {
                let fingerprint = ShareImportFingerprint(tripId: fields.tripId, broker: fields.broker, fileSHA256: hash)
                if ShareImportDeduper.isDuplicate(fingerprint, saved: saved, batch: batch) {
                    tally.duplicates += 1
                    continue
                }
                let record = ShareImportRecord(
                    sourceText: text,
                    fileSHA256: hash,
                    originalFileName: piece.fileName,
                    pageCount: piece.pageCount,
                    load: fields
                )
                let bytes = piece.fileBytes
                let stored = await Task.detached(priority: .userInitiated) {
                    (try? inbox.enqueue(record, bytes: bytes)) != nil
                }.value
                guard stored else { continue }
                if let bytes = piece.fileBytes, let root = ShareImportContainer.rootURL() {
                    InboundOnceStore.mark(ShareFileHash.sha256Hex(data: bytes), root: root)
                }
                batch.append(fingerprint)
                tally.added += 1
                if !fields.missing.isEmpty { tally.partial = true }
            }
        }
    }

    private static func fileHash(_ bytes: Data?) async -> String? {
        guard let bytes else { return nil }
        return await Task.detached(priority: .userInitiated) {
            ShareFileHash.sha256Hex(data: bytes)
        }.value
    }

}

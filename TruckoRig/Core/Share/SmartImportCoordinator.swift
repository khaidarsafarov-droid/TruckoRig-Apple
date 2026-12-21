import Foundation
import PDFKit
import UIKit

/// Preview-first Open In / share routing. Nothing is written to the journal until Save.
@MainActor
enum SmartImportCoordinator {
    static func stageOpenedDocument(_ url: URL, into appState: AppState) {
        guard InboundFileGate.acceptsOpen(pathExtension: url.pathExtension) else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.isEmpty ? "bin" : url.pathExtension
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent("inbound-\(UUID().uuidString).\(ext)")
        do {
            if FileManager.default.fileExists(atPath: copy.path) {
                try FileManager.default.removeItem(at: copy)
            }
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            return
        }
        presentCopiedFile(copy, originalName: url.lastPathComponent, into: appState)
    }

    static func presentCopiedFile(_ copy: URL, originalName: String, into appState: AppState) {
        let text = (try? LoadDocumentText.read(url: copy)) ?? ""
        let bytes = (try? Data(contentsOf: copy)) ?? Data()
        let hash = bytes.isEmpty ? originalName : ShareFileHash.sha256Hex(data: bytes)
        if appState.pendingOpenedFile?.contentHash == hash {
            try? FileManager.default.removeItem(at: copy)
            return
        }
        let format = InboundFileFormats.detect(fileName: originalName, header: Data(bytes.prefix(16)))
        if InboundFileCatalog.isUnsupported(format) {
            appState.showUnsupportedFile = true
            try? FileManager.default.removeItem(at: copy)
            return
        }
        let sheet = format == .xlsx && InboundTypeDetection.spreadsheetParsed(bytes, fileName: originalName)
        let verdict = SmartFileClassifier.classify(
            text: text,
            fileName: originalName,
            format: format,
            spreadsheetParsed: sheet
        )
        persistPending(
            bytes: bytes,
            fileName: originalName,
            text: text,
            format: format,
            hash: hash,
            verdict: verdict,
            awaitingPremium: false
        )
        appState.pendingOpenedFile = OpenedInboundFile(
            fileURL: copy,
            text: text,
            fileName: originalName,
            format: format,
            contentHash: hash,
            suggested: verdict.kind,
            verdict: verdict
        )
        appState.pendingRoute = nil
    }

    static func consumeShareInbox(into appState: AppState) {
        resumePendingIfNeeded(into: appState)
        guard appState.pendingOpenedFile == nil else { return }
        guard let root = ShareImportContainer.rootURL() else { return }
        let inbox = ShareImportInbox(root: root)
        if let typed = (try? inbox.pendingTyped())?.first {
            let bytes = (try? inbox.fileData(for: typed)) ?? Data()
            let name = typed.originalFileName ?? "shared"
            try? inbox.removeTyped(typed.id)
            let format = InboundFileFormats.detect(fileName: name, header: Data(bytes.prefix(16)))
            if let destination = InboundFileCatalog.destination(typed.kind, format) {
                appState.presentSmartImport(
                    destination,
                    bytes: bytes,
                    text: typed.sourceText,
                    fileName: name,
                    contentHash: bytes.isEmpty ? nil : ShareFileHash.sha256Hex(data: bytes),
                    detected: typed.kind
                )
            } else {
                presentBytes(bytes, fileName: name, text: typed.sourceText, into: appState)
            }
            return
        }
        if let record = (try? inbox.pending())?.first {
            let bytes = (try? inbox.fileData(for: record)) ?? Data()
            let name = record.originalFileName ?? "shared.pdf"
            try? inbox.remove(record.id)
            presentBytes(bytes, fileName: name, text: record.sourceText, into: appState)
        }
    }

    static func autoFill(_ file: OpenedInboundFile, into appState: AppState) {
        let defaults = SmartFileQuota.appGroupDefaults() ?? .standard
        let premium = appState.premium.isActive
        SmartFileQuota.publishPremium(premium, defaults: defaults)
        if !SmartFileQuota.canAutoFill(defaults: defaults, premiumActive: premium) {
            markAwaitingPremium(file)
            appState.pendingSmartImportPaywall = true
            return
        }
        _ = SmartFileQuota.consume(defaults: defaults, premiumActive: premium)
        let verdict = file.verdict
        if verdict.confidence == .low || verdict.kind == nil {
            appState.pendingTypePicker = file
            appState.pendingOpenedFile = nil
            return
        }
        guard let kind = verdict.kind else {
            appState.pendingTypePicker = file
            return
        }
        openDestination(file, as: kind, into: appState)
    }

    static func openDestination(
        _ file: OpenedInboundFile,
        as kind: InboundFileKind,
        into appState: AppState
    ) {
        guard let destination = InboundFileCatalog.destination(kind, file.format) else {
            appState.pendingTypePicker = file
            return
        }
        let bytes = (try? Data(contentsOf: file.fileURL)) ?? Data()
        appState.presentSmartImport(
            destination,
            bytes: bytes,
            text: file.text,
            fileName: file.fileName,
            contentHash: file.contentHash,
            detected: kind
        )
        try? FileManager.default.removeItem(at: file.fileURL)
        appState.pendingOpenedFile = nil
        appState.pendingTypePicker = nil
        clearPendingStore()
    }

    static func discard(_ appState: AppState) {
        if let file = appState.pendingOpenedFile {
            try? FileManager.default.removeItem(at: file.fileURL)
        }
        if let file = appState.pendingTypePicker {
            try? FileManager.default.removeItem(at: file.fileURL)
        }
        appState.pendingOpenedFile = nil
        appState.pendingTypePicker = nil
        appState.pendingSmartImportPaywall = false
        clearPendingStore()
    }

    static func saveToOther(_ file: OpenedInboundFile, into appState: AppState) {
        openDestination(file, as: .other, into: appState)
    }

    static func resumePendingIfNeeded(into appState: AppState) {
        publishPremium(appState)
        guard let store = pendingStore(), let pending = store.load() else { return }
        if pending.awaitingPremium, appState.premium.isActive {
            let url = store.fileURL(for: pending)
            presentCopiedFile(url, originalName: pending.fileName, into: appState)
            if let file = appState.pendingOpenedFile {
                autoFill(file, into: appState)
            }
            return
        }
        if appState.pendingOpenedFile == nil {
            let url = store.fileURL(for: pending)
            presentCopiedFile(url, originalName: pending.fileName, into: appState)
        }
    }

    static func publishPremium(_ appState: AppState) {
        guard let defaults = SmartFileQuota.appGroupDefaults() else { return }
        SmartFileQuota.publishPremium(appState.premium.isActive, defaults: defaults)
    }

    static func remainingFreeFills(_ appState: AppState) -> Int? {
        if appState.premium.isActive { return nil }
        let defaults = SmartFileQuota.appGroupDefaults() ?? .standard
        return SmartFileQuota.remaining(defaults: defaults, premiumActive: false)
    }

    private static func presentBytes(
        _ bytes: Data,
        fileName: String,
        text: String,
        into appState: AppState
    ) {
        let ext = (fileName as NSString).pathExtension
        let suffix = ext.isEmpty ? "bin" : ext
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent("inbound-\(UUID().uuidString).\(suffix)")
        try? bytes.write(to: copy, options: .atomic)
        if text.isEmpty {
            presentCopiedFile(copy, originalName: fileName, into: appState)
        } else {
            let format = InboundFileFormats.detect(fileName: fileName, header: Data(bytes.prefix(16)))
            let sheet = format == .xlsx && InboundTypeDetection.spreadsheetParsed(bytes, fileName: fileName)
            let verdict = SmartFileClassifier.classify(
                text: text,
                fileName: fileName,
                format: format,
                spreadsheetParsed: sheet
            )
            let hash = bytes.isEmpty ? fileName : ShareFileHash.sha256Hex(data: bytes)
            persistPending(
                bytes: bytes,
                fileName: fileName,
                text: text,
                format: format,
                hash: hash,
                verdict: verdict,
                awaitingPremium: false
            )
            appState.pendingOpenedFile = OpenedInboundFile(
                fileURL: copy,
                text: text,
                fileName: fileName,
                format: format,
                contentHash: hash,
                suggested: verdict.kind,
                verdict: verdict
            )
        }
    }

    private static func persistPending(
        bytes: Data,
        fileName: String,
        text: String,
        format: InboundFileFormat,
        hash: String,
        verdict: SmartFileVerdict,
        awaitingPremium: Bool
    ) {
        guard let store = pendingStore() else { return }
        let ext = (fileName as NSString).pathExtension
        let stored = "pending.\(ext.isEmpty ? "bin" : ext)"
        let pending = SmartFilePending(
            fileName: fileName,
            storedFileName: stored,
            text: text,
            format: format,
            contentHash: hash,
            suggested: verdict.kind,
            confidence: verdict.confidence,
            awaitingPremium: awaitingPremium
        )
        try? store.save(pending, bytes: bytes)
    }

    private static func markAwaitingPremium(_ file: OpenedInboundFile) {
        guard let store = pendingStore(), var pending = store.load() else { return }
        pending.awaitingPremium = true
        let bytes = (try? Data(contentsOf: file.fileURL)) ?? store.fileData(for: pending) ?? Data()
        try? store.save(pending, bytes: bytes)
        if let defaults = SmartFileQuota.appGroupDefaults() {
            defaults.set(true, forKey: SmartFileQuota.pendingResumeKey)
        }
    }

    private static func pendingStore() -> SmartFilePendingStore? {
        guard let base = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: ShareImportLocation.appGroupIdentifier
        ) else {
            let fallback = FileManager.default.temporaryDirectory
                .appendingPathComponent(SmartFilePendingStore.folderName, isDirectory: true)
            return SmartFilePendingStore(root: fallback)
        }
        let root = base.appendingPathComponent(SmartFilePendingStore.folderName, isDirectory: true)
        return SmartFilePendingStore(root: root)
    }

    private static func clearPendingStore() {
        pendingStore()?.clear()
        SmartFileQuota.appGroupDefaults()?.set(false, forKey: SmartFileQuota.pendingResumeKey)
    }
}

/// PDFKit helpers for the preview screen. Domain tests stay Foundation-only.
enum SmartImportPDF {
    static func pageCount(url: URL) -> Int? {
        PDFDocument(url: url)?.pageCount
    }

    static func isLockedOrCorrupt(url: URL, bytes: Data) -> Bool {
        guard bytes.starts(with: Data("%PDF".utf8)) else { return true }
        guard let document = PDFDocument(url: url) ?? PDFDocument(data: bytes) else { return true }
        if document.isLocked { return true }
        return document.pageCount == 0
    }

    static func firstPageImage(data: Data) -> UIImage? {
        guard let page = PDFDocument(data: data)?.page(at: 0) else { return nil }
        let bounds = page.bounds(for: .mediaBox)
        let scale = min(2, 2_000 / max(bounds.width, bounds.height, 1))
        return page.thumbnail(
            of: CGSize(width: bounds.width * scale, height: bounds.height * scale),
            for: .mediaBox
        )
    }
}

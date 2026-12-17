import SwiftUI

/// Gallery file actions that touch the database: move to a load, set a scan's document type, delete, and storage size.
@MainActor
enum GalleryMediaActions {

    static func photo(_ id: UUID, in appState: AppState) -> Photo? {
        appState.catalog.photos.first { $0.id == id }
            ?? appState.catalog.loads.lazy.compactMap { $0.photos?.first { $0.id == id } }.first
    }

    static func scan(_ id: UUID, in appState: AppState) -> Scan? {
        appState.catalog.scans.first { $0.id == id }
            ?? appState.catalog.loads.lazy.compactMap { $0.scans?.first { $0.id == id } }.first
    }

    /// Re-files the items under `load` (nil = Not linked). Returns the first error text, if any.
    static func move(_ items: [GalleryItem], to load: Load?, appState: AppState, store: MediaStore) -> String? {
        let repository = appState.mediaRepository(store: store)
        var failure: String?
        for item in items {
            do {
                switch item.kind {
                case .photo:
                    guard let photo = photo(item.id, in: appState) else { continue }
                    for owner in appState.catalog.loads {
                        owner.photos?.removeAll { $0.id == photo.id }
                    }
                    if let load {
                        load.photos = (load.photos ?? []) + [photo]
                    }
                    try repository.attach(photo, to: load)
                case .scan:
                    guard let scan = scan(item.id, in: appState) else { continue }
                    for owner in appState.catalog.loads {
                        owner.scans?.removeAll { $0.id == scan.id }
                    }
                    if let load {
                        load.scans = (load.scans ?? []) + [scan]
                    }
                    try repository.attach(scan, to: load)
                }
            } catch {
                failure = failure ?? error.localizedDescription
            }
        }
        return failure
    }

    static func setCategory(
        _ item: GalleryItem,
        _ category: ScanDocumentCategory,
        appState: AppState,
        store: MediaStore
    ) -> String? {
        guard item.kind == .scan, let scan = scan(item.id, in: appState) else { return nil }
        do {
            try appState.mediaRepository(store: store).updateCategory(scan, category: category)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// GB-138 2.7: sets or clears the document tag on a photo or scan.
    static func setDocTag(_ item: GalleryItem, _ tag: LoadDocTag?, appState: AppState, store: MediaStore) -> String? {
        let repository = appState.mediaRepository(store: store)
        do {
            switch item.kind {
            case .photo:
                if let photo = photo(item.id, in: appState) { try repository.updateDocTag(photo, tag: tag) }
            case .scan:
                if let scan = scan(item.id, in: appState) { try repository.updateDocTag(scan, tag: tag) }
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Deletes the file and its row. Returns the error text instead of showing it, so a bulk delete reports once.
    static func delete(_ item: GalleryItem, appState: AppState, store: MediaStore) -> String? {
        let repository = appState.mediaRepository(store: store)
        do {
            switch item.kind {
            case .photo:
                if let photo = photo(item.id, in: appState) { try repository.delete(photo) }
            case .scan:
                if let scan = scan(item.id, in: appState) { try repository.delete(scan) }
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    static func usage(photos: [GalleryItem], scans: [GalleryItem], store: MediaStore) -> GalleryRules.StorageUsage {
        GalleryRules.StorageUsage(
            photoBytes: bytes(photos, store: store),
            photoCount: photos.count,
            scanBytes: bytes(scans, store: store),
            scanCount: scans.count
        )
    }

    static func bytes(_ items: [GalleryItem], store: MediaStore) -> Int64 {
        items.reduce(Int64(0)) { total, item in
            guard let url = store.existingFile(fileName: item.fileName, filePath: item.filePath, kind: item.kind),
                  let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber
            else { return total }
            return total + size.int64Value
        }
    }

    /// Newest of the iCloud copy and the last backup file.
    static func lastBackup(appState: AppState) -> Date? {
        var dates: [Date] = []
        if let file = FileBackupStamp.lastExport { dates.append(file) }
        #if !SIDELOAD
        let millis = appState.icloud.lastSyncAt
        if millis > 0 { dates.append(Date(timeIntervalSince1970: TimeInterval(millis) / 1000)) }
        #endif
        return dates.max()
    }

    static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// Searchable list of loads with their file counts. Used by the By load filter and by Move to load.
struct GalleryLoadPickerSheet: View {
    enum Mode {
        /// Filter: "Any load" on top.
        case filter
        /// Move: "Not linked" on top.
        case move
    }

    let mode: Mode
    let loads: [Load]
    let counts: [UUID: Int]
    var selectedID: UUID?
    var onPick: (Load?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        pick(nil)
                    } label: {
                        row(
                            title: mode == .filter
                                ? String(localized: "gallery.filter.allLoads")
                                : String(localized: "gallery.unlinked"),
                            subtitle: nil,
                            count: nil,
                            selected: selectedID == nil && mode == .filter
                        )
                    }
                    .accessibilityIdentifier(mode == .filter ? "qa.gallery.loads.any" : "qa.gallery.loads.unlinked")
                }
                Section {
                    ForEach(visibleLoads) { load in
                        Button {
                            pick(load)
                        } label: {
                            row(
                                title: load.tripId.isEmpty ? load.route : load.tripId,
                                subtitle: subtitle(load),
                                count: counts[load.id],
                                selected: selectedID == load.id
                            )
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: Text("gallery.loads.search"))
            .scrollContentBackground(.hidden)
            .forestBackground()
            .navigationTitle(mode == .filter ? Text("gallery.filter.load") : Text("gallery.move.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// In the filter only loads that have files; when moving, every load (newest first).
    private var visibleLoads: [Load] {
        let base = mode == .filter ? loads.filter { (counts[$0.id] ?? 0) > 0 } : loads
        return base
            .filter { GalleryRules.matches(query: query, fields: [$0.tripId, $0.route]) }
            .sorted { $0.date > $1.date }
    }

    private func subtitle(_ load: Load) -> String {
        let date = DateUtils.weekdayShortDay(load.date)
        return load.route.isEmpty ? date : "\(load.route) · \(date)"
    }

    private func pick(_ load: Load?) {
        onPick(load)
        dismiss()
    }

    private func row(title: String, subtitle: String?, count: Int?, selected: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
                if let subtitle {
                    Text(subtitle)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let count {
                Text(verbatim: "\(count)")
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.forestPrimary)
                    .monospacedDigit()
            }
            if selected {
                Image(systemName: "checkmark")
                    .foregroundStyle(Color.brandGoldInk)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : AccessibilityTraits())
    }
}

/// "Storage: 148 MB (30 files)" with a Clean up button.
struct GalleryStorageBar: View {
    let usage: GalleryRules.StorageUsage
    var onCleanUp: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "internaldrive")
                .foregroundStyle(Color.forestTextSecondary)
                .accessibilityHidden(true)
            Text(storageLine)
            .font(.appCaption)
            .foregroundStyle(Color.forestTextSecondary)
            Spacer(minLength: 8)
            Button("gallery.storage.cleanUp", action: onCleanUp)
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestPrimary)
                .frame(minHeight: 44)
                .accessibilityIdentifier("qa.gallery.cleanUp")
        }
        .accessibilityElement(children: .contain)
    }

    private var storageLine: String {
        let size = GalleryMediaActions.sizeText(usage.totalBytes)
        return String(localized: "gallery.storage.line \(size) \(usage.totalCount)")
    }
}

/// Storage used by photos and scans, and a delete for files older than 12 months (after a backup check).
struct GalleryCleanupSheet: View {
    let photos: [GalleryItem]
    let scans: [GalleryItem]
    let store: MediaStore

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false
    @State private var errorMessage: String?
    @State private var deletedCount: Int?

    var body: some View {
        NavigationStack {
            List {
                Section("gallery.storage.title") {
                    LabeledContent(
                        String(localized: "gallery.photos"),
                        value: line(bytes: usage.photoBytes, count: usage.photoCount)
                    )
                    LabeledContent(
                        String(localized: "gallery.scans"),
                        value: line(bytes: usage.scanBytes, count: usage.scanCount)
                    )
                    LabeledContent(
                        String(localized: "gallery.storage.total"),
                        value: line(bytes: usage.totalBytes, count: usage.totalCount)
                    )
                }
                Section {
                    if needsBackup {
                        Label("gallery.cleanup.backupFirst", systemImage: "exclamationmark.icloud")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestError)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button(role: .destructive) {
                        confirming = true
                    } label: {
                        Label(
                            String(
                                localized: "gallery.cleanup.old \(old.count) \(GalleryMediaActions.sizeText(oldBytes))"
                            ),
                            systemImage: "trash"
                        )
                    }
                    .disabled(old.isEmpty)
                    .accessibilityIdentifier("qa.gallery.cleanup.old")
                    Text("gallery.cleanup.hint")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                    if let deletedCount {
                        Text(String(localized: "gallery.cleanup.done \(deletedCount)"))
                            .font(.appCaption)
                            .foregroundStyle(Color.forestPrimary)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .forestBackground()
            .navigationTitle("gallery.storage.cleanUp")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") { dismiss() }
                }
            }
            .alert(
                Text(String(localized: "gallery.bulkDelete.title \(old.count)")),
                isPresented: $confirming
            ) {
                Button("action.delete", role: .destructive) { deleteOld() }
                Button("action.cancel", role: .cancel) {}
            } message: {
                needsBackup ? Text("gallery.cleanup.confirmNoBackup") : Text("gallery.bulkDelete.message")
            }
            .alert(
                "error.title",
                isPresented: .isPresented($errorMessage),
                actions: { Button("action.ok") {} },
                message: { Text(errorMessage ?? "") }
            )
        }
        .presentationDetents([.medium, .large])
    }

    private var usage: GalleryRules.StorageUsage {
        GalleryMediaActions.usage(photos: photos, scans: scans, store: store)
    }

    private var old: [GalleryItem] {
        let cutoff = GalleryRules.cleanupCutoff(now: Date())
        return GalleryRules.olderThan(photos + scans, cutoff: cutoff, date: \.timestamp)
    }

    private var oldBytes: Int64 {
        GalleryMediaActions.bytes(old, store: store)
    }

    private var needsBackup: Bool {
        GalleryRules.cleanupNeedsBackup(lastBackup: GalleryMediaActions.lastBackup(appState: appState), now: Date())
    }

    private func line(bytes: Int64, count: Int) -> String {
        String(localized: "gallery.storage.value \(GalleryMediaActions.sizeText(bytes)) \(count)")
    }

    private func deleteOld() {
        let chosen = old
        var failure: String?
        for item in chosen {
            if let message = GalleryMediaActions.delete(item, appState: appState, store: store) {
                failure = failure ?? message
            }
        }
        deletedCount = chosen.count
        errorMessage = failure
    }
}

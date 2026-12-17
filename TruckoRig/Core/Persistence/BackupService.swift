import Foundation

/// Android v2 JSON backup written and read through Files.
///
/// The file name matches Android `BackupSchema.jsonFileName`. Restore is a full replace
/// (`BackupService.restoreBackupJson`): schema newer than v2 is rejected, a leading UTF-8 BOM
/// is ignored, and a journal newer than the file asks for confirmation first.
/// A different `accountId` (an Android sign-in, for example) is a warning the driver confirms,
/// not a hard refusal. The Telegram token is never part of this file.
enum BackupService {

    struct ExportFile: Equatable {
        var data: Data
        var fileName: String
        var loadCount: Int
        /// A .zip with backup.json plus media/photos and media/scans (Android "backup with media").
        var isArchive = false
    }

    struct Preview: Equatable {
        var json: String
        var exportedAt: Int64
        var unbound: Bool
        var accountMismatch: Bool
        var originDevice: String?
        var originPlatform: String?
        var loadCount: Int
        var paycheckCount: Int
        var dieselCount: Int
        var maintenanceCount: Int
        var receiptCount: Int
    }

    struct Report: Equatable {
        var loads: Int
        var paychecks: Int
        var diesel: Int
        /// Old on-device trial start, if the file has one. Callers ignore it.
        var trialStartedAt: Int64?
    }

    enum Failure: Error, Equatable {
        case readFailed
        case invalidFormat
        case corrupted
        case chartNote
        case schemaTooNew(Int)
        case wrongAccount
        case unboundAccount
        case tooLarge
        case empty
    }

    static func exportFile(
        from database: AppDatabase,
        settings: AppSettings,
        identity: BackupIdentityStore,
        accountId: String = BackupAccount.localDev,
        exportedAt: Int64 = nowMillis(),
        originDevice: String? = nil,
        originPlatform: String? = nil,
        trialStartedAt: Int64? = nil,
        media: MediaStore? = nil
    ) throws -> ExportFile {
        let graph = try database.fetchGraph()
        var backup = BackupJournalMapper.export(
            graph: graph,
            settings: settings,
            identity: identity,
            accountId: accountId,
            exportedAt: exportedAt,
            includePhotos: media != nil
        )
        backup.originDevice = originDevice
        backup.originPlatform = originPlatform
        backup.trialStartedAt = trialStartedAt
        guard BackupDataCodec.hasExportableContent(backup) else { throw Failure.empty }
        if let media {
            let files = mediaEntries(graph: graph, media: media)
            if !files.isEmpty {
                var kept = backup
                let names = Set(files.map(\.name))
                kept.photos = backup.photos?.filter { names.contains(BackupZipArchive.photoPrefix + $0.id) }
                let json = BackupDataCodec.encode(kept)
                let jsonEntry = BackupZipArchive.Entry(name: BackupZipArchive.jsonEntry, data: Data(json.utf8))
                let stem = BackupSchema.jsonFileName(exportedAt: backup.exportedAt)
                return ExportFile(
                    data: BackupZipArchive.write([jsonEntry] + files),
                    fileName: (stem.hasSuffix(".json") ? String(stem.dropLast(5)) : stem) + ".zip",
                    loadCount: backup.loads.count,
                    isArchive: true
                )
            }
            backup.photos = nil
        }
        let json = BackupDataCodec.encode(backup)
        return ExportFile(
            data: Data(json.utf8),
            fileName: BackupSchema.jsonFileName(exportedAt: backup.exportedAt),
            loadCount: backup.loads.count
        )
    }

    /// Photo and scan files on the phone, named as Android's BackupArchive expects.
    /// A row whose file is gone is left out of the archive (its row still travels for scans).
    private static func mediaEntries(graph: AppDatabase.StoredGraph, media: MediaStore) -> [BackupZipArchive.Entry] {
        var entries: [BackupZipArchive.Entry] = []
        for photo in graph.photos {
            guard let url = media.existingFile(fileName: photo.fileName, filePath: photo.filePath, kind: .photo),
                  let data = try? Data(contentsOf: url, options: .alwaysMapped), !data.isEmpty
            else { continue }
            entries.append(.init(name: BackupZipArchive.photoPrefix + photo.id.uuidString, data: data))
        }
        for scan in graph.scans {
            guard let url = media.existingFile(fileName: scan.fileName, filePath: scan.filePath, kind: .scan),
                  let data = try? Data(contentsOf: url, options: .alwaysMapped), !data.isEmpty
            else { continue }
            entries.append(.init(name: BackupZipArchive.scanPrefix + scan.id.uuidString, data: data))
        }
        return entries
    }

    /// Warn when local load activity is newer than the file about to replace it.
    static func shouldWarnBeforeRestore(localNewestMillis: Int64, backupExportedAt: Int64) -> Bool {
        BackupSyncPolicy.shouldWarnBeforeFileRestore(
            localNewestMillis: localNewestMillis,
            backupExportedAt: backupExportedAt
        )
    }

    /// Newest change anywhere in the journal, not only loads: a new paycheck, fill, expense or
    /// maintenance entry must make iCloud sync upload and the restore warning fire (GB-138 5.4).
    static func newestJournalMillis(in database: AppDatabase) throws -> Int64 {
        let graph = try database.fetchGraph()
        var stamps: [Int64] = graph.loads.map { max(millis($0.updatedAt), millis($0.parsedAt)) }
        stamps += graph.paychecks.map { millis($0.updatedAt) }
        stamps += graph.diesel.map { millis($0.updatedAt) }
        stamps += graph.expenses.map { max(millis($0.updatedAt), millis($0.createdAt)) }
        stamps += graph.maintenance.map { max($0.updatedAt, $0.createdAt) }
        stamps += graph.maintenanceArchive.map(\.createdAt)
        stamps += graph.photos.map { millis($0.timestamp) }
        stamps += graph.scans.map { millis($0.timestamp) }
        stamps.append(database.lastMutationMillis)
        return stamps.max() ?? 0
    }

    static func shouldWarnBeforeRestore(in database: AppDatabase, backupExportedAt: Int64) throws -> Bool {
        try shouldWarnBeforeRestore(
            localNewestMillis: newestJournalMillis(in: database),
            backupExportedAt: backupExportedAt
        )
    }

    static func preview(data: Data, activeAccountId: String = BackupAccount.localDev) throws -> Preview {
        // A zip with media is checked by its backup.json size, not the whole archive (GB-138 5.1).
        if !BackupZipArchive.isZip(data), data.count > BackupSchedule.maxRestoreBytes { throw Failure.tooLarge }
        let json = try jsonText(from: data)
        let backup = try decode(json)
        let account = backup.accountId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let active = activeAccountId.trimmingCharacters(in: .whitespacesAndNewlines)
        let mismatch = !account.isEmpty && !active.isEmpty && account != active
        let receiptCount = (backup.miscExpenses ?? []).filter { !($0.receiptPhotoPath ?? "").isEmpty }.count
            + Set(backup.maintenanceArchive.flatMap { MaintenancePhotoPaths.split($0.photoPath) }).count
        return Preview(
            json: json,
            exportedAt: backup.exportedAt,
            unbound: account.isEmpty,
            accountMismatch: mismatch,
            originDevice: backup.originDevice,
            originPlatform: backup.originPlatform,
            loadCount: backup.loads.count,
            paycheckCount: backup.paychecks.count,
            dieselCount: backup.diesel.count,
            maintenanceCount: backup.maintenanceArchive.count + backup.maintenanceTasks.count,
            receiptCount: receiptCount
        )
    }

    static func read(url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let head = try handle.read(upToCount: 4) ?? Data()
            if BackupZipArchive.isZip(head) {
                // Android "backup with media" (.zip): mapped, so photos do not all sit in memory.
                data = try Data(contentsOf: url, options: .alwaysMapped)
                if data.count > maxArchiveBytes { throw Failure.tooLarge }
                return data
            }
            try handle.seek(toOffset: 0)
            data = try handle.read(upToCount: BackupSchedule.maxRestoreBytes + 1) ?? Data()
        } catch let error as Failure {
            throw error
        } catch {
            throw Failure.readFailed
        }
        if data.count > BackupSchedule.maxRestoreBytes { throw Failure.tooLarge }
        return data
    }

    /// Full replace of the journal. Schema v1 leaves maintenance in place. Photos and scans
    /// linked to a removed load are deleted; other media on this phone stays.
    /// Settings and the identity book change only after the journal write commits. Week numbers
    /// for a new week start are written in that same replace.
    @MainActor
    @discardableResult
    static func restoreBackupJSON(
        _ json: String,
        into database: AppDatabase,
        settings: AppSettings,
        identity: BackupIdentityStore,
        media: MediaStore,
        activeAccountId: String = BackupAccount.localDev,
        allowUnboundAccount: Bool,
        allowForeignAccount: Bool = false,
        mediaArchive: Data? = nil
    ) throws -> Report {
        if json.utf8.count > BackupSchedule.maxRestoreBytes { throw Failure.tooLarge }
        let backup = try decode(json)
        let account = backup.accountId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let active = activeAccountId.trimmingCharacters(in: .whitespacesAndNewlines)
        if account.isEmpty {
            if !allowUnboundAccount { throw Failure.unboundAccount }
        } else if !active.isEmpty && account != active && !allowForeignAccount {
            throw Failure.wrongAccount
        }
        let plan = BackupJournalMapper.importBackup(backup, settings: settings, identity: identity)
        return try database.withoutMutationStamp {
            try applyRestore(
                backup, plan: plan, database: database, settings: settings, identity: identity, media: media,
                mediaArchive: mediaArchive
            )
        }
    }

    private static func applyRestore(
        _ backup: BackupData,
        plan: BackupJournalPlan,
        database: AppDatabase,
        settings: AppSettings,
        identity: BackupIdentityStore,
        media: MediaStore,
        mediaArchive: Data?
    ) throws -> Report {
        let removed = try database.applyBackupJournal(plan)
        for photo in removed.photos {
            media.delete(fileName: photo.fileName, filePath: photo.filePath, kind: .photo)
        }
        for scan in removed.scans {
            media.delete(fileName: scan.fileName, filePath: scan.filePath, kind: .scan)
        }
        BackupJournalMapper.commitSideEffects(plan, settings: settings, identity: identity)
        // An Android .zip carries the photo and scan files; they land before their rows (GB-138 5.1).
        if let mediaArchive {
            BackupJournalMapper.importArchiveMedia(mediaArchive, backup: backup, media: media)
        }
        // Scan rows and their links ride on top of the journal; one bad row must not undo the restore.
        do {
            try BackupJournalMapper.restoreScans(backup, plan: plan, database: database, media: media)
        } catch {
            AppLog.media.notice("Backup restore: scan rows were not restored")
        }
        do {
            try BackupJournalMapper.restorePhotos(backup, plan: plan, database: database, media: media)
        } catch {
            AppLog.media.notice("Backup restore: photo rows were not restored")
        }
        if let profile = try database.fetchGraph().profile {
            profile.weeklyGoal = settings.weeklyGoal
            try database.save(profile)
        }
        return Report(
            loads: backup.loads.count,
            paychecks: backup.paychecks.count,
            diesel: backup.diesel.count,
            trialStartedAt: backup.trialStartedAt
        )
    }

    /// iCloud media lands after the journal, so scan and photo rows it creates miss what restoreScans
    /// and restorePhotos could not attach yet (tag, load and record links, recognized text). Applies
    /// them again from the same backup.json. Never fails the restore.
    @MainActor
    static func reapplyMediaMetadata(
        _ json: String,
        into database: AppDatabase,
        settings: AppSettings,
        identity: BackupIdentityStore,
        media: MediaStore
    ) {
        guard let backup = try? decode(json) else { return }
        let plan = BackupJournalMapper.importBackup(backup, settings: settings, identity: identity)
        database.withoutMutationStamp {
            do {
                try BackupJournalMapper.restoreScans(backup, plan: plan, database: database, media: media)
                try BackupJournalMapper.restorePhotos(backup, plan: plan, database: database, media: media)
            } catch {
                AppLog.media.notice("iCloud restore: media details were not re-applied")
            }
        }
    }

    static func userMessage(for error: Failure) -> String {
        switch error {
        case .readFailed:
            return String(localized: "settings.backup.readFailed")
        case .invalidFormat:
            return String(localized: "settings.backup.badFormat")
        case .corrupted:
            return String(localized: "settings.backup.corrupted")
        case .chartNote:
            return String(localized: "settings.backup.chartNote")
        case .schemaTooNew:
            return String(localized: "settings.backup.schema")
        case .wrongAccount:
            return String(localized: "settings.backup.wrongAccount")
        case .unboundAccount:
            return String(localized: "settings.backup.unbound")
        case .tooLarge:
            return String(localized: "settings.backup.tooLarge")
        case .empty:
            return String(localized: "settings.backup.error")
        }
    }

    /// Largest .zip accepted; backup.json inside still has the 32 MB cap.
    static let maxArchiveBytes = 2 * 1024 * 1024 * 1024

    private static func jsonText(from data: Data) throws -> String {
        var data = data
        if BackupZipArchive.isZip(data) {
            do {
                guard let json = try BackupZipArchive.entry(
                    named: BackupZipArchive.jsonEntry,
                    in: data,
                    maxBytes: BackupSchedule.maxRestoreBytes
                ) else { throw Failure.invalidFormat }
                data = json
            } catch BackupZipArchive.Failure.tooLarge {
                throw Failure.tooLarge
            } catch let error as Failure {
                throw error
            } catch {
                throw Failure.corrupted
            }
        }
        do {
            return try BackupRestoreParser.parseToJSON(data)
        } catch let error as BackupParseFailure {
            switch error {
            case .invalidFormat: throw Failure.invalidFormat
            case .chartNote: throw Failure.chartNote
            }
        } catch {
            throw Failure.invalidFormat
        }
    }

    private static func decode(_ json: String) throws -> BackupData {
        do {
            return try BackupDataCodec.decode(json)
        } catch let error as BackupDecodeError {
            switch error {
            case .invalidFormat: throw Failure.invalidFormat
            case .corrupted: throw Failure.corrupted
            case .schemaTooNew(let version): throw Failure.schemaTooNew(version)
            }
        } catch {
            throw Failure.corrupted
        }
    }

    private static func nowMillis() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000).rounded())
    }

    private static func millis(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }
}

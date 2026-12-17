import Foundation
import Observation
import SwiftUI

/// Staged backup and the preview shown before anything is replaced.
///
/// Owned by `AppState`, not the settings screen. A rotation rebuilds that screen, and
/// sending the app to the background must not drop the file or cancel a restore that
/// already started.
@MainActor
@Observable
final class BackupRestoreSession {

    enum Prompt: Equatable {
        case replace
        case unbound
        case foreignAccount
        case localNewer
    }

    enum Phase: Equatable {
        case idle
        /// The picked file is being read and checked off the main thread (GB-138 5.15).
        case reading
        case prompting(Prompt)
        case running
    }

    struct Context {
        var database: AppDatabase
        var settings: AppSettings
        var identity: BackupIdentityStore
        var media: MediaStore
        var onReport: (BackupService.Report) -> Void
    }

    private(set) var phase: Phase = .idle
    private(set) var loadCount = 0
    private(set) var paycheckCount = 0
    private(set) var dieselCount = 0
    /// When the staged file was written (epoch ms); 0 when the file doesn't say.
    private(set) var fileExportedAt: Int64 = 0
    var statusMessage: String?
    var errorMessage: String?

    /// Kept so a test can wait for a restore that outlived the screen.
    private(set) var restoreTask: Task<Void, Never>?
    /// Kept so a test can wait for the background read of a picked file.
    private(set) var stagingTask: Task<Void, Never>?
    /// Bumped whenever a read starts or the session is reset, so a stale read is dropped.
    private var stagingGeneration = 0

    private var preview: BackupService.Preview?
    private let stagedURL: URL
    /// The picked Android .zip, kept until the restore so its photos and scans can be unpacked.
    private let stagedArchiveURL: URL

    init(directory: URL? = nil) {
        let folder = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let token = UUID().uuidString
        stagedURL = folder.appendingPathComponent("pending-restore-\(token).json")
        stagedArchiveURL = folder.appendingPathComponent("pending-restore-\(token).zip")
    }

    var stagedFileExists: Bool {
        FileManager.default.fileExists(atPath: stagedURL.path)
    }

    /// Copies the picked file into the cache and shows the preview. Does not write the journal.
    /// Reading and parsing run off the main thread, so a large backup does not freeze the screen.
    func stage(url: URL, database: AppDatabase) {
        beginReading(database: database) { try BackupService.read(url: url) }
    }

    func stage(data: Data, database: AppDatabase) {
        beginReading(database: database) { data }
    }

    private func beginReading(database: AppDatabase, load: @escaping @Sendable () throws -> Data) {
        if case .running = phase { return }
        if case .reading = phase { return }
        stagingGeneration += 1
        let generation = stagingGeneration
        let staged = stagedURL
        let stagedArchive = stagedArchiveURL
        phase = .reading
        stagingTask = Task { @MainActor in
            defer { if generation == self.stagingGeneration { self.stagingTask = nil } }
            let outcome = await Task.detached(priority: .userInitiated) {
                Self.prepare(load: load)
            }.value
            guard generation == self.stagingGeneration else { return }
            switch outcome {
            case .success(let prepared):
                do {
                    // Copied only once the read is still wanted, so a dismiss during the read leaves no staged file.
                    let preview = prepared.preview
                    try Data(preview.json.utf8).write(to: staged, options: .atomic)
                    try? FileManager.default.removeItem(at: stagedArchive)
                    if BackupZipArchive.isZip(prepared.data) {
                        try prepared.data.write(to: stagedArchive, options: .atomic)
                    }
                    self.preview = preview
                    loadCount = preview.loadCount
                    paycheckCount = preview.paycheckCount
                    dieselCount = preview.dieselCount
                    fileExportedAt = preview.exportedAt
                    phase = .prompting(try openingPrompt(preview, database: database))
                } catch {
                    fail(error)
                }
            case .failure(let error):
                fail(error)
            }
        }
    }

    /// Reads and checks the picked file. Runs on a background thread.
    private nonisolated static func prepare(
        load: @Sendable () throws -> Data
    ) -> Result<(preview: BackupService.Preview, data: Data), Error> {
        do {
            let data = try load()
            return .success((try BackupService.preview(data: data), data))
        } catch {
            return .failure(error)
        }
    }

    func continueAfterUnbound(_ context: Context) {
        guard let preview, case .prompting(.unbound) = phase else { return }
        advanceOrRestore(preview, context: context)
    }

    func continueAfterForeign(_ context: Context) {
        guard let preview, case .prompting(.foreignAccount) = phase else { return }
        advanceOrRestore(preview, context: context)
    }

    /// Replaces the journal from the staged file. A later dismissal of the dialog does not cancel it.
    func confirm(_ context: Context) {
        guard case .prompting = phase, let preview else { return }
        let allowUnbound = preview.unbound
        let allowForeign = preview.accountMismatch
        let url = stagedURL
        let archiveURL = stagedArchiveURL
        phase = .running
        restoreTask = Task { @MainActor in
            defer { self.restoreTask = nil }
            do {
                // Reading the staged file and archive stays off the main thread too (GB-138 5.15).
                let staged = try await Task.detached(priority: .userInitiated) {
                    let json = try String(contentsOf: url, encoding: .utf8)
                    let archive = FileManager.default.fileExists(atPath: archiveURL.path)
                        ? try Data(contentsOf: archiveURL, options: .alwaysMapped)
                        : nil
                    return (json: json, archive: archive)
                }.value
                let json = staged.json
                let archive = staged.archive
                let report = try BackupService.restoreBackupJSON(
                    json,
                    into: context.database,
                    settings: context.settings,
                    identity: context.identity,
                    media: context.media,
                    allowUnboundAccount: allowUnbound,
                    allowForeignAccount: allowForeign,
                    mediaArchive: archive
                )
                self.finish(removing: url)
                context.onReport(report)
                self.statusMessage = String(
                    localized: "settings.backup.success \(report.loads) \(report.paychecks) \(report.diesel)"
                )
            } catch {
                self.finish(removing: url)
                self.errorMessage = Self.message(for: error)
            }
        }
    }

    /// Closes the preview. A restore that already started keeps the staged file until it finishes.
    func dismiss() {
        if case .running = phase { return }
        stagingGeneration += 1
        finish(removing: stagedURL)
    }

    private func openingPrompt(_ preview: BackupService.Preview, database: AppDatabase) throws -> Prompt {
        if preview.unbound { return .unbound }
        if preview.accountMismatch { return .foreignAccount }
        if try BackupService.shouldWarnBeforeRestore(in: database, backupExportedAt: preview.exportedAt) {
            return .localNewer
        }
        return .replace
    }

    private func advanceOrRestore(_ preview: BackupService.Preview, context: Context) {
        do {
            if try BackupService.shouldWarnBeforeRestore(
                in: context.database,
                backupExportedAt: preview.exportedAt
            ) {
                phase = .prompting(.localNewer)
                return
            }
            confirm(context)
        } catch {
            fail(error)
        }
    }

    private func fail(_ error: Error) {
        finish(removing: stagedURL)
        errorMessage = Self.message(for: error)
    }

    private func finish(removing url: URL) {
        stagingGeneration += 1
        preview = nil
        loadCount = 0
        paycheckCount = 0
        dieselCount = 0
        fileExportedAt = 0
        phase = .idle
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: stagedArchiveURL)
    }

    private static func message(for error: Error) -> String {
        if let failure = error as? BackupService.Failure {
            return BackupService.userMessage(for: failure)
        }
        return error.localizedDescription
    }
}

/// Dark card for the restore preview. It is ordinary view state, so a rotation does not dismiss it.
struct BackupRestoreDialog: View {
    var prompt: BackupRestoreSession.Prompt
    var session: BackupRestoreSession
    var context: BackupRestoreSession.Context

    var body: some View {
        ZStack {
            Color.forestBackground.opacity(0.72)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                Text(title)
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(.appBody)
                    .foregroundStyle(Color.forestTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Button {
                        session.dismiss()
                    } label: {
                        Text("action.cancel")
                            .font(.appBody)
                            .foregroundStyle(Color.forestText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.forestSurfaceMuted, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("backupRestoreCancel")
                    Button {
                        commit()
                    } label: {
                        Text(actionTitle)
                            .font(.appBodyMedium)
                            .foregroundStyle(Color.goldOnGold)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.brandGold, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("backupRestoreConfirm")
                }
            }
            .padding(20)
            .background(Color.forestCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("backupRestorePreview")
    }

    private var title: LocalizedStringKey {
        switch prompt {
        case .replace, .foreignAccount, .localNewer:
            "settings.backup.restoreTitle"
        case .unbound:
            "settings.backup.unboundTitle"
        }
    }

    private var actionTitle: LocalizedStringKey {
        switch prompt {
        case .replace, .localNewer:
            "settings.backup.restoreAction"
        case .unbound:
            "settings.backup.unboundAction"
        case .foreignAccount:
            "settings.backup.foreignAction"
        }
    }

    /// What is in the file first, on every prompt (GB-138 5.8), then the warning for this case.
    private var message: String {
        "\(previewText)\n\n\(warning)"
    }

    private var warning: String {
        switch prompt {
        case .replace:
            String(localized: "settings.backup.replaceBody")
        case .unbound:
            String(localized: "settings.backup.unbound")
        case .foreignAccount:
            String(localized: "settings.backup.foreignAccount")
        case .localNewer:
            String(localized: "settings.backup.localNewer")
        }
    }

    private var previewText: String {
        let loads = session.loadCount
        let paychecks = session.paycheckCount
        let fuel = session.dieselCount
        let counts = String(localized: "settings.backup.fileCounts \(loads) \(paychecks) \(fuel)")
        guard session.fileExportedAt > 0 else { return counts }
        let date = ICloudCopyPresentation.dateText(session.fileExportedAt)
        return String(localized: "settings.backup.fileSaved \(date)") + "\n" + counts
    }

    private func commit() {
        switch prompt {
        case .replace, .localNewer:
            session.confirm(context)
        case .unbound:
            session.continueAfterUnbound(context)
        case .foreignAccount:
            session.continueAfterForeign(context)
        }
    }
}

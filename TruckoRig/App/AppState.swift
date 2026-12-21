import Foundation
import Observation
import SwiftUI
import UserNotifications

/// A document copied into the sandbox from Open In, waiting for a type.
struct OpenedInboundFile: Identifiable, Equatable {
    let id = UUID()
    var fileURL: URL
    var text: String
    var fileName: String
    var format: InboundFileFormat
    var contentHash: String
    var suggested: InboundFileKind?
}

/// A chosen type opens the screen Android already uses for that journal.
struct InboundPresentedRoute: Identifiable {
    let id = UUID()
    var kind: Kind
    var contentHash: String? = nil

    enum Kind {
        case addLoad(text: String)
        case dieselSheet(DieselImportDraft)
        case addDiesel(location: String, receipt: String?, text: String?)
        case addPaycheck(text: String, source: String?)
        case expense(UIImage)
        case gallery
    }
}

enum MainTab: String, CaseIterable, Identifiable {
    case journal
    case goal
    case profile

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .journal: return "tab.journal"
        case .goal: return "tab.goal"
        case .profile: return "tab.profile"
        }
    }

    /// Stable id for UI tests. Not a localized string.
    var uiTestID: String {
        switch self {
        case .journal: return "qa.tab.journal"
        case .goal: return "qa.tab.goal"
        case .profile: return "qa.tab.profile"
        }
    }

    var systemImage: String {
        switch self {
        case .journal: return "list.bullet.rectangle"
        case .goal: return "target"
        case .profile: return "person.crop.circle"
        }
    }
}

/// Composition root: builds the object graph for the local store.
///
/// Everything hangs off one instance placed in the SwiftUI environment, which is the whole of the
/// app's dependency injection — no container framework, no hidden singletons.
@MainActor
@Observable
final class AppState {

    let settings: AppSettings
    let persistence: PersistenceController
    let catalog: RecordCatalog
    let premium: PremiumController
    let telegram: TelegramCoordinator
    let icloud: ICloudBackupController
    let lock: AppLock
    let link = DeviceLink()

    /// File restore preview. Outlives the settings screen across rotation and backgrounding.
    let fileRestore = BackupRestoreSession()

    var selectedTab: MainTab = .journal

    /// Screen a widget deep link asked to open. Cleared when the cover dismisses.
    var pendingPresentation: WidgetPresentation?
    /// Set by a ТО alert's "Done": the maintenance screen opens this reminder's Done form once.
    var pendingMaintenanceDoneTaskID: String?

    /// A file opened from Files, Mail, or Telegram that was not a load.
    var pendingOpenedFile: OpenedInboundFile?

    /// Screen opened after the driver picks a type.
    var pendingRoute: InboundPresentedRoute?

    /// Zip, exe, and other files the journals do not read.
    var showUnsupportedFile = false

    /// Loads just imported from the share sheet. The journal draws a gold stroke until this clears.
    var highlightedLoadIDs: Set<UUID> = []

    /// True after the driver refuses the alert that a ТО reminder asked for.
    var maintenanceAlertsDenied = false

    /// A journal read or maintenance save that did not stick. Settings shows this.
    var journalWriteFailure: String?
    /// A shared document stayed in the inbox because the journal could not store it.
    var shareImportFailure: String?

    /// Peak-End overlay for a goal, a delivered load, or a key save. Cleared when the burst ends.
    var cabinWin: CabinWin?

    func noteCabinWin(_ win: CabinWin) {
        cabinWin = win
    }

    func noteJournalFailure(_ error: Error) {
        journalWriteFailure = error.localizedDescription
        AppLog.persistence.error("Journal write failed: \(error.localizedDescription, privacy: .public)")
    }

    /// Active App Store subscription, including the free month. StoreKit is the only source.
    var premiumIsActive: Bool { premium.isActive }

    /// Opens the encrypted journal on this phone and copies a leftover SwiftData file once.
    convenience init() {
        self.init(launching: Self.openLocalStore())
    }

    /// Real launch with a store opened off the main actor (see `TruckoRigApp`).
    convenience init(launching persistence: PersistenceController) {
        let settings = AppSettings(scope: .local)
        self.init(persistence: persistence, settings: settings, premium: PremiumController(), loadsCatalog: false)
    }

    /// Opens the local store: Keychain read, SQLCipher key derivation and the one-time SwiftData copy.
    /// Safe to run off the main actor; nothing here touches UI state.
    nonisolated static func openLocalStore() -> PersistenceController {
        LocalStoreMigration.adoptPreviousAccountIfNeeded()
        return PersistenceController(scope: .local)
    }

    /// Preview and test graph. Does not touch the Keychain, the SwiftData file, or StoreKit.
    ///
    /// `loadsCatalog` is false for the real launch. The app opens the file after the first frame
    /// and reloads the journal once from `prepareJournal()`.
    init(
        persistence: PersistenceController,
        settings: AppSettings? = nil,
        premium: PremiumController? = nil,
        loadsCatalog: Bool = true
    ) {
        let resolved = settings ?? AppSettings(scope: persistence.scope)
        self.settings = resolved
        FeedbackManager.settings = resolved
        self.lock = AppLock(enabled: resolved.appLockEnabled && resolved.onboardingComplete)
        self.persistence = persistence
        let catalog = RecordCatalog()
        if loadsCatalog {
            catalog.reloadNow(from: persistence.database)
        }
        self.catalog = catalog
        let journalSaves = JournalSaveNotifier()
        self.journalSaves = journalSaves
        let controller = premium ?? PremiumController(inactiveStore: nil)
        controller.localeProvider = { [weak resolved] in
            PremiumCopy.locale(for: resolved?.language ?? .system)
        }
        controller.quietHoursProvider = { [weak resolved] in
            guard let resolved else { return (false, QuietHours.defaultStartMinutes, QuietHours.defaultEndMinutes) }
            return (resolved.quietHoursEnabled, resolved.quietStartMinutes, resolved.quietEndMinutes)
        }
        self.premium = controller
        let telegram = TelegramCoordinator(
            database: persistence.database,
            settings: resolved,
            scope: persistence.scope
        )
        self.telegram = telegram
        let icloud = ICloudBackupController()
        // A throwaway in-memory journal must never reach iCloud: a few fresh rows would look
        // "newer" and replace the real backup. Unbound, the controller has nothing to upload
        // or restore into.
        if !persistence.isEphemeral {
            icloud.bind(database: persistence.database, settings: resolved, scope: persistence.scope)
        }
        self.icloud = icloud
        if !persistence.isEphemeral {
            TelegramRuntime.coordinator = telegram
        }
        ICloudBackupRuntime.controller = icloud
        telegram.isPremium = { [weak controller] in controller?.isActive ?? false }
        telegram.onJournalChanged = { [weak self] tables in
            self?.reloadJournal(tables)
        }
        lock.onPasscodeUnavailable = { [weak self] in
            self?.settings.appLockEnabled = false
        }
        icloud.onJournalRestored = { [weak self] in
            self?.reloadJournal()
        }
        journalSaves.deliver = { [weak self] tables in
            self?.reloadJournal(tables)
        }
        catalog.onReadFailure = { [weak self] message in
            self?.journalWriteFailure = message
        }
    }

    @ObservationIgnored private let journalSaves: JournalSaveNotifier

    /// Opens nothing. Fills the catalog once, after the store is already open.
    func prepareJournal() {
        if let failure = JournalLaunchWork.prepare(
            database: persistence.database,
            inheritedName: LocalStoreMigration.inheritedDisplayName,
            language: settings.language,
            weeklyGoal: settings.weeklyGoal
        ) {
            journalWriteFailure = failure
        }
        catalog.reloadNow(from: persistence.database)
    }

    /// Same as `prepareJournal`, but profile setup and the first full read run off the main actor.
    func prepareJournalAsync() async {
        let database = persistence.database
        let inheritedName = LocalStoreMigration.inheritedDisplayName
        let language = settings.language
        let weeklyGoal = settings.weeklyGoal
        let failure = await Task.detached(priority: .userInitiated) {
            JournalLaunchWork.prepare(
                database: database,
                inheritedName: inheritedName,
                language: language,
                weeklyGoal: weeklyGoal
            )
        }.value
        if let failure {
            journalWriteFailure = failure
        }
        await catalog.reloadAsync(from: persistence.database)
    }

    /// Tries the on-disk journal again after a failed open.
    func retryJournal() {
        guard persistence.retryOpen() else { return }
        adoptOpenedJournal()
    }

    /// Replaces a damaged journal file with a new one. The driver has already confirmed.
    func recoverCorruptJournal() {
        guard persistence.recoverCorruptStore() else {
            if let failure = persistence.storeFailure {
                journalWriteFailure = failure
            }
            return
        }
        adoptOpenedJournal()
    }

    private func adoptOpenedJournal() {
        catalog.reloadNow(from: persistence.database)
        icloud.bind(database: persistence.database, settings: settings, scope: persistence.scope)
        icloud.start()
        telegram.launch()
    }

    func bootstrap() {
        installNotificationHandling()
        ShareImportNotifier.shared.onImport = { [weak self] in
            Task { @MainActor in
                self?.importSharedLoads()
            }
        }
        ShareImportNotifier.shared.start()
        importSharedLoads()
        premium.start()
        if !persistence.isEphemeral {
            telegram.launch()
            TelegramBackgroundRegistrar.submit()
        }
        icloud.start()
        link.start()
    }

    /// Reloads the tables a write changed. The SQL runs off the main actor. Widget, share index,
    /// and reminders run only when those tables feed them.
    func reloadJournal(_ tables: JournalTables = .all) {
        catalog.reload(tables, from: persistence.database) { [weak self] in
            self?.publishAfterReload(tables)
        }
    }

    private func publishAfterReload(_ tables: JournalTables) {
        let financeTables: JournalTables = [.loads, .profile, .diesel, .expenses, .maintenance]
        if !tables.isDisjoint(with: financeTables) {
            WidgetBridge.publishWeek(
                loads: catalog.loads,
                finance: catalog.financeRecords(week: settings.truckingWeek),
                settings: settings,
                premium: premium.isActive
            )
        }
        if tables.contains(.loads) {
            ShareImportIndexPublisher.publish(loads: catalog.loads)
        }
        if !tables.isDisjoint(with: [.loads, .paychecks, .diesel, .maintenance]) {
            scheduleReminders()
        }
        icloud.noteLocalChange()
    }

    /// Replaces pending smart reminders. Does not reload the journal.
    func scheduleReminders() {
        reminderTask?.cancel()
        reminderTask = Task { [weak self] in
            guard let self else { return }
            await MaintenanceReminderCenter.sync(self)
        }
    }

    func installNotificationHandling() {
        premium.observeMaintenanceActions { [weak self] action, taskID in
            guard let self else { return }
            MaintenanceReminderCenter.handle(action: action, taskID: taskID, in: self)
        }
        premium.observeNotificationRoutes { [weak self] route in
            Task { @MainActor in self?.open(route) }
        }
        premium.observeGoalTaps { [weak self] in
            Task { @MainActor in self?.open(WidgetDeepLink.url(for: .weeklyGoal)) }
        }
        premium.installNotificationDelegate()
    }

    @ObservationIgnored private var reminderTask: Task<Void, Never>?

    /// Links and files opened before onboarding finishes. They wait so no picker or route
    /// cover shows on top of the first-run screens (GB-138 3.9).
    @ObservationIgnored private var deferredInboundURLs: [URL] = []

    func openWhenOnboarded(_ url: URL) {
        guard settings.onboardingComplete, catalog.hasLoadedOnce else {
            deferredInboundURLs.append(url)
            return
        }
        open(url)
    }

    /// Share inbox and links that arrived while the first journal read was still running.
    /// Importing against an empty catalog would write a second copy of loads already on disk.
    func finishLaunchAfterCatalog() {
        importSharedLoads()
        guard settings.onboardingComplete else { return }
        let waiting = deferredInboundURLs
        deferredInboundURLs = []
        for url in waiting { open(url) }
    }

    /// Called once onboarding completes: opens what waited and pulls the share inbox.
    func releaseDeferredInbound() {
        let waiting = deferredInboundURLs
        deferredInboundURLs = []
        importSharedLoads()
        for url in waiting { open(url) }
    }

    /// Pulls share-sheet loads into the journal. Safe to call when the App Group is missing.
    /// Waits until onboarding is done; the share inbox keeps the loads until then.
    func importSharedLoads() {
        guard settings.onboardingComplete else { return }
        // The share inbox is emptied after an import. Into a journal that saves nothing, that
        // would lose the shared loads, so they wait until the real journal opens.
        guard !persistence.isEphemeral else { return }
        // The first catalog read is still in flight. The inbox keeps the files until it lands.
        guard catalog.hasLoadedOnce else { return }
        let outcome = ShareImportProcessor.receive(
            loads: catalog.loads,
            repository: loadRepository(),
            media: mediaRepository(),
            highlight: { [weak self] ids in self?.highlightedLoadIDs = ids },
            showJournal: { [weak self] in self?.selectedTab = .journal }
        )
        if outcome.failed {
            shareImportFailure = String(localized: "share.import.kept")
        }
        presentTypedHandoff()
    }

    /// Widget and home-screen links. A file URL is an Open In document.
    func open(_ url: URL) {
        if url.isFileURL {
            stageOpenedDocument(url)
            return
        }
        guard let route = WidgetDeepLink.route(from: url) else { return }
        switch route {
        case .home:
            selectedTab = .journal
            pendingPresentation = nil
        case .weeklyGoal:
            selectedTab = .goal
            pendingPresentation = nil
        case .analytics:
            selectedTab = .journal
            pendingPresentation = .analytics
        case .camera:
            selectedTab = .journal
            pendingPresentation = .camera
        case .scanner:
            selectedTab = .journal
            pendingPresentation = .scanner
        case .addDiesel:
            selectedTab = .journal
            pendingPresentation = .addDiesel
        case .addLoad:
            selectedTab = .journal
            pendingPresentation = .addLoad
        }
    }

    /// Copies an Open In file into the sandbox, then the same inbox the share sheet uses.
    func stageOpenedDocument(_ url: URL) {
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
        let text = (try? LoadDocumentText.read(url: copy)) ?? ""
        let name = url.lastPathComponent
        let bytes = (try? Data(contentsOf: copy)) ?? Data()
        let hash = bytes.isEmpty ? name : ShareFileHash.sha256Hex(data: bytes)
        if let root = onceRoot(), InboundOnceStore.isDone(hash, root: root) {
            try? FileManager.default.removeItem(at: copy)
            return
        }
        if pendingOpenedFile?.contentHash == hash {
            try? FileManager.default.removeItem(at: copy)
            return
        }
        let format = InboundFileFormats.detect(fileName: name, header: Data(bytes.prefix(16)))
        let sheet = format == .xlsx && InboundTypeDetection.spreadsheetParsed(bytes, fileName: name)
        let suggested = InboundTypeDetection.preselect(
            text: text, fileName: name, format: format, spreadsheetParsed: sheet
        )
        if InboundFileCatalog.isUnsupported(format) {
            showUnsupportedFile = true
            if let root = onceRoot() { InboundOnceStore.mark(hash, root: root) }
            try? FileManager.default.removeItem(at: copy)
            return
        }
        switch InboundFileGate.decide(text: text, fileName: name, hasFile: !bytes.isEmpty) {
        case .importLoads:
            if let root = onceRoot() { InboundOnceStore.mark(hash, root: root) }
            enqueueOpenedLoad(text: text, bytes: bytes, fileName: name)
            try? FileManager.default.removeItem(at: copy)
            importSharedLoads()
        case .chooseType:
            pendingOpenedFile = OpenedInboundFile(
                fileURL: copy, text: text, fileName: name, format: format,
                contentHash: hash, suggested: suggested
            )
        case .unreadable:
            try? FileManager.default.removeItem(at: copy)
        }
    }

    /// Opens the journal screen for the type the driver picked. The file is not saved twice.
    func fileOpenedDocument(_ file: OpenedInboundFile, as kind: InboundFileKind) {
        guard let destination = InboundFileCatalog.destination(kind, file.format) else { return }
        let bytes = (try? Data(contentsOf: file.fileURL)) ?? Data()
        present(
            destination,
            bytes: bytes,
            text: file.text,
            fileName: file.fileName,
            contentHash: file.contentHash
        )
        try? FileManager.default.removeItem(at: file.fileURL)
        pendingOpenedFile = nil
    }

    /// Marks an inbound file hash as imported only after the driver actually saves it.
    func markInboundDone(_ hash: String?) {
        guard let hash, !hash.isEmpty, let root = onceRoot() else { return }
        InboundOnceStore.mark(hash, root: root)
    }

    func discardOpenedDocument() {
        if let file = pendingOpenedFile {
            try? FileManager.default.removeItem(at: file.fileURL)
        }
        pendingOpenedFile = nil
    }

    private func enqueueOpenedLoad(text: String, bytes: Data, fileName: String) {
        guard case .importLoads(let fields) = InboundFileGate.decide(
            text: text, fileName: fileName, hasFile: !bytes.isEmpty
        ), let root = ShareImportContainer.rootURL() else {
            pendingRoute = InboundPresentedRoute(kind: .addLoad(text: text))
            return
        }
        let inbox = ShareImportInbox(root: root)
        let hash = bytes.isEmpty ? nil : ShareFileHash.sha256Hex(data: bytes)
        for item in fields {
            let record = ShareImportRecord(
                sourceText: text,
                fileSHA256: hash,
                originalFileName: fileName,
                pageCount: 1,
                load: item
            )
            _ = try? inbox.enqueue(record, bytes: bytes.isEmpty ? nil : bytes)
        }
    }

    private func onceRoot() -> URL? {
        if let root = ShareImportContainer.rootURL() { return root }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    }

    private func presentTypedHandoff() {
        guard let root = ShareImportContainer.rootURL() else { return }
        let inbox = ShareImportInbox(root: root)
        guard let record = (try? inbox.pendingTyped())?.first else { return }
        let bytes = (try? inbox.fileData(for: record)) ?? Data()
        let name = record.originalFileName ?? "shared"
        let format = InboundFileFormats.detect(fileName: name, header: Data(bytes.prefix(16)))
        try? inbox.removeTyped(record.id)
        guard let destination = InboundFileCatalog.destination(record.kind, format) else { return }
        let hash = bytes.isEmpty ? nil : ShareFileHash.sha256Hex(data: bytes)
        present(destination, bytes: bytes, text: record.sourceText, fileName: name, contentHash: hash)
    }

    private func present(
        _ destination: InboundFileDestination,
        bytes: Data,
        text: String,
        fileName: String,
        contentHash: String? = nil
    ) {
        let store = MediaStore(scope: persistence.scope)
        switch destination {
        case .addLoad:
            pendingRoute = InboundPresentedRoute(kind: .addLoad(text: text), contentHash: contentHash)
        case .dieselSpreadsheet:
            if let rows = try? DieselWorkbook.rows(from: bytes),
               let parsed = try? DieselSpreadsheetParser.parse(
                rows: rows,
                fileName: fileName,
                week: settings.dieselWeek,
                metricFallback: settings.measurementSystem == .kilometers
               ) {
                let weekRows = catalog.diesel.map {
                    DieselJournalRow(
                        id: $0.id.uuidString,
                        recordedAt: $0.date,
                        sourceFileName: $0.sourceFileName
                    )
                }
                let kept = DieselJournalFilter.existingIDs(
                    weekRows,
                    weekNumber: parsed.weekNumber,
                    year: parsed.year,
                    week: settings.dieselWeek
                )
                let existing = catalog.diesel.filter { kept.contains($0.id.uuidString) }
                pendingRoute = InboundPresentedRoute(
                    kind: .dieselSheet(DieselImportDraft(spreadsheet: parsed, existing: existing)),
                    contentHash: contentHash
                )
            } else {
                present(.dieselReceipt, bytes: bytes, text: text, fileName: fileName, contentHash: contentHash)
                return
            }
        case .dieselReceipt, .dieselDEF:
            let receipt = try? store.writeReceipt(data: bytes, fileName: receiptName(fileName))
            let parsed = DieselTextParser.parse(text)
            let location = InboundFuelLocation.text(
                marksDEF: destination == .dieselDEF,
                location: parsed?.location,
                vendor: parsed?.vendor
            )
            pendingRoute = InboundPresentedRoute(
                kind: .addDiesel(location: location, receipt: receipt, text: text.isEmpty ? nil : text),
                contentHash: contentHash
            )
        case .addPaycheck:
            let source = try? store.writeReceipt(data: bytes, fileName: receiptName(fileName))
            pendingRoute = InboundPresentedRoute(
                kind: .addPaycheck(text: text, source: source),
                contentHash: contentHash
            )
        case .expenses:
            if let image = UIImage(data: bytes) {
                pendingRoute = InboundPresentedRoute(kind: .expense(image), contentHash: contentHash)
            }
        case .galleryTruck, .galleryOther:
            let category: ScanDocumentCategory = destination == .galleryTruck ? .truck : .other
            let media = mediaRepository(store: store)
            if (try? InboundFileCommit.saveGallery(
                bytes: bytes, fileName: fileName, text: text, category: category, media: media
            )) != nil {
                markInboundDone(contentHash)
            }
            pendingRoute = InboundPresentedRoute(kind: .gallery)
        }
        selectedTab = .journal
    }

    private func receiptName(_ fileName: String) -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        let suffix = ext.isEmpty ? "bin" : ext
        return "inbound_\(UUID().uuidString).\(suffix)"
    }

    /// Taps on paycheck / diesel reminders and pickup alarms. Opens a screen, never writes.
    func open(_ route: NotificationTapRoute) {
        switch route {
        case .addPaycheck:
            selectedTab = .journal
            pendingPresentation = .addPaycheck
        case .addDiesel:
            selectedTab = .journal
            pendingPresentation = .addDiesel
        case .load(let id):
            pendingPresentation = nil
            selectedTab = .journal
            if catalog.loads.contains(where: { $0.id == id }) {
                highlightedLoadIDs = [id]
            }
        case .maintenance:
            openMaintenance(doneTaskID: nil)
        case .trial:
            break
        }
    }

    /// Opens the ТО screen over the tabs. With a task id the "Done" form opens on it.
    func openMaintenance(doneTaskID: String?) {
        pendingMaintenanceDoneTaskID = doneTaskID
        selectedTab = .journal
        pendingPresentation = .maintenance
    }

    /// Settings → Delete all data (Android `AccountDeletionService`, G4-13).
    ///
    /// Empties the journal, removes photos, scans and receipts, the Telegram token and pairing,
    /// pending notifications, the widget snapshot and this store's preferences, then returns to
    /// onboarding. iCloud auto-sync is switched off first so the empty journal never replaces the
    /// copy in iCloud; that copy and backup files saved outside the app stay. The subscription
    /// belongs to the Apple ID and is not touched.
    func eraseAllData() throws {
        icloud.setAutoSync(false)
        telegram.forgetEverything()
        try persistence.database.eraseJournal()
        try? FileManager.default.removeItem(at: MediaStore(scope: persistence.scope).root)
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        WidgetBridge.clear()
        highlightedLoadIDs = []
        pendingPresentation = nil
        settings.resetToDefaults()
        lock.clear()
        reloadJournal()
    }

    /// The only way views should obtain a load repository: writes also refresh the journal.
    func loadRepository() -> LoadRepository {
        LoadRepository(
            database: persistence.database,
            week: settings.truckingWeek,
            saves: journalSaves
        )
    }

    func financeRepository() -> FinanceRepository {
        FinanceRepository(
            database: persistence.database,
            week: settings.truckingWeek,
            saves: journalSaves
        )
    }

    func mediaRepository(store: MediaStore? = nil) -> MediaRepository {
        MediaRepository(
            database: persistence.database,
            store: store ?? MediaStore(scope: persistence.scope),
            saves: journalSaves
        )
    }

    /// Writes the weekly gross target to settings and the profile row.
    func setWeeklyGoal(_ amount: Double) {
        settings.weeklyGoal = amount
        if let profile = catalog.profile {
            profile.weeklyGoal = amount
            profile.updatedAt = Date()
            persist(profile)
        }
        reloadJournal(.profile)
    }

    /// Settings follow the profile row after a backup restore.
    func adoptRestoredGoal() {
        catalog.reloadNow(from: persistence.database)
        if let profile = catalog.profile {
            settings.weeklyGoal = profile.weeklyGoal
        }
    }

    func saveProfile(_ profile: DriverProfile) {
        profile.updatedAt = Date()
        persist(profile)
        reloadJournal(.profile)
    }

    /// Same write as `saveProfile`, with the SQLCipher call off the main actor.
    @discardableResult
    func saveProfileOffMain(_ profile: DriverProfile) async -> Bool {
        profile.updatedAt = Date()
        let database = persistence.database
        do {
            try await Task.detached(priority: .userInitiated) {
                try database.save(profile)
            }.value
        } catch {
            return false
        }
        reloadJournal(.profile)
        return true
    }

    /// Saves one row. A failure is logged and shown in Settings instead of being dropped.
    private func persist(_ profile: DriverProfile) {
        do {
            try persistence.database.save(profile)
        } catch {
            noteJournalFailure(error)
        }
    }

}

/// Profile row and imported load fields, safe to run off the main actor during launch.
enum JournalLaunchWork {
    static func prepare(
        database: AppDatabase,
        inheritedName: String?,
        language: AppLanguage,
        weeklyGoal: Double
    ) -> String? {
        if let failure = ensureProfile(
            database: database,
            inheritedName: inheritedName,
            language: language,
            weeklyGoal: weeklyGoal
        ) {
            return failure
        }
        return hydrate(database: database)
    }

    private static func ensureProfile(
        database: AppDatabase,
        inheritedName: String?,
        language: AppLanguage,
        weeklyGoal: Double
    ) -> String? {
        do {
            if try database.fetchSlice(.profile).profile != nil { return nil }
            let profile = DriverProfile(
                name: inheritedName,
                preferredLanguage: language,
                weeklyGoal: weeklyGoal
            )
            try database.save(profile)
            return nil
        } catch {
            AppLog.persistence.error("Journal write failed: \(error.localizedDescription, privacy: .public)")
            return error.localizedDescription
        }
    }

    /// Copies equipment, deadhead and dispute flags that older restores kept only in the backup book.
    private static func hydrate(database: AppDatabase) -> String? {
        let book = BackupIdentityStore.standard().load()
        guard !book.loadExtras.isEmpty else { return nil }
        let loads: [Load]
        do {
            loads = try database.loads()
        } catch {
            AppLog.persistence.error("Journal write failed: \(error.localizedDescription, privacy: .public)")
            return error.localizedDescription
        }
        for load in loads {
            guard let extra = book.loadExtras[load.id.uuidString] else { continue }
            var changed = false
            if load.equipmentType == nil, let type = extra.equipmentType {
                load.equipmentType = type
                changed = true
            }
            if load.deadheadMiles == 0, extra.deadheadMiles > 0 {
                load.deadheadMiles = extra.deadheadMiles
                changed = true
            }
            if !load.disputeApplyToLoad, extra.disputeApplyToLoad {
                load.disputeApplyToLoad = true
                changed = true
            }
            if !load.disputeAmountApplied, extra.disputeAmountApplied {
                load.disputeAmountApplied = true
                changed = true
            }
            if changed {
                do {
                    try database.save(load)
                } catch {
                    AppLog.persistence.error("Journal write failed: \(error.localizedDescription, privacy: .public)")
                    return error.localizedDescription
                }
            }
        }
        return nil
    }
}

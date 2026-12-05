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

    var selectedTab: MainTab = .journal

    /// Screen a widget deep link asked to open. Cleared when the cover dismisses.
    var pendingPresentation: WidgetPresentation?

    /// A file opened from Files, Mail, or Telegram that was not a load.
    var pendingOpenedFile: OpenedInboundFile?

    /// Short confirmation after a chosen type is filed. The journal shows it once.
    var inboundFilingNote: String?

    /// Loads just imported from the share sheet. The journal draws a gold stroke until this clears.
    var highlightedLoadIDs: Set<UUID> = []
    /// The trial touch on screen now (shown once each, see `ReverseTrialPolicy`).
    var pendingTrialTouch: TrialTouch?

    /// True after the driver refuses the alert that a ТО reminder asked for.
    var maintenanceAlertsDenied = false

    /// A journal read or maintenance save that did not stick. Settings shows this.
    var journalWriteFailure: String?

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
        icloud.onJournalRestored = { [weak self] in
            self?.reloadJournal()
        }
        icloud.trialStartedAtMillis = { [weak controller] in controller?.trialStartMillis }
        icloud.onTrialStartRestored = { [weak controller] millis in
            controller?.adoptEarlierTrialStart(millis: millis)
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
        ensureProfileExists()
        hydrateImportedLoadFields()
        catalog.reloadNow(from: persistence.database)
    }

    /// Same as `prepareJournal`, but the first full read runs off the main actor.
    func prepareJournalAsync() async {
        ensureProfileExists()
        hydrateImportedLoadFields()
        await catalog.reloadAsync(from: persistence.database)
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
        if tables.contains(.loads) || tables.contains(.profile) {
            WidgetBridge.publishWeek(loads: catalog.loads, settings: settings, premium: premium.isActive)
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

    /// Pulls share-sheet loads into the journal. Safe to call when the App Group is missing.
    func importSharedLoads() {
        // The share inbox is emptied after an import. Into a journal that saves nothing, that
        // would lose the shared loads, so they wait until the real journal opens.
        guard !persistence.isEphemeral else { return }
        ShareImportProcessor.receive(
            loads: catalog.loads,
            repository: loadRepository(),
            media: mediaRepository(),
            highlight: { [weak self] ids in self?.highlightedLoadIDs = ids },
            showJournal: { [weak self] in self?.selectedTab = .journal }
        )
        let store = MediaStore(scope: persistence.scope)
        InboundFileCommit.receive(
            loads: catalog.loads,
            repository: loadRepository(),
            finance: financeRepository(),
            media: mediaRepository(store: store),
            store: store,
            week: settings.dieselWeek,
            metric: settings.measurementSystem == .kilometers,
            onFiled: { [weak self] result in
                self?.noteFiled(result)
            }
        )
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
        switch InboundFileGate.decide(text: text, fileName: name, hasFile: !bytes.isEmpty) {
        case .importLoads:
            enqueueOpenedLoad(text: text, bytes: bytes, fileName: name)
            try? FileManager.default.removeItem(at: copy)
            importSharedLoads()
        case .chooseType:
            pendingOpenedFile = OpenedInboundFile(fileURL: copy, text: text, fileName: name)
        case .unreadable:
            try? FileManager.default.removeItem(at: copy)
        }
    }

    /// Files the opened document into the section the driver picked.
    func fileOpenedDocument(_ file: OpenedInboundFile, as kind: InboundFileKind) {
        let bytes = (try? Data(contentsOf: file.fileURL)) ?? Data()
        let store = MediaStore(scope: persistence.scope)
        if let result = try? InboundFileCommit.apply(
            kind: kind,
            fileName: file.fileName,
            text: file.text,
            bytes: bytes,
            pageCount: 1,
            loads: catalog.loads,
            repository: loadRepository(),
            finance: financeRepository(),
            media: mediaRepository(store: store),
            store: store,
            week: settings.dieselWeek,
            metric: settings.measurementSystem == .kilometers
        ) {
            noteFiled(result)
        }
        try? FileManager.default.removeItem(at: file.fileURL)
        pendingOpenedFile = nil
        reloadJournal()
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
            let store = MediaStore(scope: persistence.scope)
            if let result = try? InboundFileCommit.apply(
                kind: .load,
                fileName: fileName,
                text: text,
                bytes: bytes,
                pageCount: 1,
                loads: catalog.loads,
                repository: loadRepository(),
                finance: financeRepository(),
                media: mediaRepository(store: store),
                store: store,
                week: settings.dieselWeek,
                metric: settings.measurementSystem == .kilometers
            ) {
                noteFiled(result)
                reloadJournal()
            }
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

    private func noteFiled(_ result: InboundFileCommit.Result) {
        if !result.loadIDs.isEmpty {
            highlightedLoadIDs = Set(result.loadIDs)
            selectedTab = .journal
        }
        inboundFilingNote = result.section.rawValue
        selectedTab = .journal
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
        case .trial, .maintenance:
            break
        }
    }

    /// Checks whether one of the three trial touches is due after this action, and queues it.
    /// It counts as shown once its sheet appears (`markTrialTouchShown`), so it never repeats.
    func noteTrialTrigger(_ trigger: TrialTrigger, now: Date = Date()) {
        guard pendingTrialTouch == nil, premium.didRefresh, settings.onboardingComplete,
              !persistence.isEphemeral else { return }
        let store = UpsellStore(scope: persistence.scope)
        guard let touch = ReverseTrialPolicy.dueTouch(
            start: premium.trialStart,
            now: now,
            subscribed: premium.subscriptionActive,
            shown: store.shownTouches,
            trigger: trigger
        ) else { return }
        pendingTrialTouch = touch
    }

    func markTrialTouchShown(_ touch: TrialTouch) {
        UpsellStore(scope: persistence.scope).markShown(touch.key)
    }

    /// Journal numbers since the trial started, for the touch texts.
    func trialValueReport() -> TrialValueReport {
        let start = premium.trialStart ?? .distantPast
        let loads = catalog.loads.filter { $0.date >= start && !$0.isCancelled }
        return TrialValueReport(
            loads: loads.count,
            gross: loads.reduce(0) { $0 + $1.totalRate },
            diesel: catalog.diesel.filter { $0.date >= start }.reduce(0) { $0 + $1.totalCost },
            miles: loads.reduce(0) { $0 + $1.totalMiles }
        )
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

    /// Exactly one profile row; created lazily on first launch.
    /// Copies equipment, deadhead and dispute flags that older restores kept only in the backup book.
    private func hydrateImportedLoadFields() {
        let book = BackupIdentityStore.standard().load()
        guard !book.loadExtras.isEmpty else { return }
        let loads: [Load]
        do {
            loads = try persistence.database.loads()
        } catch {
            noteJournalFailure(error)
            return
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
                persist(load)
            }
        }
    }

    private func ensureProfileExists() {
        do {
            if try persistence.database.fetchSlice(.profile).profile != nil { return }
        } catch {
            noteJournalFailure(error)
            return
        }
        let profile = DriverProfile(
            name: LocalStoreMigration.inheritedDisplayName,
            preferredLanguage: settings.language,
            weeklyGoal: settings.weeklyGoal
        )
        persist(profile)
    }

    /// Saves one row. A failure is logged and shown in Settings instead of being dropped.
    private func persist(_ profile: DriverProfile) {
        do {
            try persistence.database.save(profile)
        } catch {
            noteJournalFailure(error)
        }
    }

    private func persist(_ load: Load) {
        do {
            try persistence.database.save(load)
        } catch {
            noteJournalFailure(error)
        }
    }
}

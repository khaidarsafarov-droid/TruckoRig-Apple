import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Language, week start, RPM bands and backup.
struct SettingsView: View {

    @Environment(AppState.self) private var appState

    @State private var exportDocument = BackupJSONDocument()
    @State private var exportName = "TruckoRig_Backup"
    @State private var exportLoadCount = 0
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var showTelegramToken = false
    @State private var showTelegramPaywall = false
    /// Bumped after a backup file is saved so the status row re-reads the time.
    @State private var fileBackupRevision = 0

    private var settings: AppSettings { appState.settings }

    /// Same text as Android "Share the app": intro, Google Play and App Store links.
    static var shareAppText: String {
        StoreListings.shareText(
            intro: String(localized: "settings.shareApp.intro"),
            androidLabel: String(localized: "settings.shareApp.androidLabel"),
            iosLabel: String(localized: "settings.shareApp.iosLabel"),
            playURL: StoreListings.playStoreHTTPSURL(),
            appStoreURL: StoreListings.appStoreHTTPSURL()
        )
    }

    private var quietRange: String {
        let start = quietClock(settings.quietStartHour)
        let end = quietClock(settings.quietEndHour)
        return String(localized: "settings.quiet.range \(start) \(end)")
    }

    /// 12-hour in a US locale, 24-hour where the locale says so. Not a fixed `%02d:00`.
    private func quietClock(_ hour: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let date = calendar.date(from: DateComponents(timeZone: .current, hour: hour, minute: 0)) ?? Date()
        return date.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened)
                .locale(AppLocale.locale)
        )
    }

    private func quietHour(_ title: LocalizedStringKey, hour: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(quietClock(hour.wrappedValue))
                    .foregroundStyle(Color.forestPrimary)
                    .monospacedDigit()
            }
            Slider(
                value: Binding(
                    get: { Double(hour.wrappedValue) },
                    set: { hour.wrappedValue = Int($0.rounded()) }
                ),
                in: 0...23,
                step: 1
            )
        }
    }

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                BackupStatusRow(fileRevision: fileBackupRevision)
            }

            Section("settings.appearance") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("settings.theme.title")
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestText)
                    HStack(spacing: 8) {
                        ForEach(AppThemeMode.allCases) { mode in
                            Button {
                                settings.themeMode = mode
                            } label: {
                                Text(mode.titleKey)
                                    .font(.appCaptionMedium)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .padding(.horizontal, 4)
                                    .foregroundStyle(settings.themeMode == mode ? Color.forestOnPrimary : Color.forestText)
                                    .background(
                                        settings.themeMode == mode
                                            ? AnyShapeStyle(Color.forestPrimary)
                                            : AnyShapeStyle(Color.forestSurfaceMuted),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(mode.uiTestID)
                            .accessibilityAddTraits(settings.themeMode == mode ? .isSelected : AccessibilityTraits())
                        }
                    }
                }
                NavigationLink {
                    WidgetSettingsView()
                } label: {
                    Label("widget.configure.title", systemImage: "rectangle.3.group")
                }
                .accessibilityIdentifier("qa.settings.widget")
                if settings.themeMode.showsOledToggle {
                    Toggle("settings.oled.title", isOn: $settings.oledDark)
                    Text("settings.oled.subtitle")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
            }

            Section("settings.general") {
                Picker("settings.language", selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                .accessibilityIdentifier("qa.settings.language")
                VStack(alignment: .leading, spacing: 8) {
                    Text("settings.units")
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestText)
                    HStack(spacing: 8) {
                        ForEach(MeasurementSystem.allCases, id: \.self) { system in
                            Button {
                                settings.chooseMeasurementSystem(system)
                            } label: {
                                Text(UnitCopy.settingsUnit(system))
                                    .font(.appCaptionMedium)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .padding(.horizontal, 4)
                                    .foregroundStyle(
                                        settings.measurementSystem == system
                                            ? Color.forestOnPrimary
                                            : Color.forestText
                                    )
                                    .background(
                                        settings.measurementSystem == system
                                            ? AnyShapeStyle(Color.forestPrimary)
                                            : AnyShapeStyle(Color.forestSurfaceMuted),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(system == .miles ? "qa.units.miles" : "qa.units.kilometers")
                            .accessibilityAddTraits(settings.measurementSystem == system ? .isSelected : AccessibilityTraits())
                        }
                    }
                    Text("settings.units.hint")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                Picker("settings.weekStart", selection: $settings.weekStart) {
                    ForEach(WeekStartDay.allCases, id: \.self) { day in
                        Text(weekdayName(day)).tag(day)
                    }
                }
                .accessibilityIdentifier("qa.settings.weekStart")
                .onChange(of: settings.weekStart) { reindexWeeks() }
                Text("settings.weekStart.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                Picker("settings.dieselWeekStart", selection: $settings.dieselWeekStart) {
                    ForEach(WeekStartDay.allCases, id: \.self) { day in
                        Text(weekdayName(day)).tag(day)
                    }
                }
                .accessibilityIdentifier("qa.settings.dieselWeek")
                Text("settings.dieselWeekStart.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                Toggle("settings.reduceMotion", isOn: $settings.reduceMotion)
                    .accessibilityIdentifier("qa.settings.motion")
                Text("settings.reduceMotion.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                Toggle(isOn: $settings.soundEnabled) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("settings.sound.title")
                            Text("settings.sound.subtitle")
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
                    } icon: { Image(systemName: "speaker.wave.2") }
                }
                .onChange(of: settings.soundEnabled) { _, isOn in
                    if isOn { FeedbackManager.previewSound() }
                }
                .accessibilityIdentifier("qa.settings.sound")
                Toggle(isOn: $settings.vibrationEnabled) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("settings.vibration.title")
                            Text("settings.vibration.subtitle")
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
                    } icon: { Image(systemName: "iphone.radiowaves.left.and.right") }
                }
                .onChange(of: settings.vibrationEnabled) { _, isOn in
                    if isOn { FeedbackManager.previewVibration() }
                }
                .accessibilityIdentifier("qa.settings.vibration")
            }

            Section {
                Toggle("settings.notify.missing", isOn: $settings.notifyMissingWeek)
                    .accessibilityIdentifier("qa.settings.notifyMissing")
                Text("settings.notify.missing.subtitle")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                Toggle("settings.notify.maintenance", isOn: $settings.notifyMaintenance)
                    .accessibilityIdentifier("qa.settings.notifyMaintenance")
                Text("settings.notify.maintenance.subtitle")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                Toggle("settings.quiet.title", isOn: $settings.quietHoursEnabled)
                    .accessibilityIdentifier("qa.settings.quiet")
                Text("settings.quiet.desc")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                if settings.quietHoursEnabled {
                    quietHour("settings.quiet.start", hour: $settings.quietStartHour)
                    quietHour("settings.quiet.end", hour: $settings.quietEndHour)
                    Text(quietRange)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                } else {
                    Text("settings.quiet.off")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
            }
            .onChange(of: settings.notifyMissingWeek) { appState.scheduleReminders() }
            .onChange(of: settings.notifyMaintenance) { appState.scheduleReminders() }
            .onChange(of: settings.quietHoursEnabled) { appState.scheduleReminders() }
            .onChange(of: settings.quietStartHour) { appState.scheduleReminders() }
            .onChange(of: settings.quietEndHour) { appState.scheduleReminders() }

            Section(UnitCopy.settingsRate(settings.measurementSystem)) {
                SoftNumberField(
                    title: "settings.rpm.min",
                    value: UnitEntry.perDistance(stored: $settings.rpmMinProfit, system: settings.measurementSystem),
                    fieldID: "qa.settings.rpmMin"
                )
                SoftNumberField(
                    title: "settings.rpm.target",
                    value: UnitEntry.perDistance(stored: $settings.rpmTargetProfit, system: settings.measurementSystem),
                    fieldID: "qa.settings.rpmTarget"
                )
                if let failure = settings.rpmThresholds.validationFailure {
                    Text(failure.localizedMessage)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                }
            }

            Section("settings.backup") {
                Text("settings.backup.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                Button("settings.backup.export") { exportBackup() }
                SettingsJournalExport()
                Button("settings.backup.import") { isImporting = true }
                Text("settings.backup.restoreHint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }

            AppLockSection()

            #if !SIDELOAD
            ICloudBackupSection()
            #endif

            TelegramSettingsSection(
                showTokenDialog: $showTelegramToken,
                showPaywall: $showTelegramPaywall
            )

            Section {
                SettingsPremiumSection()
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
            }

            Section("settings.more") {
                NavigationLink { PrivacyView() } label: { Label("screen.privacy", systemImage: "lock") }
                    .accessibilityIdentifier("qa.settings.privacy")
                NavigationLink { AboutView() } label: { Label("screen.about", systemImage: "info.circle") }
                    .accessibilityIdentifier("qa.settings.about")
                NavigationLink { ImprovementFeedbackView() } label: { Label("improve.title", systemImage: "envelope") }
                    .accessibilityIdentifier("qa.settings.feedback")
                ShareLink(
                    item: Self.shareAppText,
                    subject: Text("settings.shareApp.chooser"),
                    message: Text("settings.shareApp.chooser")
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("settings.shareApp.title", systemImage: "square.and.arrow.up")
                        Text("settings.shareApp.subtitle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("settingsShareApp")
            }

            DeleteAllDataSection(onExportBackup: { exportBackup() })

            Section("settings.about") {
                LabeledContent("settings.about.version", value: Self.appVersion)
                LegalDocumentLinks()
                SupportContactRow()
                LabeledContent("settings.about.account", value: appState.persistence.scope.storeKey)
                if !AppFont.isBundled {
                    Text("settings.about.fontFallback")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                if let failure = appState.persistence.storeFailure {
                    Text("settings.about.storeFailure \(failure)")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                }
                if let failure = appState.journalWriteFailure {
                    Text("settings.about.storeFailure \(failure)")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                }
            }
        }
        .keyboardDismissable()
        .navigationTitle("screen.settings")
        .scrollContentBackground(.hidden)
        .forestBackground()
        .sheet(isPresented: $showTelegramToken) {
            TelegramTokenSheet(onClose: { showTelegramToken = false })
                .environment(appState)
        }
        .sheet(isPresented: $showTelegramPaywall) {
            PremiumPaywallSheet(entry: .telegram, onClose: { showTelegramPaywall = false })
                .environment(appState)
        }
        .onAppear { SettingsChrome.install() }
        .onDisappear { SettingsChrome.remove() }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: exportName
        ) { result in
            switch result {
            case .success(let url):
                FileBackupStamp.markExported()
                fileBackupRevision += 1
                statusMessage = String(
                    localized: "settings.backup.saved \(exportLoadCount) \(url.lastPathComponent)"
                )
            case .failure(let error):
                if !Self.isCancellation(error) { errorMessage = error.localizedDescription }
            }
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.json, .plainText, .text, .data]
        ) { result in
            switch result {
            case .success(let url): inspectImport(url)
            case .failure(let error):
                if !Self.isCancellation(error) { errorMessage = error.localizedDescription }
            }
        }
        .overlay {
            if case .prompting(let prompt) = appState.fileRestore.phase {
                BackupRestoreDialog(prompt: prompt, session: appState.fileRestore, context: restoreContext)
            } else if case .running = appState.fileRestore.phase {
                ProgressView()
                    .controlSize(.large)
                    .tint(Color.brandGold)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.forestBackground.opacity(0.72))
            }
        }
        .alert(
            "error.title",
            isPresented: .isPresented($errorMessage),
            actions: { Button("action.ok") {} },
            message: { Text(errorMessage ?? "") }
        )
        .alert(
            "settings.backup.done",
            isPresented: .isPresented($statusMessage),
            actions: { Button("action.ok") {} },
            message: { Text(statusMessage ?? "") }
        )
        .alert(
            "settings.backup.done",
            isPresented: Binding(
                get: { appState.fileRestore.statusMessage != nil },
                set: { if !$0 { appState.fileRestore.statusMessage = nil } }
            ),
            actions: { Button("action.ok") {} },
            message: { Text(appState.fileRestore.statusMessage ?? "") }
        )
        .alert(
            "error.title",
            isPresented: Binding(
                get: { appState.fileRestore.errorMessage != nil },
                set: { if !$0 { appState.fileRestore.errorMessage = nil } }
            ),
            actions: { Button("action.ok") {} },
            message: { Text(appState.fileRestore.errorMessage ?? "") }
        )
    }

    private static var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }

    private func weekdayName(_ day: WeekStartDay) -> String {
        let symbols = Calendar.current.weekdaySymbols
        let index = day.calendarWeekday - 1
        return symbols.indices.contains(index) ? symbols[index].capitalized : day.rawValue
    }

    /// Week numbers are cached on every load, so switching the week start has to refile them.
    private func reindexWeeks() {
        do {
            try WeekReindexer.reindex(in: appState.persistence.database, week: appState.settings.truckingWeek)
            appState.reloadJournal()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func exportBackup() {
        let database = appState.persistence.database
        let settings = appState.settings
        Task {
            do {
                let file = try await Task.detached(priority: .userInitiated) {
                    try BackupService.exportFile(
                        from: database,
                        settings: settings,
                        identity: BackupIdentityStore.standard()
                    )
                }.value
                exportDocument = BackupJSONDocument(data: file.data)
                exportLoadCount = file.loadCount
                exportName = file.fileName.hasSuffix(".json") ? String(file.fileName.dropLast(5)) : file.fileName
                isExporting = true
            } catch let error as BackupService.Failure {
                errorMessage = BackupService.userMessage(for: error)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private var restoreContext: BackupRestoreSession.Context {
        BackupRestoreSession.Context(
            database: appState.persistence.database,
            settings: appState.settings,
            identity: BackupIdentityStore.standard(),
            media: MediaStore(scope: appState.persistence.scope),
            onReport: { _ in
                appState.reloadJournal()
            }
        )
    }

    private func inspectImport(_ url: URL) {
        appState.fileRestore.stage(url: url, database: appState.persistence.database)
    }

    private static func isCancellation(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == NSCocoaErrorDomain && ns.code == NSUserCancelledError
    }
}

/// Grouped settings rows stay on the Midnight & Gold card instead of the system light fill.
enum SettingsChrome {
    static func install() {
        UITableView.appearance().backgroundColor = CabinUIColors.adaptive(
            light: ThemePalette.backgroundLight,
            dark: ThemePalette.backgroundDark
        )
        UITableViewCell.appearance().backgroundColor = CabinUIColors.adaptive(
            light: ThemePalette.surfaceLight,
            dark: ThemePalette.surfaceDark
        )
    }

    static func remove() {
        UITableView.appearance().backgroundColor = nil
        UITableViewCell.appearance().backgroundColor = nil
    }
}

/// JSON document handed to the Files exporter. The suggested name supplies the `.json` extension.
struct BackupJSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Backup file waiting to be shared.
struct ExportedBackup: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// `UIActivityViewController` for sharing the exported backup.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

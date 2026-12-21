import SwiftUI
import UserNotifications
import UIKit
import UniformTypeIdentifiers

// Settings subpages. Each one is a short Form opened from the Settings hub.

/// Backup file, CSV export, and iCloud backup on one page.
struct SettingsBackupPage: View {
    @State private var exportRequest = 0
    @State private var importRequest = 0

    var body: some View {
        Form {
            Section {
                BackupStatusRow()
            }
            Section("settings.backup") {
                Text("settings.backup.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                Button("settings.backup.export") { exportRequest += 1 }
                    .accessibilityIdentifier("qa.settings.backup.export")
                SettingsJournalExport()
                Button("settings.backup.import") { importRequest += 1 }
                    .accessibilityIdentifier("qa.settings.backup.import")
                Text("settings.backup.restoreHint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            #if !SIDELOAD
            ICloudBackupSection()
            #endif
        }
        .navigationTitle("settings.page.backup")
        .navigationBarTitleDisplayMode(.inline)
        .settingsPageChrome()
        .modifier(BackupFileFlow(exportRequest: $exportRequest, importRequest: $importRequest, handlesRestore: true))
    }
}

/// Loads week and diesel week start.
struct SettingsWeeksPage: View {
    @Environment(AppState.self) private var appState
    @State private var errorMessage: String?
    /// A picked day waits for "Recalculate weeks", like Android WeekStartConfirmDialog (GB-138 4.4).
    @State private var pendingWeekStart: WeekStartDay?
    @State private var pendingDieselWeekStart: WeekStartDay?

    var body: some View {
        @Bindable var settings = appState.settings
        Form {
            Section {
                Picker("settings.weekStart", selection: Binding(
                    get: { settings.weekStart },
                    set: { day in if day != settings.weekStart { pendingWeekStart = day } }
                )) {
                    ForEach(WeekStartDay.allCases, id: \.self) { day in
                        Text(SettingsFormat.weekday(day)).tag(day)
                    }
                }
                .accessibilityIdentifier("qa.settings.weekStart")
                .onChange(of: settings.weekStart) { reindexWeeks() }
                .confirmationDialog(
                    "settings.weekStart.confirm.title",
                    isPresented: .isPresented($pendingWeekStart),
                    titleVisibility: .visible
                ) {
                    Button("settings.weekStart.confirm.apply") {
                        if let day = pendingWeekStart { settings.weekStart = day }
                        pendingWeekStart = nil
                    }
                    Button("action.cancel", role: .cancel) { pendingWeekStart = nil }
                } message: {
                    Text("settings.weekStart.confirm.message")
                }
                Text("settings.weekStart.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                Picker("settings.dieselWeekStart", selection: Binding(
                    get: { settings.dieselWeekStart },
                    set: { day in if day != settings.dieselWeekStart { pendingDieselWeekStart = day } }
                )) {
                    ForEach(WeekStartDay.allCases, id: \.self) { day in
                        Text(SettingsFormat.weekday(day)).tag(day)
                    }
                }
                .accessibilityIdentifier("qa.settings.dieselWeek")
                // Diesel weeks feed the journal, widgets and last-week reminders too (GB-138 4.4).
                .onChange(of: settings.dieselWeekStart) {
                    reindexWeeks()
                    appState.scheduleReminders()
                }
                .confirmationDialog(
                    "settings.weekStart.confirm.title",
                    isPresented: .isPresented($pendingDieselWeekStart),
                    titleVisibility: .visible
                ) {
                    Button("settings.weekStart.confirm.apply") {
                        if let day = pendingDieselWeekStart { settings.dieselWeekStart = day }
                        pendingDieselWeekStart = nil
                    }
                    Button("action.cancel", role: .cancel) { pendingDieselWeekStart = nil }
                } message: {
                    Text("settings.weekStart.confirm.message")
                }
                Text("settings.dieselWeekStart.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
        .navigationTitle("settings.page.weeks")
        .navigationBarTitleDisplayMode(.inline)
        .settingsPageChrome()
        .alert(
            "error.title",
            isPresented: .isPresented($errorMessage),
            actions: { Button("action.ok") {} },
            message: { Text(errorMessage ?? "") }
        )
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
}

/// RPM color thresholds.
struct SettingsRPMPage: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var settings = appState.settings
        Form {
            Section {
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
        }
        .navigationTitle(UnitCopy.settingsRate(settings.measurementSystem))
        .navigationBarTitleDisplayMode(.inline)
        .settingsPageChrome()
    }
}

/// Telegram bot import (Premium).
struct SettingsTelegramPage: View {
    @Environment(AppState.self) private var appState
    @State private var showTelegramToken = false
    @State private var showTelegramPaywall = false

    var body: some View {
        Form {
            TelegramSettingsSection(
                showTokenDialog: $showTelegramToken,
                showPaywall: $showTelegramPaywall
            )
        }
        .navigationTitle("settings.telegram.title")
        .navigationBarTitleDisplayMode(.inline)
        .settingsPageChrome()
        .sheet(isPresented: $showTelegramToken) {
            TelegramTokenSheet(onClose: { showTelegramToken = false })
                .environment(appState)
        }
        .sheet(isPresented: $showTelegramPaywall) {
            PremiumPaywallSheet(entry: .telegram, onClose: { showTelegramPaywall = false })
                .environment(appState)
        }
    }
}

/// Reminders and quiet hours.
struct SettingsNotificationsPage: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    /// Same switch as the goal editor (GB-138 7.12).
    @AppStorage(GoalPlanKeys.nudges) private var goalNudgesOn = true
    @State private var notificationsOff = false

    var body: some View {
        @Bindable var settings = appState.settings
        Form {
            if notificationsOff {
                // GB-138 7.11: say so when iOS blocks every reminder, with the way to fix it.
                Section {
                    Label("settings.notify.blocked", systemImage: "bell.slash")
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestWarning)
                    Button {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    } label: {
                        // 7.17: a full settings row with an icon and a chevron, not a loose text link.
                        HStack {
                            Label("settings.notify.openSystem", systemImage: "gear")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("qa.settings.notify.openSystem")
                }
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
                Toggle("goal.nudges.toggle", isOn: $goalNudgesOn)
                    .accessibilityIdentifier("qa.settings.goalNudges")
                Text("goal.nudges.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                Toggle(isOn: $settings.quietHoursEnabled) {
                    // 7.17: a crescent moon, not the calendar icon.
                    Label("settings.quiet.title", systemImage: "moon.fill")
                }
                    .accessibilityIdentifier("qa.settings.quiet")
                Text("settings.quiet.desc")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                if settings.quietHoursEnabled {
                    quietTime("settings.quiet.start", minutes: $settings.quietStartMinutes)
                        .accessibilityIdentifier("qa.settings.quietStart")
                    quietTime("settings.quiet.end", minutes: $settings.quietEndMinutes)
                        .accessibilityIdentifier("qa.settings.quietEnd")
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
            .onChange(of: settings.quietStartMinutes) { appState.scheduleReminders() }
            .onChange(of: settings.quietEndMinutes) { appState.scheduleReminders() }
            .onChange(of: goalNudgesOn) { _, isOn in
                if !isOn {
                    UNUserNotificationCenter.current()
                        .removePendingNotificationRequests(withIdentifiers: GoalNudgeCenter.identifiers)
                }
                appState.scheduleReminders()
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            notificationsOff = status == .denied
        }
        .navigationTitle("settings.page.notifications")
        .navigationBarTitleDisplayMode(.inline)
        .settingsPageChrome()
    }

    private var quietRange: String {
        let start = quietClock(appState.settings.quietStartMinutes)
        let end = quietClock(appState.settings.quietEndMinutes)
        return String(localized: "settings.quiet.range \(start) \(end)")
    }

    /// 12-hour in a US locale, 24-hour where the locale says so. Not a fixed `%02d:00`.
    private func quietClock(_ minutes: Int) -> String {
        quietDate(minutes).formatted(
            Date.FormatStyle(date: .omitted, time: .shortened)
                .locale(AppLocale.locale)
        )
    }

    private func quietDate(_ minutes: Int) -> Date {
        let value = QuietHours.normalize(minutes)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = DateComponents(
            timeZone: .current,
            hour: value / QuietHours.minutesPerHour,
            minute: value % QuietHours.minutesPerHour
        )
        return calendar.date(from: parts) ?? Date()
    }

    /// Hour and minute, so 22:30 → 06:15 works (Android stores the same minutes).
    private func quietTime(_ title: LocalizedStringKey, minutes: Binding<Int>) -> some View {
        DatePicker(
            title,
            selection: Binding(
                get: { quietDate(minutes.wrappedValue) },
                set: { date in
                    let clock = Calendar.current.dateComponents([.hour, .minute], from: date)
                    minutes.wrappedValue = QuietHours.normalize(
                        (clock.hour ?? 0) * QuietHours.minutesPerHour + (clock.minute ?? 0)
                    )
                }
            ),
            displayedComponents: .hourAndMinute
        )
        .environment(\.locale, AppLocale.locale)
    }
}

/// Theme, OLED black, widget, motion, sound, and vibration.
struct SettingsAppearancePage: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var settings = appState.settings
        Form {
            Section("settings.theme.title") {
                HStack(spacing: 8) {
                    ForEach(AppThemeMode.allCases) { mode in
                        Button {
                            settings.themeMode = mode
                        } label: {
                            Text(mode.titleKey)
                                .font(.appBodyMedium)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, minHeight: 48)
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
                if settings.themeMode.showsOledToggle {
                    Toggle("settings.oled.title", isOn: $settings.oledDark)
                    Text("settings.oled.subtitle")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                NavigationLink {
                    WidgetSettingsView()
                } label: {
                    Label("widget.configure.title", systemImage: "rectangle.3.group")
                }
                .accessibilityIdentifier("qa.settings.widget")
            }

            Section {
                Toggle("settings.reduceMotion", isOn: $settings.reduceMotion)
                    .accessibilityIdentifier("qa.settings.motion")
                    .animation(.easeInOut(duration: 0.2), value: settings.reduceMotion)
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
                    } icon: { Image(systemName: "speaker.wave.2").accessibilityHidden(true) }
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
                    } icon: { Image(systemName: "iphone.radiowaves.left.and.right").accessibilityHidden(true) }
                }
                .onChange(of: settings.vibrationEnabled) { _, isOn in
                    if isOn { FeedbackManager.previewVibration() }
                }
                .accessibilityIdentifier("qa.settings.vibration")
            }
        }
        .navigationTitle("settings.appearance")
        .navigationBarTitleDisplayMode(.inline)
        .settingsPageChrome()
    }
}

/// App language and distance units.
struct SettingsLanguagePage: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var settings = appState.settings
        Form {
            Section {
                Picker("settings.language", selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                .accessibilityIdentifier("qa.settings.language")
            }
            Section("settings.units") {
                HStack(spacing: 8) {
                    ForEach(MeasurementSystem.allCases, id: \.self) { system in
                        Button {
                            settings.chooseMeasurementSystem(system)
                        } label: {
                            Text(UnitCopy.settingsUnit(system))
                                .font(.appBodyMedium)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, minHeight: 48)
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
                        .accessibilityAddTraits(
                            settings.measurementSystem == system ? .isSelected : AccessibilityTraits()
                        )
                    }
                }
                Text("settings.units.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
        .navigationTitle("settings.page.language")
        .navigationBarTitleDisplayMode(.inline)
        .settingsPageChrome()
    }
}

/// Face ID / Touch ID / passcode lock.
struct SettingsSecurityPage: View {
    var body: some View {
        Form {
            AppLockSection()
        }
        .navigationTitle("settings.security")
        .navigationBarTitleDisplayMode(.inline)
        .settingsPageChrome()
    }
}

/// Backup file export for any Settings page, plus import and restore on the Backup page.
/// Errors are alerts with the reason, never silent.
struct BackupFileFlow: ViewModifier {
    @Environment(AppState.self) private var appState
    @Binding var exportRequest: Int
    @Binding var importRequest: Int
    var handlesRestore: Bool

    @State private var exportDocument = BackupJSONDocument()
    @State private var exportName = "TruckoRig_Backup"
    @State private var exportLoadCount = 0
    @State private var exportIsArchive = false
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: exportRequest) { exportBackup() }
            .onChange(of: importRequest) { isImporting = true }
            .fileExporter(
                isPresented: $isExporting,
                document: exportDocument,
                contentType: exportIsArchive ? .zip : .json,
                defaultFilename: exportName
            ) { result in
                switch result {
                case .success(let url):
                    FileBackupStamp.markExported()
                    statusMessage = String(
                        localized: "settings.backup.saved \(exportLoadCount) \(url.lastPathComponent)"
                    )
                case .failure(let error):
                    if !Self.isCancellation(error) { errorMessage = error.localizedDescription }
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.json, .zip, .plainText, .text, .data]
            ) { result in
                switch result {
                case .success(let url):
                    appState.fileRestore.stage(url: url, database: appState.persistence.database)
                case .failure(let error):
                    if !Self.isCancellation(error) { errorMessage = error.localizedDescription }
                }
            }
            .overlay {
                if handlesRestore {
                    restoreOverlay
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
                    get: { handlesRestore && appState.fileRestore.statusMessage != nil },
                    set: { if !$0 { appState.fileRestore.statusMessage = nil } }
                ),
                actions: { Button("action.ok") {} },
                message: { Text(appState.fileRestore.statusMessage ?? "") }
            )
            .alert(
                "error.title",
                isPresented: Binding(
                    get: { handlesRestore && appState.fileRestore.errorMessage != nil },
                    set: { if !$0 { appState.fileRestore.errorMessage = nil } }
                ),
                actions: { Button("action.ok") {} },
                message: { Text(appState.fileRestore.errorMessage ?? "") }
            )
    }

    @ViewBuilder
    private var restoreOverlay: some View {
        if case .prompting(let prompt) = appState.fileRestore.phase {
            BackupRestoreDialog(prompt: prompt, session: appState.fileRestore, context: restoreContext)
        } else if case .running = appState.fileRestore.phase {
            ProgressView()
                .controlSize(.large)
                .tint(Color.brandGold)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.forestBackground.opacity(0.72))
        } else if case .reading = appState.fileRestore.phase {
            ProgressView()
                .controlSize(.large)
                .tint(Color.brandGold)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.forestBackground.opacity(0.72))
        }
    }

    private func exportBackup() {
        let database = appState.persistence.database
        let settings = appState.settings
        // Photos and scans go along in a .zip that Android opens too (GB-138 5.1).
        let media = MediaStore(scope: appState.persistence.scope)
        Task {
            do {
                let file = try await Task.detached(priority: .userInitiated) {
                    try BackupService.exportFile(
                        from: database,
                        settings: settings,
                        identity: BackupIdentityStore.standard(),
                        media: media
                    )
                }.value
                exportDocument = BackupJSONDocument(data: file.data)
                exportLoadCount = file.loadCount
                exportIsArchive = file.isArchive
                exportName = (file.fileName as NSString).deletingPathExtension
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

    private static func isCancellation(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == NSCocoaErrorDomain && ns.code == NSUserCancelledError
    }
}

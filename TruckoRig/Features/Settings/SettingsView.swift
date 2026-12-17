import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings hub: Premium at the top, then short sections that open their own pages
/// (Backup & export, Loads & dispatch, App & security, Support & legal, then the Danger zone). Same order as Android.
struct SettingsView: View {

    @Environment(AppState.self) private var appState

    /// Delete all data → "Create backup file" asks the hub's file flow to export.
    @State private var exportRequest = 0
    @State private var importRequest = 0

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

    var body: some View {
        Form {
            Section {
                SettingsPremiumSection()
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
            }

            Section("settings.section.backup") {
                NavigationLink { SettingsBackupPage() } label: {
                    BackupStatusRow()
                }
                .accessibilityIdentifier("qa.settings.page.backup")
            }

            Section("settings.section.loads") {
                NavigationLink { SettingsWeeksPage() } label: {
                    SettingsRowLabel(title: "settings.page.weeks", systemImage: "calendar", value: weeksValue)
                }
                .accessibilityIdentifier("qa.settings.page.weeks")
                NavigationLink { SettingsRPMPage() } label: {
                    SettingsRowLabel(
                        title: UnitCopy.settingsRate(settings.measurementSystem),
                        systemImage: "gauge.with.dots.needle.33percent",
                        value: rpmValue
                    )
                }
                .accessibilityIdentifier("qa.settings.page.rpm")
                NavigationLink { SettingsTelegramPage() } label: {
                    SettingsRowLabel(title: "settings.telegram.title", systemImage: "paperplane")
                }
                .accessibilityIdentifier("qa.settings.page.telegram")
                NavigationLink { SettingsNotificationsPage() } label: {
                    SettingsRowLabel(title: "settings.page.notifications", systemImage: "moon")
                }
                .accessibilityIdentifier("qa.settings.page.notifications")
            }

            Section("settings.section.app") {
                NavigationLink { SettingsSecurityPage() } label: {
                    SettingsRowLabel(title: "settings.security", systemImage: securitySymbol, value: securityValue)
                }
                .accessibilityIdentifier("qa.settings.page.security")
                NavigationLink { SettingsAppearancePage() } label: {
                    SettingsRowLabel(title: "settings.appearance", systemImage: "paintpalette")
                }
                .accessibilityIdentifier("qa.settings.page.appearance")
                NavigationLink { SettingsLanguagePage() } label: {
                    SettingsRowLabel(title: "settings.page.language", systemImage: "globe", value: languageValue)
                }
                .accessibilityIdentifier("qa.settings.page.language")
            }

            Section("settings.section.support") {
                NavigationLink { ImprovementFeedbackView() } label: {
                    SettingsRowLabel(title: "improve.title", systemImage: "envelope")
                }
                .accessibilityIdentifier("qa.settings.feedback")
                NavigationLink { AboutView() } label: {
                    SettingsRowLabel(title: "settings.page.about", systemImage: "info.circle", value: Self.appVersion)
                }
                .accessibilityIdentifier("qa.settings.about")
                NavigationLink { PrivacyView() } label: {
                    SettingsRowLabel(title: "screen.privacy", systemImage: "lock")
                }
                .accessibilityIdentifier("qa.settings.privacy")
                LegalDocumentLinks()
                SupportContactRow()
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

            if hasDiagnostics {
                Section {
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

            // Danger zone stays last, away from everyday rows.
            DeleteAllDataSection(onExportBackup: { exportRequest += 1 })
        }
        .navigationTitle("screen.settings")
        .settingsPageChrome()
        .modifier(BackupFileFlow(exportRequest: $exportRequest, importRequest: $importRequest, handlesRestore: false))
    }

    /// Font and database failures still surface; the plain "Database: local" row is gone.
    private var hasDiagnostics: Bool {
        !AppFont.isBundled || appState.persistence.storeFailure != nil || appState.journalWriteFailure != nil
    }

    private var weeksValue: String {
        let loads = SettingsFormat.weekday(settings.weekStart)
        let diesel = SettingsFormat.weekday(settings.dieselWeekStart)
        return String(localized: "settings.page.weeks.value \(loads) \(diesel)")
    }

    /// "$2.00 / $2.50": the floor and the target, at a glance (GB-138 4.19).
    private var rpmValue: String {
        let thresholds = settings.rpmThresholds
        let floor = USMoneyFormat.rpmPerMile(thresholds.minProfit, system: settings.measurementSystem)
        let target = USMoneyFormat.rpmPerMile(thresholds.targetProfit, system: settings.measurementSystem)
        return "\(floor) / \(target)"
    }

    /// The phone's own unlock symbol, not always Face ID.
    private var securitySymbol: String {
        switch AppLock.biometry {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        default: return "lock"
        }
    }

    private var securityValue: String {
        String(localized: settings.appLockEnabled ? "settings.value.on" : "settings.value.off")
    }

    /// "English • Miles": language and units share one page, like Android.
    private var languageValue: String {
        let units = settings.measurementSystem == .miles
            ? String(localized: "settings.units.miles")
            : String(localized: "settings.units.kilometers")
        return "\(settings.language.displayName) • \(units)"
    }

    static var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }
}

/// Hub row: icon, title, and an optional value on the right. The icon is decorative for VoiceOver.
struct SettingsRowLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    var value: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(Color.forestPrimary)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(title)
                .foregroundStyle(Color.forestText)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        // 52 pt: easier to hit with gloves in the cab.
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }
}

enum SettingsFormat {
    static func weekday(_ day: WeekStartDay) -> String {
        // The app's language, not the phone's (GB-138 4.9).
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = AppLocale.locale
        let symbols = calendar.weekdaySymbols
        let index = day.calendarWeekday - 1
        return symbols.indices.contains(index) ? symbols[index].capitalized : day.rawValue
    }
}

extension View {
    /// Midnight & Gold grouped rows, the keyboard Done bar, and the forest background for every Settings page.
    func settingsPageChrome() -> some View {
        keyboardDismissable()
            .scrollContentBackground(.hidden)
            .forestBackground()
            .onAppear { SettingsChrome.install() }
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
    static var readableContentTypes: [UTType] { [.json, .zip] }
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

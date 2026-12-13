import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings hub: Premium at the top, then short sections that open their own pages
/// (Backup & export, Loads, App & security, Support & legal, Delete all data). Same order as Android.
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
                BackupStatusRow()
                NavigationLink { SettingsBackupPage() } label: {
                    SettingsRowLabel(title: "settings.page.backup", systemImage: "externaldrive")
                }
                .accessibilityIdentifier("qa.settings.page.backup")
                SettingsJournalExport()
            }

            Section("settings.section.loads") {
                NavigationLink { SettingsWeeksPage() } label: {
                    SettingsRowLabel(title: "settings.page.weeks", systemImage: "calendar", value: weeksValue)
                }
                .accessibilityIdentifier("qa.settings.page.weeks")
                NavigationLink { SettingsRPMPage() } label: {
                    SettingsRowLabel(
                        title: UnitCopy.settingsRate(settings.measurementSystem),
                        systemImage: "gauge.with.dots.needle.33percent"
                    )
                }
                .accessibilityIdentifier("qa.settings.page.rpm")
                NavigationLink { SettingsTelegramPage() } label: {
                    SettingsRowLabel(title: "settings.telegram.title", systemImage: "paperplane")
                }
                .accessibilityIdentifier("qa.settings.page.telegram")
                NavigationLink { SettingsNotificationsPage() } label: {
                    SettingsRowLabel(title: "settings.page.notifications", systemImage: "bell")
                }
                .accessibilityIdentifier("qa.settings.page.notifications")
            }

            Section("settings.section.app") {
                NavigationLink { SettingsAppearancePage() } label: {
                    SettingsRowLabel(title: "settings.appearance", systemImage: "paintpalette")
                }
                .accessibilityIdentifier("qa.settings.page.appearance")
                NavigationLink { SettingsLanguagePage() } label: {
                    SettingsRowLabel(title: "settings.page.language", systemImage: "globe", value: languageValue)
                }
                .accessibilityIdentifier("qa.settings.page.language")
                NavigationLink { SettingsSecurityPage() } label: {
                    SettingsRowLabel(title: "settings.security", systemImage: "faceid")
                }
                .accessibilityIdentifier("qa.settings.page.security")
            }

            Section("settings.more") {
                NavigationLink { ImprovementFeedbackView() } label: { Label("improve.title", systemImage: "envelope") }
                    .accessibilityIdentifier("qa.settings.feedback")
                NavigationLink { AboutView() } label: { Label("screen.about", systemImage: "info.circle") }
                    .accessibilityIdentifier("qa.settings.about")
                NavigationLink { PrivacyView() } label: { Label("screen.privacy", systemImage: "lock") }
                    .accessibilityIdentifier("qa.settings.privacy")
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

            DeleteAllDataSection(onExportBackup: { exportRequest += 1 })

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
        .navigationTitle("screen.settings")
        .settingsPageChrome()
        .modifier(BackupFileFlow(exportRequest: $exportRequest, importRequest: $importRequest, handlesRestore: false))
    }

    private var weeksValue: String {
        let loads = SettingsFormat.weekday(settings.weekStart)
        let diesel = SettingsFormat.weekday(settings.dieselWeekStart)
        return String(localized: "settings.page.weeks.value \(loads) \(diesel)")
    }

    private var languageValue: String {
        settings.language.displayName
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
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

enum SettingsFormat {
    static func weekday(_ day: WeekStartDay) -> String {
        let symbols = Calendar.current.weekdaySymbols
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

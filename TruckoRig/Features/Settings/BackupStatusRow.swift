import SwiftUI

/// Where the last backup file was saved and when. Kept on the device only.
enum FileBackupStamp {
    static let defaultsKey = "backupStatus.lastFileExportAt"

    static var lastExport: Date? {
        let seconds = UserDefaults.standard.double(forKey: defaultsKey)
        return seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
    }

    static func markExported(_ date: Date = Date()) {
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: defaultsKey)
    }
}

/// Top-of-Settings status: is iCloud auto-backup on, when did it last copy, and when was a file last saved.
struct BackupStatusRow: View {
    @Environment(AppState.self) private var appState
    /// Observed so the file line updates as soon as an export finishes.
    @AppStorage(FileBackupStamp.defaultsKey) private var lastFileExport: Double = 0

    var body: some View {
        let summary = currentSummary
        let level = summary.level(now: Date())
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: level == .protected ? "checkmark.icloud" : "exclamationmark.icloud")
                .font(.title3)
                .foregroundStyle(tint(level, protected: Color.forestPrimary))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("settings.backupStatus.title")
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
                Text(icloudLine(summary))
                    .font(.appCaption)
                    .foregroundStyle(tint(level, protected: Color.forestTextSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                Text(fileLine)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("qa.settings.backupStatus")
    }

    /// Amber for a week-old copy, red when nothing copies the journal.
    private func tint(_ level: BackupStatusSummary.Level, protected: Color) -> Color {
        switch level {
        case .protected: protected
        case .stale: Color.forestWarning
        case .unprotected: Color.forestError
        }
    }

    private var currentSummary: BackupStatusSummary {
        #if SIDELOAD
        return .icloudUnavailable
        #else
        let icloud = appState.icloud
        let state: BackupStatusSummary.ICloudState
        switch icloud.availability {
        case .unknown: state = .unknown
        case .available: state = .available
        case .signedOut, .containerMissing: state = .unavailable
        }
        return BackupStatusSummary.make(
            icloud: state,
            autoBackupOn: icloud.autoSyncEnabled,
            lastSyncMillis: icloud.lastSyncAt
        )
        #endif
    }

    private func icloudLine(_ summary: BackupStatusSummary) -> String {
        switch summary {
        case .icloudOn(let millis):
            let date = ICloudCopyPresentation.dateText(millis)
            if summary.isStale(now: Date()) {
                return String(localized: "settings.backupStatus.icloudStale \(date)")
            }
            return String(localized: "settings.backupStatus.icloudOn \(date)")
        case .icloudOnNever:
            return String(localized: "settings.backupStatus.icloudNever")
        case .icloudOff:
            return String(localized: "settings.backupStatus.icloudOff")
        case .icloudUnavailable:
            return String(localized: "settings.backupStatus.icloudUnavailable")
        case .checking:
            return String(localized: "settings.icloud.checking")
        }
    }

    private var fileLine: String {
        guard lastFileExport > 0 else {
            return String(localized: "settings.backupStatus.fileNever")
        }
        let date = Date(timeIntervalSince1970: lastFileExport)
        let text = DateFormatCache.string(from: date, dateStyle: .medium, timeStyle: .short, locale: AppLocale.locale)
        return String(localized: "settings.backupStatus.file \(text)")
    }
}

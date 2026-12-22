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

/// Top-of-Backup status: when a backup file was last saved from this device.
struct BackupStatusRow: View {
    /// Observed so the line updates as soon as an export finishes.
    @AppStorage(FileBackupStamp.defaultsKey) private var lastFileExport: Double = 0

    var body: some View {
        let saved = lastFileExport > 0
        let level = BackupStatusSummary.level(lastFileExport: lastFileExport, now: Date())
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: saved ? "checkmark.circle" : "exclamationmark.circle")
                .font(.title3)
                .foregroundStyle(tint(level))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("settings.backupStatus.title")
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
                Text(fileLine)
                    .font(.appCaption)
                    .foregroundStyle(tint(level, plain: Color.forestTextSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("qa.settings.backupStatus")
    }

    /// Amber for a backup file older than a week, red when no backup file was saved yet.
    private func tint(_ level: BackupStatusSummary.Level, plain: Color? = nil) -> Color {
        switch level {
        case .protected: plain ?? Color.forestPrimary
        case .stale: Color.forestWarning
        case .unprotected: Color.forestError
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

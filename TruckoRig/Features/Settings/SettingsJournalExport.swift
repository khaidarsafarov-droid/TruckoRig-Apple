import SwiftUI

/// Journal spreadsheet. Android locks the same export behind Premium.
struct SettingsJournalExport: View {
    @Environment(AppState.self) private var appState
    @State private var shareFile: SharedCSV?
    @State private var showPaywall = false
    @State private var errorMessage: String?

    var body: some View {
        // One place only (Data & backups), with the Premium tag Android shows (GB-138 4.15).
        Button { export() } label: {
            HStack {
                Text("settings.export.csv")
                Spacer()
                if !appState.premium.isActive {
                    Text("profile.premium.tag")
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.goldOnGold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.brandGold, in: Capsule())
                }
            }
        }
        .accessibilityIdentifier("qa.settings.export.csv")
        .sheet(item: $shareFile) { file in
            ShareSheet(items: [file.url])
        }
        .sheet(isPresented: $showPaywall) {
            PremiumPaywallSheet(entry: .export, onClose: { showPaywall = false })
                .environment(appState)
        }
        .alert(
            "error.title",
            isPresented: .isPresented($errorMessage),
            actions: { Button("action.ok") {} },
            message: { Text(errorMessage ?? "") }
        )
    }

    private func export() {
        guard appState.premium.isActive else {
            showPaywall = true
            return
        }
        guard !appState.catalog.loads.isEmpty else {
            errorMessage = String(localized: "settings.export.csv.empty")
            return
        }
        let records = appState.catalog.loads.map { load in
            LoadCSVRecord(
                tripId: load.tripId,
                date: DateUtils.isoDay(load.date),
                pointA: load.pointA ?? "",
                pointB: load.pointB ?? "",
                totalRate: load.totalRate,
                totalMiles: load.drivenMiles,
                stopCount: load.stopCount,
                weekNumber: load.weekNumber,
                year: load.year,
                isCancelled: load.isCancelled
            )
        }
        // Dated name so two exports don't overwrite each other in Files (GB-138 5.13).
        let name = "TruckoRig-loads-\(DateUtils.isoDay(Date())).csv"
        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    // UTF-8 BOM: Excel on Windows reads the arrow and Cyrillic correctly.
                    let csv = "\u{FEFF}" + CSVExportParser.csv(from: records)
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
                    try csv.write(to: url, atomically: true, encoding: .utf8)
                    return url
                }.value
                shareFile = SharedCSV(url: url)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct SharedCSV: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

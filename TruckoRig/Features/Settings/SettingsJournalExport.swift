import SwiftUI

/// Journal export (CSV and PDF). Android locks the same export behind Premium.
struct SettingsJournalExport: View {
    @Environment(AppState.self) private var appState
    @State private var shareFile: SharedCSV?
    @State private var pdfPreview: PDFPreviewItem?
    @State private var isExportingPDF = false
    @State private var showPaywall = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            Button { exportCSV() } label: {
                exportRow(title: "settings.export.csv")
            }
            .accessibilityIdentifier("qa.settings.export.csv")

            Button { exportPDF() } label: {
                HStack {
                    Text("settings.export.pdf")
                    Spacer()
                    if isExportingPDF {
                        ProgressView()
                    } else if !appState.premium.isActive {
                        premiumBadge
                    }
                }
            }
            .disabled(isExportingPDF)
            .accessibilityIdentifier("qa.settings.export.pdf")
        }
        .sheet(item: $shareFile) { file in
            ShareSheet(items: [file.url])
        }
        .sheet(item: $pdfPreview) { item in
            PDFSharePreviewSheet(item: item)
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

    private func exportRow(title: LocalizedStringKey) -> some View {
        HStack {
            Text(title)
            Spacer()
            if !appState.premium.isActive {
                premiumBadge
            }
        }
    }

    private var premiumBadge: some View {
        Text("profile.premium.tag")
            .font(.appCaptionMedium)
            .foregroundStyle(Color.goldOnGold)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Color.brandGold, in: Capsule())
    }

    private func exportCSV() {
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
        let name = "TruckoRig-loads-\(DateUtils.isoDay(Date())).csv"
        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) {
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

    private func exportPDF() {
        guard appState.premium.isActive else {
            showPaywall = true
            return
        }
        guard !appState.catalog.loads.isEmpty else {
            errorMessage = String(localized: "settings.export.csv.empty")
            return
        }
        let rows = AllLoadsPDFMapper.snapshot(appState.catalog.loads)
        let system = appState.settings.measurementSystem
        let name = "TruckoRig_AllLoads_\(DateUtils.isoDay(Date())).pdf"
        let title = String(localized: "share.pdf.loads.title")
        isExportingPDF = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                Result {
                    let data = AllLoadsPDFMapper.pdfData(rows: rows, system: system)
                    return try PDFShareFiles.write(data: data, fileName: name)
                }
            }.value
            isExportingPDF = false
            switch result {
            case .success(let url):
                pdfPreview = PDFPreviewItem(url: url, title: title)
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct SharedCSV: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

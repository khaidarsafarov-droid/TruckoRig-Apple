import Foundation

enum PaycheckExportFormat {
    case csv
    case pdf
}

struct PaycheckExportFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// Accountant export of the selected period: a CSV, or a one-file PDF summary. Shared through the
/// system share sheet; nothing leaves the phone until the driver picks a destination.
enum PaycheckExport {

    static func write(
        _ items: [PaycheckFigures],
        format: PaycheckExportFormat,
        title: String,
        trucking: TruckingWeek,
        system: MeasurementSystem = .miles
    ) throws -> PaycheckExportFile {
        let base = "TruckoRig_Paychecks_" + safeName(title)
        switch format {
        case .csv:
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("paycheck-export", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(base + ".csv")
            try Data(PaycheckLedger.csv(items, trucking: trucking).utf8).write(to: url, options: .atomic)
            return PaycheckExportFile(url: url)
        case .pdf:
            let data = PaycheckPDFMapper.pdfData(items, title: title, trucking: trucking, system: system)
            let url = try PDFShareFiles.write(data: data, fileName: base + ".pdf")
            return PaycheckExportFile(url: url)
        }
    }

    static func safeName(_ title: String) -> String {
        let allowed = CharacterSet.alphanumerics
        let pieces = title.unicodeScalars.map { allowed.contains($0) ? String($0) : "-" }.joined()
        let collapsed = pieces.split(separator: "-").joined(separator: "-")
        return collapsed.isEmpty ? "export" : collapsed
    }
}

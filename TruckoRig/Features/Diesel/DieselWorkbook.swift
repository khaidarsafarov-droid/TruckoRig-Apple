import Foundation

/// Turns an `.xlsx` the driver picked into a table the diesel parser can read.
enum DieselWorkbook {

    enum ReadError: Error {
        case tooLarge
        case unreadable
    }

    static let byteLimit = 16 * 1024 * 1024

    static func rows(from data: Data) throws -> [[String]] {
        guard data.count <= byteLimit else { throw ReadError.tooLarge }
        if let stored = XlsxTableReader.primaryTable(data: data), !stored.isEmpty {
            return stored
        }
        if let entries = try? ZipArchive.entries(in: data) {
            let table = XlsxTableReader.primaryTable(files: entries.map { ($0.name, $0.text) })
            if !table.isEmpty { return table }
        }
        guard let text = String(data: data, encoding: .utf8) else { throw ReadError.unreadable }
        let csv = DieselSpreadsheetParser.csvTable(text)
        guard DieselSpreadsheetParser.headerQuality(csv) > 0 else { throw ReadError.unreadable }
        return csv
    }
}

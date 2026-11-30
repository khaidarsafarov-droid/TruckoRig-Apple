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
        let entries: [ZipArchive.Entry]
        do {
            entries = try ZipArchive.entries(in: data)
        } catch {
            throw ReadError.unreadable
        }
        let table = XlsxTableReader.primaryTable(files: entries.map { ($0.name, $0.text) })
        guard !table.isEmpty else { throw ReadError.unreadable }
        return table
    }
}

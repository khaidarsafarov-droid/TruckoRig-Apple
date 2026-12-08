import Foundation

/// A plain PDF of the maintenance history. Helvetica only, so it needs no UIKit.
public enum MaintenanceHistoryPDF {
    public static func data(visits: [MaintenanceVisit], title: String) -> Data {
        var lines = [title]
        for visit in visits {
            let shop = visit.shopName.isEmpty ? visit.lines.first?.description ?? "" : visit.shopName
            lines.append("\(visit.serviceDate)  \(shop)  \(money(visit.total))")
            if let notes = visit.notes, !notes.isEmpty { lines.append("  \(notes)") }
            for line in visit.lines {
                lines.append("  \(line.description)  \(money(line.amount.dollars))")
            }
        }
        if visits.isEmpty { lines.append("—") }
        return render(lines)
    }

    private static func money(_ value: Double) -> String {
        String(format: "$%.2f", locale: Locale(identifier: "en_US"), value)
    }

    private static func render(_ lines: [String]) -> Data {
        let pageWidth = 612
        let pageHeight = 792
        let leading = 14
        let margin = 48
        let capacity = (pageHeight - margin * 2) / leading
        var pages: [[String]] = []
        var current: [String] = []
        for line in lines {
            if current.count >= capacity {
                pages.append(current)
                current = []
            }
            current.append(sanitize(line))
        }
        if !current.isEmpty || pages.isEmpty { pages.append(current) }

        let fontID = 3 + pages.count * 2
        var chunks: [(Int, String)] = []
        chunks.append((1, "1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n"))
        let kids = pages.indices.map { "\(3 + $0 * 2) 0 R" }.joined(separator: " ")
        chunks.append((2, "2 0 obj << /Type /Pages /Count \(pages.count) /Kids [\(kids)] >> endobj\n"))
        for (index, page) in pages.enumerated() {
            let pageID = 3 + index * 2
            let contentID = pageID + 1
            let stream = content(page, leading: leading, margin: margin, pageHeight: pageHeight)
            let pageObject = "\(pageID) 0 obj << /Type /Page /Parent 2 0 R "
                + "/MediaBox [0 0 \(pageWidth) \(pageHeight)] /Contents \(contentID) 0 R "
                + "/Resources << /Font << /F1 \(fontID) 0 R >> >> >> endobj\n"
            chunks.append((pageID, pageObject))
            let contentObject = "\(contentID) 0 obj << /Length \(stream.utf8.count) >> stream\n"
                + "\(stream)endstream\nendobj\n"
            chunks.append((contentID, contentObject))
        }
        chunks.append((fontID, "\(fontID) 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj\n"))

        var body = "%PDF-1.4\n"
        var offsets = Array(repeating: 0, count: fontID + 1)
        for (number, chunk) in chunks {
            offsets[number] = body.utf8.count
            body += chunk
        }
        let xref = body.utf8.count
        body += "xref\n0 \(fontID + 1)\n0000000000 65535 f \n"
        for number in 1...fontID {
            body += String(format: "%010d 00000 n \n", offsets[number])
        }
        body += "trailer << /Size \(fontID + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF"
        return Data(body.utf8)
    }

    private static func content(_ lines: [String], leading: Int, margin: Int, pageHeight: Int) -> String {
        var text = "BT /F1 11 Tf \(margin) \(pageHeight - margin) Td\n"
        for (index, line) in lines.enumerated() {
            if index > 0 { text += "0 -\(leading) Td\n" }
            text += "(\(pdfText(line))) Tj\n"
        }
        text += "ET\n"
        return text
    }

    private static func sanitize(_ line: String) -> String {
        let allowed = line.unicodeScalars.filter { $0.value >= 32 && $0.value < 127 }
        let ascii = String(String.UnicodeScalarView(allowed))
        return ascii.isEmpty ? "-" : String(ascii.prefix(110))
    }

    private static func pdfText(_ line: String) -> String {
        line
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "(", with: "\\(")
            .replacingOccurrences(of: ")", with: "\\)")
    }
}

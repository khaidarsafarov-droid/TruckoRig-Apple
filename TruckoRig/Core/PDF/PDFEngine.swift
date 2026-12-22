import PDFKit
import UIKit

/// Thread-safe US Letter PDF renderer built on `UIGraphicsPDFRenderer`.
/// Safe to invoke from `Task.detached` off `@MainActor`.
enum PDFEngine {

    static let pageSize = CGSize(width: 612, height: 792)

    /// Renders a declarative `PDFReportSpec` into US Letter PDF bytes.
    static func render(_ spec: PDFReportSpec) -> Data {
        let bounds = CGRect(origin: .zero, size: pageSize)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: spec.title,
            kCGPDFContextCreator as String: spec.brand,
            kCGPDFContextAuthor as String: spec.brand,
        ]
        // Pass 1 counts exact pages so pass 2 stamps accurate "Page X of Y" footers.
        let counter = PDFCanvas(spec: spec, bounds: bounds, totalPages: nil)
        let countingRenderer = UIGraphicsPDFRenderer(bounds: bounds, format: format)
        _ = countingRenderer.pdfData { context in
            counter.draw(in: context)
        }
        let totalPages = max(1, counter.currentPage)
        let finalCanvas = PDFCanvas(spec: spec, bounds: bounds, totalPages: totalPages)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds, format: format)
        return renderer.pdfData { context in
            finalCanvas.draw(in: context)
        }
    }

    /// Appends existing PDF files or images as full US Letter pages after `baseData`.
    static func appendAttachments(to baseData: Data, attachmentURLs: [URL]) -> Data {
        guard !attachmentURLs.isEmpty, let combined = PDFDocument(data: baseData) else {
            return baseData
        }
        for url in attachmentURLs {
            let ext = url.pathExtension.lowercased()
            if ext == "pdf" {
                if let attached = PDFDocument(url: url) {
                    for index in 0..<attached.pageCount {
                        if let page = attached.page(at: index) {
                            combined.insert(page, at: combined.pageCount)
                        }
                    }
                }
            } else if let image = UIImage(contentsOfFile: url.path) {
                let imagePDF = renderImagePage(image)
                if let doc = PDFDocument(data: imagePDF), let page = doc.page(at: 0) {
                    combined.insert(page, at: combined.pageCount)
                }
            }
        }
        return combined.dataRepresentation() ?? baseData
    }

    private static func renderImagePage(_ image: UIImage) -> Data {
        let bounds = CGRect(origin: .zero, size: pageSize)
        let margin: CGFloat = 36
        let maxRect = bounds.insetBy(dx: margin, dy: margin)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        return renderer.pdfData { context in
            context.beginPage()
            UIColor.white.setFill()
            UIRectFill(bounds)
            let size = image.size
            guard size.width > 0, size.height > 0 else { return }
            let scale = min(maxRect.width / size.width, maxRect.height / size.height)
            let drawWidth = size.width * scale
            let drawHeight = size.height * scale
            let drawRect = CGRect(
                x: maxRect.midX - drawWidth / 2,
                y: maxRect.midY - drawHeight / 2,
                width: drawWidth,
                height: drawHeight
            )
            image.draw(in: drawRect)
        }
    }
}

private enum PDFPalette {
    static let midnight = UIColor(red: 0.06, green: 0.13, blue: 0.16, alpha: 1)
    static let gold = UIColor(red: 0.78, green: 0.61, blue: 0.24, alpha: 1)
    static let ink = UIColor(red: 0.11, green: 0.14, blue: 0.16, alpha: 1)
    static let secondary = UIColor(red: 0.36, green: 0.41, blue: 0.44, alpha: 1)
    static let headerBg = UIColor(red: 0.94, green: 0.95, blue: 0.96, alpha: 1)
    static let stripeBg = UIColor(red: 0.98, green: 0.985, blue: 0.99, alpha: 1)
    static let cardBg = UIColor(red: 0.96, green: 0.97, blue: 0.98, alpha: 1)
    static let border = UIColor(red: 0.84, green: 0.87, blue: 0.89, alpha: 1)

    static let brandFont = UIFont.boldSystemFont(ofSize: 11)
    static let titleFont = UIFont.boldSystemFont(ofSize: 18)
    static let subtitleFont = UIFont.systemFont(ofSize: 11)
    static let sectionFont = UIFont.boldSystemFont(ofSize: 12)
    static let metaFont = UIFont.systemFont(ofSize: 9.5)
    static let kpiLabelFont = UIFont.systemFont(ofSize: 8.5)
    static let kpiValueFont = UIFont.boldSystemFont(ofSize: 13)
    static let kpiSubFont = UIFont.systemFont(ofSize: 8)
    static let tableHeaderFont = UIFont.boldSystemFont(ofSize: 8.5)
    static let tableCellFont = UIFont.systemFont(ofSize: 8.5)
    static let tableTotalFont = UIFont.boldSystemFont(ofSize: 8.5)
    static let bodyFont = UIFont.systemFont(ofSize: 9.5)
    static let captionFont = UIFont.systemFont(ofSize: 8.5)
    static let calloutFont = UIFont.boldSystemFont(ofSize: 10)
    static let footerFont = UIFont.systemFont(ofSize: 8)
}

private final class PDFCanvas {
    let spec: PDFReportSpec
    let bounds: CGRect
    let totalPages: Int?
    let margin: CGFloat = 36
    let footerReserve: CGFloat = 32
    var y: CGFloat = 0
    var currentPage = 0

    var contentWidth: CGFloat { bounds.width - margin * 2 }
    var contentBottom: CGFloat { bounds.height - footerReserve }

    init(spec: PDFReportSpec, bounds: CGRect, totalPages: Int?) {
        self.spec = spec
        self.bounds = bounds
        self.totalPages = totalPages
    }

    func draw(in context: UIGraphicsPDFRendererContext) {
        beginPage(in: context)
        drawLetterhead()
        drawMetadata(in: context)
        drawKpiCards(in: context)
        for section in spec.sections {
            drawSection(section, in: context)
        }
        drawFooter()
    }

    private func beginPage(in context: UIGraphicsPDFRendererContext) {
        if currentPage > 0 {
            drawFooter()
        }
        context.beginPage()
        currentPage += 1
        UIColor.white.setFill()
        UIRectFill(bounds)
        y = margin
    }

    private func ensureSpace(_ needed: CGFloat, in context: UIGraphicsPDFRendererContext) {
        if y + needed > contentBottom, y > margin + 4 {
            beginPage(in: context)
        }
    }

    private func drawLetterhead() {
        let brandRect = CGRect(x: margin, y: y, width: contentWidth * 0.45, height: 16)
        drawText(spec.brand.uppercased(), in: brandRect, font: PDFPalette.brandFont, color: PDFPalette.gold)
        if let generated = spec.generatedAtText, !generated.isEmpty {
            let genRect = CGRect(
                x: margin + contentWidth * 0.45,
                y: y,
                width: contentWidth * 0.55,
                height: 16
            )
            drawText(generated, in: genRect, font: PDFPalette.metaFont, color: PDFPalette.secondary, align: .right)
        }
        y += 16

        let titleHeight = measure(spec.title, width: contentWidth, font: PDFPalette.titleFont)
        drawText(
            spec.title,
            in: CGRect(x: margin, y: y, width: contentWidth, height: titleHeight),
            font: PDFPalette.titleFont,
            color: PDFPalette.midnight
        )
        y += titleHeight + 3

        if let subtitle = spec.subtitle, !subtitle.isEmpty {
            let subHeight = measure(subtitle, width: contentWidth, font: PDFPalette.subtitleFont)
            drawText(
                subtitle,
                in: CGRect(x: margin, y: y, width: contentWidth, height: subHeight),
                font: PDFPalette.subtitleFont,
                color: PDFPalette.secondary
            )
            y += subHeight + 6
        } else {
            y += 4
        }

        PDFPalette.gold.setFill()
        UIRectFill(CGRect(x: margin, y: y, width: contentWidth, height: 1.5))
        y += 10
    }

    private func drawMetadata(in context: UIGraphicsPDFRendererContext) {
        guard !spec.metadata.isEmpty else { return }
        let columns = 2
        let colWidth = (contentWidth - 16) / CGFloat(columns)
        var index = 0
        while index < spec.metadata.count {
            let left = spec.metadata[index]
            let right = index + 1 < spec.metadata.count ? spec.metadata[index + 1] : nil
            let leftText = "\(left.label): \(left.value)"
            let rightText = right.map { "\($0.label): \($0.value)" } ?? ""
            let hLeft = measure(leftText, width: colWidth, font: PDFPalette.metaFont)
            let hRight = right != nil ? measure(rightText, width: colWidth, font: PDFPalette.metaFont) : 0
            let rowHeight = max(hLeft, hRight) + 3
            ensureSpace(rowHeight, in: context)
            drawText(
                leftText,
                in: CGRect(x: margin, y: y, width: colWidth, height: rowHeight),
                font: PDFPalette.metaFont,
                color: PDFPalette.ink
            )
            if right != nil {
                drawText(
                    rightText,
                    in: CGRect(x: margin + colWidth + 16, y: y, width: colWidth, height: rowHeight),
                    font: PDFPalette.metaFont,
                    color: PDFPalette.ink
                )
            }
            y += rowHeight
            index += columns
        }
        y += 8
    }

    private func drawKpiCards(in context: UIGraphicsPDFRendererContext) {
        guard !spec.kpiCards.isEmpty else { return }
        let maxPerRow = min(4, spec.kpiCards.count)
        let gap: CGFloat = 8
        var cursor = 0
        while cursor < spec.kpiCards.count {
            let end = min(cursor + maxPerRow, spec.kpiCards.count)
            let slice = Array(spec.kpiCards[cursor..<end])
            let count = slice.count
            let cardWidth = (contentWidth - gap * CGFloat(count - 1)) / CGFloat(count)
            let innerWidth = cardWidth - 14
            let cardHeight: CGFloat = slice.reduce(44) { best, card in
                let labelH = measure(card.label, width: innerWidth, font: PDFPalette.kpiLabelFont)
                let valH = measure(card.value, width: innerWidth, font: PDFPalette.kpiValueFont)
                let subH = card.subtitle.map { measure($0, width: innerWidth, font: PDFPalette.kpiSubFont) + 2 } ?? 0
                return max(best, 12 + labelH + 3 + valH + subH + 8)
            }
            ensureSpace(cardHeight + 8, in: context)
            for (offset, card) in slice.enumerated() {
                let x = margin + CGFloat(offset) * (cardWidth + gap)
                let cardRect = CGRect(x: x, y: y, width: cardWidth, height: cardHeight)
                let path = UIBezierPath(roundedRect: cardRect, cornerRadius: 5)
                PDFPalette.cardBg.setFill()
                path.fill()
                PDFPalette.border.setStroke()
                path.lineWidth = 0.75
                path.stroke()

                var cy = y + 7
                let labelH = measure(card.label, width: innerWidth, font: PDFPalette.kpiLabelFont)
                drawText(
                    card.label,
                    in: CGRect(x: x + 7, y: cy, width: innerWidth, height: labelH),
                    font: PDFPalette.kpiLabelFont,
                    color: PDFPalette.secondary
                )
                cy += labelH + 3
                let valH = measure(card.value, width: innerWidth, font: PDFPalette.kpiValueFont)
                drawText(
                    card.value,
                    in: CGRect(x: x + 7, y: cy, width: innerWidth, height: valH),
                    font: PDFPalette.kpiValueFont,
                    color: PDFPalette.midnight
                )
                cy += valH + 2
                if let sub = card.subtitle, !sub.isEmpty {
                    let subH = measure(sub, width: innerWidth, font: PDFPalette.kpiSubFont)
                    drawText(
                        sub,
                        in: CGRect(x: x + 7, y: cy, width: innerWidth, height: subH),
                        font: PDFPalette.kpiSubFont,
                        color: PDFPalette.secondary
                    )
                }
            }
            y += cardHeight + 10
            cursor = end
        }
    }

    private func drawSection(_ section: PDFSection, in context: UIGraphicsPDFRendererContext) {
        switch section {
        case .spacer(let height):
            y += height
        case .text(let title, let content, let style):
            drawTextSection(title: title, content: content, style: style, in: context)
        case .keyValues(let title, let items):
            drawKeyValuesSection(title: title, items: items, in: context)
        case .table(let title, let headers, let weights, let alignments, let rows, let totalRow, let emptyMessage):
            drawTableSection(
                title: title,
                headers: headers,
                weights: weights,
                alignments: alignments,
                rows: rows,
                totalRow: totalRow,
                emptyMessage: emptyMessage,
                in: context
            )
        }
    }

    private func drawSectionTitle(_ title: String?, in context: UIGraphicsPDFRendererContext, minFollow: CGFloat = 24) {
        guard let title, !title.isEmpty else { return }
        let titleH = measure(title, width: contentWidth, font: PDFPalette.sectionFont)
        ensureSpace(titleH + minFollow, in: context)
        drawText(
            title,
            in: CGRect(x: margin, y: y, width: contentWidth, height: titleH),
            font: PDFPalette.sectionFont,
            color: PDFPalette.midnight
        )
        y += titleH + 5
    }

    private func drawTextSection(
        title: String?,
        content: String,
        style: PDFTextStyle,
        in context: UIGraphicsPDFRendererContext
    ) {
        drawSectionTitle(title, in: context)
        let font: UIFont
        let color: UIColor
        switch style {
        case .body:
            font = PDFPalette.bodyFont
            color = PDFPalette.ink
        case .caption:
            font = PDFPalette.captionFont
            color = PDFPalette.secondary
        case .callout:
            font = PDFPalette.calloutFont
            color = PDFPalette.midnight
        }
        let paragraphs = content.components(separatedBy: "\n")
        for paragraph in paragraphs {
            let line = paragraph.isEmpty ? " " : paragraph
            let height = measure(line, width: contentWidth, font: font)
            ensureSpace(height + 3, in: context)
            drawText(line, in: CGRect(x: margin, y: y, width: contentWidth, height: height), font: font, color: color)
            y += height + 3
        }
        y += 6
    }

    private func drawKeyValuesSection(
        title: String?,
        items: [PDFKeyValue],
        in context: UIGraphicsPDFRendererContext
    ) {
        guard !items.isEmpty else { return }
        drawSectionTitle(title, in: context)
        let labelW = contentWidth * 0.44
        let valueW = contentWidth - labelW - 12
        for (idx, item) in items.enumerated() {
            let hLabel = measure(item.label, width: labelW, font: PDFPalette.bodyFont)
            let hValue = measure(item.value, width: valueW, font: PDFPalette.bodyFont)
            let rowH = max(hLabel, hValue) + 7
            ensureSpace(rowH, in: context)
            if idx % 2 == 1 {
                PDFPalette.stripeBg.setFill()
                UIRectFill(CGRect(x: margin, y: y, width: contentWidth, height: rowH))
            }
            drawText(
                item.label,
                in: CGRect(x: margin + 6, y: y + 3.5, width: labelW - 6, height: hLabel),
                font: PDFPalette.bodyFont,
                color: PDFPalette.secondary
            )
            drawText(
                item.value,
                in: CGRect(x: margin + labelW + 6, y: y + 3.5, width: valueW - 6, height: hValue),
                font: PDFPalette.bodyFont,
                color: PDFPalette.ink,
                align: .right
            )
            y += rowH
        }
        y += 8
    }

    private func drawTableSection(
        title: String?,
        headers: [String],
        weights: [CGFloat],
        alignments: [PDFColumnAlignment],
        rows: [[String]],
        totalRow: [String]?,
        emptyMessage: String?,
        in context: UIGraphicsPDFRendererContext
    ) {
        let colWidths = resolvedWidths(count: headers.count, weights: weights)
        let colAligns = resolvedAlignments(count: headers.count, alignments: alignments)
        let headerH = rowHeight(headers, widths: colWidths, font: PDFPalette.tableHeaderFont, padY: 6)

        drawSectionTitle(title, in: context, minFollow: headerH + 22)
        ensureSpace(headerH + 18, in: context)
        drawTableRow(
            headers,
            widths: colWidths,
            alignments: colAligns,
            font: PDFPalette.tableHeaderFont,
            textColor: PDFPalette.midnight,
            background: PDFPalette.headerBg,
            topRule: false,
            bottomRule: true,
            padY: 6
        )

        if rows.isEmpty {
            let empty = emptyMessage ?? "—"
            let emptyH = measure(empty, width: contentWidth - 12, font: PDFPalette.captionFont) + 12
            ensureSpace(emptyH, in: context)
            drawText(
                empty,
                in: CGRect(x: margin + 6, y: y + 6, width: contentWidth - 12, height: emptyH - 12),
                font: PDFPalette.captionFont,
                color: PDFPalette.secondary
            )
            y += emptyH
        } else {
            for (index, row) in rows.enumerated() {
                let h = rowHeight(row, widths: colWidths, font: PDFPalette.tableCellFont, padY: 4.5)
                if y + h > contentBottom {
                    beginPage(in: context)
                    drawTableRow(
                        headers,
                        widths: colWidths,
                        alignments: colAligns,
                        font: PDFPalette.tableHeaderFont,
                        textColor: PDFPalette.midnight,
                        background: PDFPalette.headerBg,
                        topRule: false,
                        bottomRule: true,
                        padY: 6
                    )
                }
                drawTableRow(
                    row,
                    widths: colWidths,
                    alignments: colAligns,
                    font: PDFPalette.tableCellFont,
                    textColor: PDFPalette.ink,
                    background: index % 2 == 1 ? PDFPalette.stripeBg : nil,
                    topRule: false,
                    bottomRule: false,
                    padY: 4.5
                )
            }
            if let totalRow {
                let h = rowHeight(totalRow, widths: colWidths, font: PDFPalette.tableTotalFont, padY: 5.5)
                if y + h > contentBottom {
                    beginPage(in: context)
                    drawTableRow(
                        headers,
                        widths: colWidths,
                        alignments: colAligns,
                        font: PDFPalette.tableHeaderFont,
                        textColor: PDFPalette.midnight,
                        background: PDFPalette.headerBg,
                        topRule: false,
                        bottomRule: true,
                        padY: 6
                    )
                }
                drawTableRow(
                    totalRow,
                    widths: colWidths,
                    alignments: colAligns,
                    font: PDFPalette.tableTotalFont,
                    textColor: PDFPalette.midnight,
                    background: PDFPalette.headerBg,
                    topRule: true,
                    bottomRule: true,
                    padY: 5.5
                )
            }
        }
        y += 10
    }

    private func resolvedWidths(count: Int, weights: [CGFloat]) -> [CGFloat] {
        guard count > 0 else { return [] }
        let raw = (0..<count).map { idx -> CGFloat in
            idx < weights.count && weights[idx] > 0 ? weights[idx] : 1
        }
        let sum = raw.reduce(0, +)
        return raw.map { contentWidth * ($0 / max(sum, 0.001)) }
    }

    private func resolvedAlignments(count: Int, alignments: [PDFColumnAlignment]) -> [NSTextAlignment] {
        (0..<count).map { idx in
            let align = idx < alignments.count ? alignments[idx] : .left
            switch align {
            case .left: return .left
            case .center: return .center
            case .right: return .right
            }
        }
    }

    private func rowHeight(_ values: [String], widths: [CGFloat], font: UIFont, padY: CGFloat) -> CGFloat {
        var maxH: CGFloat = font.lineHeight
        for (idx, width) in widths.enumerated() {
            let text = idx < values.count ? values[idx] : ""
            let cellW = max(12, width - 8)
            let h = measure(text, width: cellW, font: font)
            if h > maxH { maxH = h }
        }
        return maxH + padY * 2
    }

    private func drawTableRow(
        _ values: [String],
        widths: [CGFloat],
        alignments: [NSTextAlignment],
        font: UIFont,
        textColor: UIColor,
        background: UIColor?,
        topRule: Bool,
        bottomRule: Bool,
        padY: CGFloat
    ) {
        let height = rowHeight(values, widths: widths, font: font, padY: padY)
        if let background {
            background.setFill()
            UIRectFill(CGRect(x: margin, y: y, width: contentWidth, height: height))
        }
        if topRule {
            PDFPalette.midnight.setFill()
            UIRectFill(CGRect(x: margin, y: y, width: contentWidth, height: 0.75))
        }
        var x = margin
        for (idx, width) in widths.enumerated() {
            let text = idx < values.count ? values[idx] : ""
            let align = idx < alignments.count ? alignments[idx] : .left
            let rect = CGRect(x: x + 4, y: y + padY, width: max(8, width - 8), height: height - padY * 2)
            drawText(text, in: rect, font: font, color: textColor, align: align)
            x += width
        }
        if bottomRule {
            PDFPalette.border.setFill()
            UIRectFill(CGRect(x: margin, y: y + height - 0.5, width: contentWidth, height: 0.5))
        }
        y += height
    }

    private func drawFooter() {
        let ruleY = bounds.height - footerReserve + 4
        PDFPalette.border.setFill()
        UIRectFill(CGRect(x: margin, y: ruleY, width: contentWidth, height: 0.5))
        let textY = ruleY + 5
        if let note = spec.footerNote, !note.isEmpty {
            drawText(
                note,
                in: CGRect(x: margin, y: textY, width: contentWidth * 0.72, height: 14),
                font: PDFPalette.footerFont,
                color: PDFPalette.secondary
            )
        }
        let total = totalPages ?? currentPage
        let pageLabel = String(format: spec.pageLabelFormat, currentPage, total)
        drawText(
            pageLabel,
            in: CGRect(x: margin + contentWidth * 0.72, y: textY, width: contentWidth * 0.28, height: 14),
            font: PDFPalette.footerFont,
            color: PDFPalette.secondary,
            align: .right
        )
    }

    private func measure(_ text: String, width: CGFloat, font: UIFont) -> CGFloat {
        let sample = text.isEmpty ? " " : text
        let attrs = attributes(font: font, color: PDFPalette.ink, align: .left)
        let rect = NSAttributedString(string: sample, attributes: attrs).boundingRect(
            with: CGSize(width: max(8, width), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        return ceil(max(font.lineHeight, rect.height))
    }

    private func drawText(
        _ text: String,
        in rect: CGRect,
        font: UIFont,
        color: UIColor,
        align: NSTextAlignment = .left
    ) {
        let attrs = attributes(font: font, color: color, align: align)
        NSAttributedString(string: text, attributes: attrs).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
    }

    private func attributes(font: UIFont, color: UIColor, align: NSTextAlignment) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byWordWrapping
        return [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ]
    }
}

import CoreGraphics
import Foundation

/// Single label/value pair shown in a PDF header block or key-value section.
struct PDFKeyValue: Equatable, Sendable {
    let label: String
    let value: String
}

/// Highlight metric card rendered near the top of a PDF report.
struct PDFKpi: Equatable, Sendable {
    let label: String
    let value: String
    let subtitle: String?

    init(label: String, value: String, subtitle: String? = nil) {
        self.label = label
        self.value = value
        self.subtitle = subtitle
    }
}

/// Horizontal text alignment inside a PDF table column.
enum PDFColumnAlignment: Equatable, Sendable {
    case left
    case center
    case right
}

/// Visual weight for a free-form text block inside a PDF report.
enum PDFTextStyle: Equatable, Sendable {
    case body
    case caption
    case callout
}

/// Declarative content block rendered sequentially by `PDFEngine`.
enum PDFSection: Equatable, Sendable {
    case table(
        title: String?,
        headers: [String],
        weights: [CGFloat],
        alignments: [PDFColumnAlignment],
        rows: [[String]],
        totalRow: [String]? = nil,
        emptyMessage: String? = nil
    )
    case keyValues(title: String?, items: [PDFKeyValue])
    case text(title: String?, content: String, style: PDFTextStyle = .body)
    case spacer(CGFloat)
}

/// Platform-native declarative description of a multi-page US Letter PDF report.
struct PDFReportSpec: Equatable, Sendable {
    let title: String
    let subtitle: String?
    let brand: String
    let generatedAtText: String?
    let metadata: [PDFKeyValue]
    let kpiCards: [PDFKpi]
    let sections: [PDFSection]
    let footerNote: String?
    let pageLabelFormat: String

    init(
        title: String,
        subtitle: String? = nil,
        brand: String = "TruckoRig",
        generatedAtText: String? = nil,
        metadata: [PDFKeyValue] = [],
        kpiCards: [PDFKpi] = [],
        sections: [PDFSection] = [],
        footerNote: String? = nil,
        pageLabelFormat: String = "Page %d of %d"
    ) {
        self.title = title
        self.subtitle = subtitle
        self.brand = brand
        self.generatedAtText = generatedAtText
        self.metadata = metadata
        self.kpiCards = kpiCards
        self.sections = sections
        self.footerNote = footerNote
        self.pageLabelFormat = pageLabelFormat
    }
}

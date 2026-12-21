import XCTest
@testable import TruckoRigDomain

final class InboundFileRoutingTests: XCTestCase {
    func testTypeByFormatMatrix() {
        let enabled: [InboundFileKind: Set<InboundFileFormat>] = [
            .load: [.xlsx, .csv, .pdf, .image, .text],
            .diesel: [.xlsx, .csv, .pdf, .image, .text],
            .def: [.csv, .pdf, .image, .text],
            .paycheck: [.xlsx, .csv, .pdf, .image, .text],
            .rateConfirmation: [.pdf, .image, .text],
            .expenses: [.pdf, .image],
            .maintenance: [.pdf, .image],
            .truck: [.pdf, .image],
            .other: [.pdf, .image],
        ]
        let formats: [InboundFileFormat] = [.xlsx, .xls, .csv, .pdf, .image, .text, .other]
        for kind in InboundFileKind.pickerOrder {
            for format in formats {
                let want = enabled[kind, default: []].contains(format)
                XCTAssertEqual(
                    InboundFileCatalog.accepts(kind, format),
                    want,
                    "\(kind) \(format)"
                )
                let row = InboundFileCatalog.rows(for: format).first { $0.kind == kind }
                XCTAssertEqual(row?.enabled, want)
            }
        }
        XCTAssertTrue(InboundFileCatalog.rows(for: .xls).allSatisfy { !$0.enabled })
        XCTAssertTrue(InboundFileCatalog.showsXlsHint(.xls))
        XCTAssertFalse(InboundFileCatalog.showsXlsHint(.xlsx))
    }

    func testDieselXlsxOpensTheSpreadsheetReview() {
        XCTAssertEqual(
            InboundFileCatalog.destination(.diesel, .xlsx),
            .dieselSpreadsheet
        )
        XCTAssertEqual(InboundFileCatalog.destination(.diesel, .pdf), .dieselReceipt)
        XCTAssertEqual(InboundFileCatalog.destination(.diesel, .csv), .dieselReceipt)
        XCTAssertEqual(InboundFileCatalog.destination(.diesel, .image), .dieselReceipt)
        XCTAssertNil(InboundFileCatalog.destination(.diesel, .xls))
    }

    func testDEFPrefixesLocationAndDoesNotTakeXlsx() {
        XCTAssertEqual(InboundFuelLocation.text(marksDEF: true, location: nil, vendor: nil), "DEF")
        XCTAssertEqual(
            InboundFuelLocation.text(marksDEF: true, location: "Pilot", vendor: "Love's"),
            "DEF · Pilot · Love's"
        )
        XCTAssertEqual(InboundFuelLocation.text(marksDEF: false, location: "Pilot", vendor: nil), "Pilot")
        XCTAssertEqual(InboundFileCatalog.destination(.def, .pdf), .dieselDEF)
        XCTAssertFalse(InboundFileCatalog.accepts(.def, .xlsx))
    }

    func testZipAndExeAreRefused() {
        let zip = Data([0x50, 0x4B, 0x03, 0x04])
        let exe = Data([0x4D, 0x5A])
        XCTAssertEqual(InboundFileFormats.detect(fileName: "archive.zip", header: zip), .other)
        XCTAssertEqual(InboundFileFormats.detect(fileName: "setup.exe", header: exe), .other)
        XCTAssertTrue(InboundFileCatalog.isUnsupported(.other))
        XCTAssertFalse(InboundFileCatalog.isUnsupported(.pdf))
        XCTAssertEqual(InboundFileFormats.detect(fileName: "fuel.xlsx", header: zip), .xlsx)
        XCTAssertEqual(
            InboundFileFormats.detect(fileName: "fuel.xls", header: Data([0xD0, 0xCF, 0x11, 0xE0])),
            .xls
        )
    }

    func testADeliveryIsImportedOnce() {
        XCTAssertFalse(InboundOnceLedger.contains("abc", ledger: ""))
        let once = InboundOnceLedger.remembering("abc", ledger: "")
        XCTAssertTrue(InboundOnceLedger.contains("abc", ledger: once))
        let again = InboundOnceLedger.remembering("abc", ledger: once)
        XCTAssertEqual(again.split(separator: "\n").filter { $0 == "abc" }.count, 1)
        var ledger = ""
        for index in 0..<50 {
            ledger = InboundOnceLedger.remembering("k\(index)", ledger: ledger)
        }
        XCTAssertFalse(InboundOnceLedger.contains("k0", ledger: ledger))
        XCTAssertTrue(InboundOnceLedger.contains("k49", ledger: ledger))
        XCTAssertEqual(ledger.split(separator: "\n").count, InboundOnceLedger.limit)
    }

    func testPickerEnablesATypeWhenAnyFileCanUseIt() {
        XCTAssertEqual(InboundFileKind.pickerOrder.count, 9)
        let mixed = InboundFileCatalog.rows(for: [.xlsx, .image])
        XCTAssertEqual(mixed.map(\.kind), InboundFileKind.pickerOrder)
        XCTAssertEqual(mixed.first { $0.kind == .expenses }?.enabled, true)
        XCTAssertEqual(mixed.first { $0.kind == .diesel }?.enabled, true)
        XCTAssertEqual(mixed.first { $0.kind == .def }?.enabled, true)
        XCTAssertFalse(InboundFileCatalog.showsXlsHint([.xlsx, .xls]))
        XCTAssertTrue(InboundFileCatalog.showsXlsHint([.xls, .xls]))
        XCTAssertFalse(InboundFileCatalog.showsXlsHint([]))
    }

    func testSelectionDropsAGuessTheFileCannotUse() {
        let sheet = InboundFileCatalog.rows(for: .xlsx)
        XCTAssertEqual(InboundFileCatalog.selection(sheet, preselect: .diesel), .diesel)
        XCTAssertNil(InboundFileCatalog.selection(sheet, preselect: .expenses))
        let photo = InboundFileCatalog.rows(for: .image)
        XCTAssertEqual(InboundFileCatalog.selection(photo, preselect: .expenses), .expenses)
    }

    func testHandoffKeepsOnlyTheSameDestination() {
        let diesel = InboundFileCatalog.kept(.diesel, formats: [.xlsx, .pdf])
        XCTAssertEqual(diesel?.destination, .dieselSpreadsheet)
        XCTAssertEqual(diesel?.indexes, [0])
        XCTAssertEqual(
            InboundFileCatalog.kept(.expenses, formats: [.xlsx, .pdf])?.destination,
            .expenses
        )
        let photo = InboundFileCatalog.kept(.expenses, formats: [.image])
        XCTAssertEqual(photo?.destination, .expenses)
        XCTAssertEqual(photo?.indexes, [0])
        XCTAssertEqual(
            InboundFileCatalog.destination(.rateConfirmation, .pdf),
            .addLoad
        )
        XCTAssertEqual(InboundFileCatalog.destination(.load, .csv), .addLoad)
        XCTAssertEqual(InboundFileCatalog.destination(.truck, .pdf), .galleryTruck)
        XCTAssertEqual(InboundFileCatalog.destination(.other, .image), .galleryOther)
        XCTAssertEqual(InboundFileCatalog.destination(.paycheck, .pdf), .addPaycheck)
    }

    func testDetectionPreselectsTheJournalTheFileLooksLike() {
        XCTAssertEqual(
            InboundTypeDetection.preselect(
                text: "Diesel\nAmount Due: $75.50",
                fileName: "fuel.txt",
                format: .text
            ),
            .diesel
        )
        XCTAssertEqual(
            InboundTypeDetection.preselect(
                text: "DEF\nAmount Due: $12.00",
                fileName: "def.txt",
                format: .text
            ),
            .def
        )
        XCTAssertEqual(
            InboundTypeDetection.preselect(
                text: "Settlement Total: $950.00",
                fileName: "pay.pdf",
                format: .pdf
            ),
            .paycheck
        )
        XCTAssertEqual(
            InboundTypeDetection.preselect(
                text: "Rate confirmation\nEstimated Rate: $1800.00",
                fileName: "ratecon.pdf",
                format: .pdf
            ),
            .rateConfirmation
        )
        XCTAssertEqual(
            InboundTypeDetection.preselect(
                text: "oil change invoice",
                fileName: "shop.jpg",
                format: .image
            ),
            .maintenance
        )
        XCTAssertEqual(
            InboundTypeDetection.preselect(
                text: "",
                fileName: "fuel.xlsx",
                format: .xlsx,
                spreadsheetParsed: true
            ),
            .diesel
        )
        XCTAssertNil(
            InboundTypeDetection.preselect(text: "hello", fileName: "note.txt", format: .text)
        )
        XCTAssertFalse(InboundTypeDetection.spreadsheetParsed(Data(), fileName: "fuel.xlsx"))
    }

    func testRecognizedLoadStillSkipsTheRefusal() {
        let decision = InboundFileGate.decide(
            text: "grocery list\nmilk",
            fileName: "note.pdf",
            hasFile: true
        )
        XCTAssertEqual(decision, .chooseType)
        XCTAssertFalse(InboundFileGate.usesNotALoadRefusal(decision))
        XCTAssertNil(InboundFileGate.refusalCopy(for: decision))
    }

    func testMaintenanceKindDecodesAndStaysInThePicker() throws {
        let decoder = JSONDecoder()
        XCTAssertEqual(
            try decoder.decode([InboundFileKind].self, from: Data(#"["maintenance"]"#.utf8)),
            [.maintenance]
        )
        XCTAssertEqual(try decoder.decode([InboundFileKind].self, from: Data(#"["diesel"]"#.utf8)), [.diesel])
        XCTAssertThrowsError(try decoder.decode([InboundFileKind].self, from: Data(#"["nope"]"#.utf8)))
        XCTAssertTrue(InboundFileKind.pickerOrder.map(\.rawValue).contains("maintenance"))
        XCTAssertEqual(InboundFileCatalog.destination(.maintenance, .pdf), .maintenance)
        XCTAssertEqual(InboundFileCatalog.destination(.expenses, .pdf), .expenses)
    }
}

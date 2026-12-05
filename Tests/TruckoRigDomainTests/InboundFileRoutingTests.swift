import XCTest
@testable import TruckoRigDomain

final class InboundFileRoutingTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_767_225_600)

    func testPickerOrderMatchesAndroidSources() {
        XCTAssertEqual(
            InboundFileKind.pickerOrder,
            [.load, .diesel, .def, .paycheck, .rateConfirmation, .expenses, .maintenance, .truck, .other]
        )
        XCTAssertEqual(InboundFileKind.pickerOrder.count, InboundFileKind.allCases.count)
    }

    func testEachKindRoutesToItsSection() {
        let expected: [(InboundFileKind, InboundFileSection)] = [
            (.load, .loads),
            (.rateConfirmation, .loads),
            (.diesel, .diesel),
            (.def, .diesel),
            (.paycheck, .paycheck),
            (.expenses, .expenses),
            (.maintenance, .maintenance),
            (.truck, .gallery),
            (.other, .gallery),
        ]
        for (kind, section) in expected {
            let route = InboundFileRouter.route(kind: kind, fileName: "note.pdf")
            XCTAssertEqual(route.section, section, "\(kind)")
            XCTAssertEqual(route.kind.section, section)
            XCTAssertFalse(route.importSpreadsheet)
        }
        XCTAssertTrue(InboundFileRouter.route(kind: .diesel, fileName: "week.xlsx").importSpreadsheet)
        XCTAssertTrue(InboundFileRouter.route(kind: .def, fileName: "week.csv").importSpreadsheet)
        XCTAssertTrue(InboundFileRouter.route(kind: .diesel, fileName: "old.xls").importSpreadsheet)
        XCTAssertFalse(InboundFileRouter.route(kind: .expenses, fileName: "week.xlsx").importSpreadsheet)
        XCTAssertTrue(InboundFileRouter.route(kind: .def, fileName: "fuel.pdf").marksDEF)
        XCTAssertEqual(InboundFileRouter.route(kind: .load, fileName: "a.pdf").scanCategory, .load)
        XCTAssertEqual(InboundFileRouter.route(kind: .truck, fileName: "a.pdf").scanCategory, .truck)
        XCTAssertNil(InboundFileRouter.route(kind: .diesel, fileName: "a.pdf").scanCategory)
    }

    func testRecognizedLoadSkipsTheTypePicker() {
        let text = """
        Rate Confirmation
        Load # NW-44921
        Broker: Northwind Logistics
        Rate: $2,450.00
        Miles: 780
        Pickup: Dallas, TX 75201
        Delivery: Atlanta, GA 30301
        Pickup Date: 03/12/2026
        Delivery Date: 03/14/2026
        """
        let decision = InboundFileGate.decide(
            text: text,
            fileName: "rate.pdf",
            hasFile: true,
            reference: reference
        )
        guard case .importLoads(let loads) = decision else {
            return XCTFail("expected a load import, got \(decision)")
        }
        XCTAssertEqual(loads.first?.tripId, "NW-44921")
        XCTAssertFalse(InboundFileGate.usesNotALoadRefusal(decision))
        XCTAssertNil(InboundFileGate.refusalCopy(for: decision))
    }

    func testUnrecognizedFileAsksForATypeInsteadOfTheNotALoadRefusal() {
        let decision = InboundFileGate.decide(
            text: "grocery list\nmilk\nbread\nsee you Sunday",
            fileName: "note.pdf",
            hasFile: true,
            reference: reference
        )
        XCTAssertEqual(decision, .chooseType)
        XCTAssertFalse(InboundFileGate.usesNotALoadRefusal(decision))
        XCTAssertNil(InboundFileGate.refusalCopy(for: decision))
        for phrase in InboundFileGate.retiredNotALoadPhrases {
            XCTAssertNotEqual(InboundFileGate.refusalCopy(for: decision), phrase)
        }
    }

    func testFuelReceiptAndEmptyFileAskForAType() {
        let fuel = InboundFileGate.decide(
            text: "Pilot Travel Center\nDiesel 82.4 gal\nTotal $351.10",
            fileName: "pump.jpg",
            hasFile: true,
            reference: reference
        )
        XCTAssertEqual(fuel, .chooseType)
        let empty = InboundFileGate.decide(text: "   ", fileName: "book.xlsx", hasFile: true)
        XCTAssertEqual(empty, .chooseType)
        XCTAssertEqual(InboundFileGate.decide(text: "", fileName: nil, hasFile: false), .unreadable)
        XCTAssertFalse(InboundFileGate.usesNotALoadRefusal(.unreadable))
    }

    func testOpenExtensions() {
        XCTAssertTrue(InboundFileGate.acceptsOpen(pathExtension: "XLSX"))
        XCTAssertTrue(InboundFileGate.acceptsOpen(pathExtension: "xls"))
        XCTAssertTrue(InboundFileGate.acceptsOpen(pathExtension: "csv"))
        XCTAssertTrue(InboundFileGate.acceptsOpen(pathExtension: "pdf"))
        XCTAssertFalse(InboundFileGate.acceptsOpen(pathExtension: "exe"))
    }
}

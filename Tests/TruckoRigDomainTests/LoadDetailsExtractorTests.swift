import Foundation
import XCTest
@testable import TruckoRigDomain

final class LoadDetailsExtractorTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_795_000_000)

    private func details(_ text: String) -> (LoadFields, LoadDetails) {
        let fields = LoadFieldsExtractor.extract(text, reference: reference)
        return (fields, LoadDetailsExtractor.extract(text, fields: fields, reference: reference))
    }

    func testRelayStopsKeepHubCodesAndMiddleStop() {
        let text = """
            Relay trip VRID 114H9K2M8
            PU: BFI4 Kent WA 11/29 22:15 (drop & hook empty 53)
            Stop 2: PDX9 Troutdale OR 11/30 03:30
            Stop 3: GEG1 Spokane WA 11/30 11:00
            Est payout $1,385.40 | 492 mi | Power Only
            """
        let (fields, out) = details(text)
        XCTAssertEqual(out.stops.map(\.displayLocation),
                       ["BFI4 — Kent, WA", "PDX9 — Troutdale, OR", "GEG1 — Spokane, WA"])
        XCTAssertEqual(out.stops.map(\.role), [.pickup, .intermediate, .delivery])
        XCTAssertEqual(out.stops[1].date, "2026-11-30")
        XCTAssertEqual(out.stops[1].timeStart, "03:30")
        XCTAssertEqual(out.equipment, "Power Only")
        XCTAssertEqual(fields.pointA, "Kent, WA")
        XCTAssertEqual(fields.pointB, "Spokane, WA")
    }

    func testSpanishIntermediateDeliveryAndBeforeWindow() {
        let text = """
            Carga #309184 - 2 paradas
            Recoge: Ontario CA 11/30 0700
            Entrega 1: Phoenix AZ 11/30 16:00
            Entrega 2: Tucson AZ 12/01 antes de las 10:00 AM
            Tarifa $1,600 todo incluido (485 mi). Reefer 36F. BOL# 77219A
            """
        let (fields, out) = details(text)
        XCTAssertEqual(fields.tripId, "309184")
        XCTAssertEqual(out.references.bolNumber, "77219A")
        XCTAssertEqual(out.stops.map(\.city), ["Ontario", "Phoenix", "Tucson"])
        XCTAssertEqual(out.stops[0].timeStart, "07:00")
        XCTAssertEqual(out.stops[2].timeKind, .before)
        XCTAssertEqual(out.stops[2].timeEnd, "10:00")
        XCTAssertEqual(out.stops[2].date, "2026-12-01")
        XCTAssertEqual(out.equipment, "Reefer 36F")
    }

    func testRussianChatWindowsZipWeightAndPickupNumberHint() {
        let text = """
            Брат, есть хороший груз на завтра
            Загрузка: Chicago IL (60632) 08:00-14:00 FCFS
            Выгрузка: Dallas TX 02.12 в 07:00 строго по аппоинтменту
            Рейт 2650$ алл ин, 925 миль, вес 36к, драй ван
            PU# 773419, трекинг обязателен иначе штраф 150
            """
        let (fields, out) = details(text)
        XCTAssertEqual(fields.rate, 2650)
        XCTAssertEqual(out.stops.first?.zip, "60632")
        XCTAssertEqual(out.stops.first?.timeKind, .fcfs)
        XCTAssertEqual(out.stops.first?.timeStart, "08:00")
        XCTAssertEqual(out.stops.last?.date, "2026-12-02")
        XCTAssertEqual(out.stops.last?.timeStart, "07:00")
        XCTAssertEqual(out.weightLbs, 36_000)
        XCTAssertEqual(out.references.pickupNumber, "773419")
        // Old fixture 106 expects PU# as the load id when the text has no other id: kept, but flagged as a hint.
        XCTAssertEqual(fields.tripId, "773419")
        XCTAssertTrue(out.warnings.contains(.pickupNumberUsedAsId))
    }

    func testRealLoadNumberBeatsPickupNumber() {
        let text = "Load # 5521907\nPU# 773419\nPickup: Gary, IN 12/04\nDelivery: Louisville, KY 12/05\n$1,100"
        let (fields, out) = details(text)
        XCTAssertEqual(fields.tripId, "5521907")
        XCTAssertEqual(out.references.pickupNumber, "773419")
        XCTAssertFalse(out.warnings.contains(.pickupNumberUsedAsId))
    }

    func testUzbekGachaIsABeforeWindowAndShortFCFS() {
        let text = "Load # 884120\nYuklash (PU): Gary IN 12/04 FCFS 8-3\n" +
            "Tushirish (DEL): Nashville TN 30/11 10:00 gacha"
        let out = details(text).1
        XCTAssertEqual(out.stops.first?.timeKind, .fcfs)
        XCTAssertEqual(out.stops.first?.timeStart, "08:00")
        XCTAssertEqual(out.stops.first?.timeEnd, "15:00")
        XCTAssertEqual(out.stops.last?.timeKind, .before)
        XCTAssertEqual(out.stops.last?.timeEnd, "10:00")
    }

    func testRateConStreetZipAndWeight() {
        let text = """
            Load: 20529827
            Pick-up: Sierra Wine Warehouse 210 Vintner Way, Stockton, CA 95206 12/15/2026
            Delivery: Delta Auto Parts 4100 Assembly Dr, Dearborn, MI 48120 12/16/2026 09:00
            Weight: 12000 lbs
            """
        let out = details(text).1
        XCTAssertEqual(out.stops.first?.street, "210 Vintner Way")
        XCTAssertEqual(out.stops.first?.zip, "95206")
        XCTAssertEqual(out.stops.last?.zip, "48120")
        XCTAssertEqual(out.stops.last?.windowSummary, "2026-12-16 09:00")
        XCTAssertEqual(out.weightLbs, 12_000)
    }

    func testDATLayoutAttachesDatesToTheirStops() {
        let text = """
            Origin: Gary, IN
            Destination: Louisville, KY
            Pick-up Date: 12/13/2026
            Pick-up Time: 09:00
            Delivery Date: 12/15/2026
            Equipment: 53 ft Van
            Weight: 12000 lbs
            Rate: $1,410.00
            """
        let out = details(text).1
        XCTAssertEqual(out.stops.first?.date, "2026-12-13")
        XCTAssertEqual(out.stops.first?.timeStart, "09:00")
        XCTAssertEqual(out.stops.last?.date, "2026-12-15")
        XCTAssertEqual(out.equipment, "53 ft Van")
    }

    func testPlainTextWithoutStopsFallsBackToFlatFields() {
        let text = "Load #45035571 · Baton Rouge, LA → Laredo, TX · Pickup 12/04 09:30 · Deliver 12/05 14:00 · $3,285"
        let (_, out) = details(text)
        XCTAssertEqual(out.stops.map(\.role), [.pickup, .delivery])
    }
}

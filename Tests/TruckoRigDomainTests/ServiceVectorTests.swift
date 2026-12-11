import Foundation
import XCTest
@testable import TruckoRigDomain

/// Runs every case in `service_vectors.json` (byte-for-byte the same file as Android's) through
/// `ServiceReceiptEngine`. A field the vector leaves out must stay empty.
final class ServiceVectorTests: XCTestCase {
    private struct Vector: Decodable {
        let id: String
        let kind: String
        let text: String
        let expect: [String: String]
    }

    private struct Document: Decodable {
        let vectors: [Vector]
    }

    func testEveryServiceVectorReadsTheSameAsAndroid() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "service_vectors", withExtension: "json"))
        let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: url))
        XCTAssertGreaterThanOrEqual(document.vectors.count, 15)
        var actual: [String: [String: String]] = [:]
        for vector in document.vectors {
            let kind = try XCTUnwrap(ServiceKind(rawValue: vector.kind), vector.id)
            let reading = ServiceReceiptEngine.read(vector.text, kind: kind)
            actual[vector.id] = reading.fields
            XCTAssertEqual(reading.fields, vector.expect, vector.id)
        }
        if let path = ProcessInfo.processInfo.environment["SERVICE_VECTORS_DUMP"] {
            let data = try JSONSerialization.data(withJSONObject: actual, options: [.sortedKeys, .prettyPrinted])
            try data.write(to: URL(fileURLWithPath: path))
        }
    }

    // Same cases as Android `ServiceReceiptEngineTest`.

    func testLabeledTotalIsConfirmedAndLooseTotalIsCheck() {
        let labeled = ServiceReceiptEngine.read("SHOP\nDate: 2026-12-01\nGrand Total $50.00", kind: .maintenance)
        XCTAssertEqual(labeled.confidence["totalCents"], .high)
        let loose = ServiceReceiptEngine.read("SHOP\n2026-12-01\nFilter $12.00\n$50.00", kind: .maintenance)
        XCTAssertEqual(loose["totalCents"], "5000")
        XCTAssertEqual(loose.confidence["totalCents"], .medium)
    }

    func testMaintenanceNeverGuessesAnExpenseCategory() {
        XCTAssertNil(ServiceReceiptEngine.read("Truck wash bay repair\nTotal 80.00", kind: .maintenance)["category"])
    }

    func testLumperWinsOverOtherWords() {
        XCTAssertEqual(ServiceReceiptEngine.category("Lumper fee, parking lot B"), .lumper)
        XCTAssertEqual(ServiceReceiptEngine.category("NJ Turnpike toll"), .tolls)
        XCTAssertNil(ServiceReceiptEngine.category("Coffee and snacks"))
    }
}

/// Same cases as Android `ScanDuplicateGuardTest`.
final class ScanDuplicateGuardTests: XCTestCase {
    private let saved = [
        SavedAmount(id: "a", date: "2026-12-09", totalCents: 43_802),
        SavedAmount(id: "b", date: "2026-12-01", totalCents: 43_802),
        SavedAmount(id: "c", date: "2026-12-09", totalCents: 12_000),
    ]

    func testSameAmountSameDayIsADuplicate() {
        XCTAssertEqual(ScanDuplicateGuard.find(date: "2026-12-09", totalCents: 43_802, saved: saved)?.id, "a")
    }

    func testOneDayApartStillMatches() {
        XCTAssertEqual(ScanDuplicateGuard.find(date: "2026-12-10", totalCents: 43_802, saved: saved)?.id, "a")
    }

    func testTwoDaysApartOrOtherAmountIsNew() {
        XCTAssertNil(ScanDuplicateGuard.find(date: "2026-12-11", totalCents: 43_802, saved: saved))
        XCTAssertNil(ScanDuplicateGuard.find(date: "2026-12-09", totalCents: 43_803, saved: saved))
    }

    func testMissingDateOrAmountNeverWarns() {
        XCTAssertNil(ScanDuplicateGuard.find(date: nil, totalCents: 43_802, saved: saved))
        XCTAssertNil(ScanDuplicateGuard.find(date: "12/09/2026", totalCents: 43_802, saved: saved))
        XCTAssertNil(ScanDuplicateGuard.find(date: "2026-12-09", totalCents: nil, saved: saved))
        XCTAssertNil(ScanDuplicateGuard.find(date: "2026-12-09", totalCents: 0, saved: saved))
    }

    func testBrokenSavedDateIsSkipped() {
        let rows = [
            SavedAmount(id: "x", date: "", totalCents: 500),
            SavedAmount(id: "y", date: "2026-12-09T08:00", totalCents: 500),
        ]
        XCTAssertEqual(ScanDuplicateGuard.find(date: "2026-12-09", totalCents: 500, saved: rows)?.id, "y")
    }
}

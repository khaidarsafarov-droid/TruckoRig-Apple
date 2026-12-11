import Foundation
import XCTest
@testable import TruckoRigDomain

/// Runs every case in `receipt_vectors.json` (byte-for-byte the same file as Android's) through
/// `ReceiptParsingEngine`. A field the vector leaves out must stay empty, so both apps read every receipt alike.
final class ReceiptVectorTests: XCTestCase {
    private struct Vector: Decodable {
        let id: String
        let kind: String
        let text: String
        let expect: [String: String]
    }

    private struct Document: Decodable {
        let reference: String
        let timeZone: String
        let vectors: [Vector]
    }

    func testEveryVectorReadsTheSameAsAndroid() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "receipt_vectors", withExtension: "json"))
        let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: url))
        let timeZone = try XCTUnwrap(TimeZone(identifier: document.timeZone))
        let parts = document.reference.split(separator: "-").compactMap { Int($0) }
        let day = try XCTUnwrap(ParserDay(year: parts[0], month: parts[1], day: parts[2]))
        let reference = try XCTUnwrap(day.date(timeZone: timeZone, hour: 12))
        XCTAssertGreaterThanOrEqual(document.vectors.count, 60)
        var actual: [String: [String: String]] = [:]
        for vector in document.vectors {
            let kind = try XCTUnwrap(ReceiptKind(rawValue: vector.kind), vector.id)
            let reading = ReceiptParsingEngine.read(vector.text, kind: kind, reference: reference, timeZone: timeZone)
            actual[vector.id] = reading.fields
            XCTAssertEqual(reading.fields, vector.expect, vector.id)
        }
        if let path = ProcessInfo.processInfo.environment["RECEIPT_VECTORS_DUMP"] {
            let data = try JSONSerialization.data(withJSONObject: actual, options: [.sortedKeys, .prettyPrinted])
            try data.write(to: URL(fileURLWithPath: path))
        }
    }
}

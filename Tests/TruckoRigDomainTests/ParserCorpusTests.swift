import XCTest
@testable import TruckoRigDomain

/// Shared golden cases. Each later parser group adds a JSON file under `parser-corpus/`.
final class ParserCorpusTests: XCTestCase {
    func testCoreCorpus() throws {
        let root = try XCTUnwrap(Bundle.module.url(forResource: "parser-corpus", withExtension: nil))
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".json") }
        XCTAssertFalse(names.isEmpty)
        for name in names.sorted() {
            let data = try Data(contentsOf: root.appendingPathComponent(name))
            let file = try JSONDecoder().decode(CorpusFile.self, from: data)
            for item in file.cases {
                check(item)
            }
        }
    }

    func testJanuaryReadsDecemberAsLastYear() throws {
        let today = try XCTUnwrap(ParserDay(year: 2026, month: 1, day: 2))
        let found = MultilingualDate.extract("pickup Dec 30", today: today)
        XCTAssertEqual(found, ParserDay(year: 2025, month: 12, day: 30))
    }

    func testJanitorIsNotJanuary() throws {
        let today = try XCTUnwrap(ParserDay(year: 2026, month: 1, day: 2))
        XCTAssertNil(MultilingualDate.extract("janitor 5", today: today))
        XCTAssertEqual(
            MultilingualDate.extract("january 5", today: today),
            ParserDay(year: 2026, month: 1, day: 5)
        )
    }

    private func check(_ item: CorpusCase) {
        switch item.parser {
        case "decimal":
            let kind = NumberKind(rawValue: item.kind ?? "amount") ?? .amount
            let parsed = DecimalInput.parse(item.input, kind: kind)
            if item.expected.valueExists == false {
                XCTAssertNil(parsed, item.id)
            } else if let want = item.expected.value {
                XCTAssertEqual(parsed ?? -999, want, accuracy: 0.001, item.id)
            }
        case "date":
            let iso = ReceiptDateParser.normalize(
                item.input,
                defaultYear: item.year ?? 2026,
                preferDayFirst: item.preferDayFirst ?? false
            )
            XCTAssertEqual(iso, item.expected.iso ?? "", item.id)
        case "decision":
            let assessment = ParseAssessment.assess(
                confidence: item.confidence ?? 0,
                hasValue: item.hasValue ?? true,
                crossCheckPassed: item.crossCheck ?? true
            )
            XCTAssertEqual(assessment.decision.rawValue, item.expected.decision, item.id)
        case "money":
            let values = MoneyScan.amounts(in: item.input ?? "").map(\.value)
            XCTAssertEqual(values.count, item.expected.values?.count ?? 0, item.id)
            for (got, want) in zip(values, item.expected.values ?? []) {
                XCTAssertEqual(got, want, accuracy: 0.001, item.id)
            }
        case "sanitize":
            XCTAssertEqual(ParseInputSanitizer.field(item.input ?? ""), item.expected.text, item.id)
        case "cross":
            let passed = CrossCheck.product(item.left ?? 0, item.right ?? 0, equals: item.total ?? 0)
            XCTAssertEqual(passed, item.expected.passed, item.id)
        default:
            XCTFail("unknown parser \(item.parser) in \(item.id)")
        }
    }
}

private struct CorpusFile: Decodable {
    var cases: [CorpusCase]
}

private struct CorpusCase: Decodable {
    var id: String
    var parser: String
    var input: String?
    var kind: String?
    var year: Int?
    var preferDayFirst: Bool?
    var confidence: Double?
    var hasValue: Bool?
    var crossCheck: Bool?
    var left: Double?
    var right: Double?
    var total: Double?
    var expected: CorpusExpected
}

private struct CorpusExpected: Decodable {
    var value: Double?
    var valueExists: Bool = true
    var iso: String?
    var decision: String?
    var values: [Double]?
    var text: String?
    var passed: Bool?

    enum CodingKeys: String, CodingKey {
        case value, iso, decision, values, text, passed
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        if box.contains(.value) {
            if try box.decodeNil(forKey: .value) {
                valueExists = false
                value = nil
            } else {
                value = try box.decode(Double.self, forKey: .value)
            }
        }
        iso = try box.decodeIfPresent(String.self, forKey: .iso)
        decision = try box.decodeIfPresent(String.self, forKey: .decision)
        values = try box.decodeIfPresent([Double].self, forKey: .values)
        text = try box.decodeIfPresent(String.self, forKey: .text)
        passed = try box.decodeIfPresent(Bool.self, forKey: .passed)
    }
}

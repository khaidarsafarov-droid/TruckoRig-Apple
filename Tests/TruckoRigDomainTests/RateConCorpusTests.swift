import Foundation
import XCTest
@testable import TruckoRigDomain

/// Runs every corpus sample (the same files as the Android corpus test) through `LoadFieldsExtractor` and compares
/// rate, miles, trip/load id and pickup/delivery cities with the expected JSON.
final class RateConCorpusTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_795_000_000)

    private var root: URL? { Bundle.module.url(forResource: "ratecon-corpus", withExtension: nil) }

    private func norm(_ text: String?) -> String {
        (text ?? "").lowercased().filter { $0.isLetter && $0.isASCII || $0.isNumber && $0.isASCII }
    }

    private func failures(_ fields: LoadFields, expected: [String: Any]) -> [String] {
        var fails: [String] = []
        if let rate = expected["rate"] as? [String: Any], let total = rate["total"] as? Double,
           abs(fields.rate - total) > 0.01 {
            fails.append("rate exp=\(total) got=\(fields.rate)")
        }
        if let miles = expected["miles"] as? Double, miles > 0, abs(fields.miles - miles) > miles * 0.01 {
            fails.append("miles exp=\(miles) got=\(fields.miles)")
        }
        let ids = ["tripId", "loadId"].compactMap { expected[$0] as? String }.filter { !$0.isEmpty }
        if !ids.isEmpty, !ids.contains(where: { norm(fields.tripId).contains(norm($0)) }) {
            fails.append("id exp=\(ids) got=\(fields.tripId)")
        }
        for (key, got) in [("pickup", fields.pointA), ("delivery", fields.pointB)] {
            if let stop = expected[key] as? [String: Any], let city = stop["city"] as? String,
               !norm(got).contains(norm(city)) {
                fails.append("\(key) exp=\(city) got=\(got)")
            }
        }
        return fails
    }

    func testCorpusPassRates() throws {
        let root = try XCTUnwrap(root)
        let index = try String(contentsOf: root.appendingPathComponent("index.csv"), encoding: .utf8)
        let real = Set(index.components(separatedBy: "\n").dropFirst().filter { $0.contains(",real,") }
            .map { String($0.prefix(3)) })
        let samples = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("samples").path)
        var realPass = 0, realTotal = 0, synthPass = 0, synthTotal = 0
        var report: [String] = []
        var oldReal = 0, oldSynth = 0
        var datePass = 0, dateTotal = 0
        var dateFails: [String] = []
        let expectedDir = root.appendingPathComponent("expected")
        for file in try FileManager.default.contentsOfDirectory(atPath: expectedDir.path).sorted() {
            let id = String(file.prefix(3))
            guard let sampleName = samples.first(where: { $0.hasPrefix(id + "_") }) else { continue }
            let text = try String(contentsOf: root.appendingPathComponent("samples/\(sampleName)"), encoding: .utf8)
            let data = try Data(contentsOf: expectedDir.appendingPathComponent(file))
            let expected = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let fields = LoadFieldsExtractor.extract(text, reference: reference)
            let fails = failures(fields, expected: expected)
            if let pickup = expected["pickup"] as? [String: Any], let want = pickup["date"] as? String {
                dateTotal += 1
                let got = fields.date.map { Self.isoDay($0) } ?? ""
                if got == want { datePass += 1 } else { dateFails.append("\(id) date exp=\(want) got=\(got)") }
            }
            // What the app read before the merge layer: the ranked parsers, then the partial Relay draft.
            let old = (InboundLoadParser.parseAll(text, reference: reference).first
                ?? LoadMessageParser.parseDrafts(text, reference: reference).first).map(LoadFields.init) ?? LoadFields()
            if failures(old, expected: expected).isEmpty {
                if real.contains(id) { oldReal += 1 } else { oldSynth += 1 }
            }
            if real.contains(id) {
                realTotal += 1
                if fails.isEmpty { realPass += 1 }
            } else {
                synthTotal += 1
                if fails.isEmpty { synthPass += 1 }
            }
            if !fails.isEmpty { report.append("\(id) real=\(real.contains(id)): \(fails)") }
        }
        print("CORPUS real \(realPass)/\(realTotal) synthetic \(synthPass)/\(synthTotal) " +
              "(before: real \(oldReal), synthetic \(oldSynth)) date \(datePass)/\(dateTotal)\n" +
              (report + dateFails).joined(separator: "\n"))
        XCTAssertGreaterThanOrEqual(Double(realPass) / Double(max(realTotal, 1)), 0.95, report.joined(separator: "\n"))
        XCTAssertGreaterThanOrEqual(Double(synthPass) / Double(max(synthTotal, 1)), 0.88)
        XCTAssertGreaterThanOrEqual(Double(datePass) / Double(max(dateTotal, 1)), 0.8)
    }

    private static func isoDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// Broker names (real samples) and appointment dates must stay above the Android floors (90% / 70%).
    func testBrokerAndWindowFloors() throws {
        let root = try XCTUnwrap(root)
        let index = try String(contentsOf: root.appendingPathComponent("index.csv"), encoding: .utf8)
        let real = Set(index.components(separatedBy: "\n").dropFirst().filter { $0.contains(",real,") }
            .map { String($0.prefix(3)) })
        let samples = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("samples").path)
        let expectedDir = root.appendingPathComponent("expected")
        var brokers = 0, brokerHits = 0, windows = 0, windowHits = 0
        for file in try FileManager.default.contentsOfDirectory(atPath: expectedDir.path).sorted() {
            let id = String(file.prefix(3))
            guard let name = samples.first(where: { $0.hasPrefix(id + "_") }) else { continue }
            let text = try String(contentsOf: root.appendingPathComponent("samples/\(name)"), encoding: .utf8)
            let data = try Data(contentsOf: expectedDir.appendingPathComponent(file))
            let expected = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let fields = LoadFieldsExtractor.extract(text, reference: reference)
            let found = LoadReviewAnalyzer.analyze(text, fields: fields, today: reference)
            let broker = (expected["broker"] as? String) ?? ""
            let generic = ["template", "sample", "fixture"].contains { broker.lowercased().contains($0) }
            if real.contains(id), !broker.isEmpty, !generic {
                brokers += 1
                let head = found.broker?.split(separator: " ").first.map(String.init) ?? ""
                if !head.isEmpty, broker.lowercased().contains(head.lowercased()) { brokerHits += 1 }
            }
            for (key, got) in [("pickup", found.pickupWindow), ("delivery", found.deliveryWindow)] {
                guard let date = (expected[key] as? [String: Any])?["date"] as? String, !date.isEmpty else { continue }
                windows += 1
                if got?.date == date { windowHits += 1 }
            }
        }
        print("REVIEW brokers \(brokerHits)/\(brokers) windows \(windowHits)/\(windows)")
        XCTAssertGreaterThanOrEqual(Double(brokerHits), Double(brokers) * 0.9)
        XCTAssertGreaterThanOrEqual(Double(windowHits), Double(windows) * 0.7)
    }
}

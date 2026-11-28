import XCTest
@testable import TruckoRigDomain

/// Amazon Relay "📍N#:" stop-list trip text with Unicode-bold labels, emoji and em-dash separators.
final class RelayStopListFormatTests: XCTestCase {

    private let reference = makeDate(2026, 11, 28, 9, 0)

    private let sample = """
    🗺𝗧𝗿𝗶𝗽 𝗜𝗗 : T-114R1S5MH

    📍1#: 115DZR7G2
    Loaded - Preloaded
    Fri, Nov 27, 10:45 AM EST
     CMH4
     1550 W Main St
     West Jefferson, OH 43162-9747
    —————————————
    📍2#: 115DZR7G2
    Loaded - Preloaded
    Fri, Nov 27, 07:51 PM EST
     WWS1
     776 Saegers Station Rd
     Montgomery, PA 17752
    —————————————
    📍3#: 11215K1PW
    Empty - Drop
    Fri, Nov 27, 10:09 PM EST
     QYY4
     251 W Woodhill
     Frailey Township, PA 17981-1639
    —————————————
    💰 𝗥𝗮𝘁𝗲: $1771.47
     💰 Per mile: $3.63/mi

    🚛 𝗧𝗿𝗶𝗽: 487.37mi
     🕒 Duration: 0d 11h

    ❌Late PU: $1000
    ❌Late DEL: $700
    ❌No Update: $200
    ❌No PU, DEL trailer photos: $200
    """

    func testParsesTripWithThreeStops() throws {
        let result = try AmazonRelayParser.parse(sample, reference: reference, timeZone: testTimeZone).get()
        XCTAssertEqual(result.tripId, "T-114R1S5MH")
        XCTAssertEqual(result.totalRate, 1771.47, accuracy: 0.001)
        XCTAssertEqual(result.totalMiles, 487.37, accuracy: 0.001)
        XCTAssertEqual(result.load.stops.count, 3)
        XCTAssertEqual(result.load.pointA, "West Jefferson, OH")
        XCTAssertEqual(result.load.pointB, "Frailey Township, PA")
        XCTAssertEqual(result.load.stops.map(\.type), [.pickup, .pickup, .delivery])
        XCTAssertEqual(result.load.stops.first?.puNumber, "115DZR7G2")
        XCTAssertEqual(result.load.stops.first?.facility, "CMH4")
        XCTAssertNotNil(result.load.stops.first?.scheduledTime)
    }

    func testPenaltyAmountsAreNeverTheRate() throws {
        let result = try AmazonRelayParser.parse(sample, reference: reference, timeZone: testTimeZone).get()
        XCTAssertFalse([1000, 700, 200].contains(result.totalRate))
    }

    func testPlainTextWithoutEmojiParsesTheSame() throws {
        let plain = sample.replacingOccurrences(of: "📍", with: "").replacingOccurrences(of: "💰", with: "")
        let result = try AmazonRelayParser.parse(plain, reference: reference, timeZone: testTimeZone).get()
        XCTAssertEqual(result.totalRate, 1771.47, accuracy: 0.001)
        XCTAssertEqual(result.load.stops.count, 3)
    }

    func testMissingRateStillFillsEveryOtherField() {
        let noRate = sample.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.contains("𝗥𝗮𝘁𝗲") && !$0.contains("Per mile") }
            .joined(separator: "\n")
        XCTAssertEqual(AmazonRelayParser.diagnose(noRate), .missingRate)
        let drafts = LoadMessageParser.parseDrafts(noRate, reference: reference, timeZone: testTimeZone)
        XCTAssertEqual(drafts.count, 1)
        let draft = drafts[0]
        XCTAssertEqual(draft.tripId, "T-114R1S5MH")
        XCTAssertEqual(draft.totalRate, 0)
        XCTAssertEqual(draft.totalMiles, 487.37, accuracy: 0.001)
        XCTAssertEqual(draft.pointA, "West Jefferson, OH")
        XCTAssertEqual(draft.pointB, "Frailey Township, PA")
    }

    func testMissingAddressesAndTripIdStillGiveADraft() {
        let text = "Total Rate unknown\nRate: $1200\nTrip: 300 mi"
        let drafts = LoadMessageParser.parseDrafts(text, reference: reference, timeZone: testTimeZone)
        XCTAssertEqual(drafts.first?.totalRate ?? 0, 1200, accuracy: 0.001)
        XCTAssertEqual(drafts.first?.tripId, "")
        XCTAssertTrue(drafts.first?.stops.isEmpty ?? false)
        // Not load-like at all -> no draft, and nothing to fill.
        XCTAssertTrue(LoadMessageParser.parseDrafts("hello there", reference: reference).isEmpty)
    }

    func testTypeHintsDecideMiddleStops() {
        XCTAssertEqual(LoadMessageParser.typeFromHint("Empty - Drop"), .delivery)
        XCTAssertEqual(LoadMessageParser.typeFromHint("Loaded - Preloaded"), .pickup)
        XCTAssertEqual(LoadMessageParser.typeFromHint("Live Load"), .pickup)
        XCTAssertEqual(LoadMessageParser.typeFromHint("Unload"), .delivery)
        XCTAssertNil(LoadMessageParser.typeFromHint(nil))
    }

    func testTelegramBotSavesTheFullTripText() {
        guard case .saveLoads(let loads) = TelegramIngest.decide(sample, reference: reference) else {
            return XCTFail("a complete trip must be saved")
        }
        XCTAssertEqual(loads.first?.tripId, "T-114R1S5MH")
        XCTAssertEqual(loads.first?.totalRate ?? 0, 1771.47, accuracy: 0.001)
    }

    func testTelegramBotReportsFoundAndMissingInsteadOfRejecting() {
        let noRate = sample.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.contains("𝗥𝗮𝘁𝗲") && !$0.contains("Per mile") }
            .joined(separator: "\n")
        guard case .partialLoad(let found, let missing, _) = TelegramIngest.decide(noRate, reference: reference) else {
            return XCTFail("a trip without a rate must come back as a partial load")
        }
        XCTAssertTrue(found.contains("T-114R1S5MH"))
        XCTAssertTrue(found.contains("West Jefferson, OH"))
        XCTAssertEqual(missing, ["rate"])
    }
}

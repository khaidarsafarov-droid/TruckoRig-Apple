import XCTest
@testable import TruckoRigDomain

final class StructuredLoadParserTests: XCTestCase {
    func testJSONLoad() throws {
        let json = """
        {"loadNumber":"69875652","carrierPay":2100,"miles":1146,"stops":[
        {"type":"PICKUP","city":"Baton Rouge","state":"LA"},{"type":"DELIVERY","city":"Gloucester","state":"MA"}]}
        """
        let out = try XCTUnwrap(StructuredLoadParser.extract(json))
        XCTAssertEqual(out.loadId, "69875652")
        XCTAssertEqual(out.rate, 2100)
        XCTAssertEqual(out.miles, 1146)
        XCTAssertEqual(out.pickup, "Baton Rouge, LA")
        XCTAssertEqual(out.delivery, "Gloucester, MA")
    }

    func testTabTableWithCityAndStateColumns() throws {
        let table = "Load #\tPU City\tPU St\tDEL City\tDEL St\tMiles\tRate\tRPM\n" +
            "72062276\tGary\tIN\tPaterson\tNJ\t1198\t$1,160\t0.97"
        let out = try XCTUnwrap(StructuredLoadParser.extract(table))
        XCTAssertEqual(out.rate, 1160)
        XCTAssertEqual(out.pickup, "Gary, IN")
        XCTAssertEqual(out.delivery, "Paterson, NJ")
    }

    func testQuotedCSVKeepsCommasInsidePlaces() throws {
        let csv = "load_id,origin,destination,linehaul,total,miles\n" +
            "44494128,\"Lake Charles, LA\",\"Dearborn, MI\",\"3,100.00\",\"3,325.00\",1585"
        let out = try XCTUnwrap(StructuredLoadParser.extract(csv))
        XCTAssertEqual(out.rate, 3325)
        XCTAssertEqual(out.pickup, "Lake Charles, LA")
    }

    func testEDI204() throws {
        let edi = "ST*204*0001\nB2**EXAM**18717995**PP\nS5*1*CL\nN4*Denver*CO*80216\n" +
            "S5*2*CU\nN4*Louisville*KY*40214\n" +
            "L3*12000*G*****141000*400"
        let out = try XCTUnwrap(StructuredLoadParser.extract(edi))
        XCTAssertEqual(out.loadId, "18717995")
        XCTAssertEqual(out.rate, 1410)
        XCTAssertEqual(out.delivery, "Louisville, KY")
    }

    func testTableUsesTheFirstLoadInsteadOfSummingRates() throws {
        let table = "Load #\tPU City\tRate\n111\tGary\t1000\n222\tDallas\t2000\n"
        let out = try XCTUnwrap(StructuredLoadParser.extract(table))
        XCTAssertEqual(out.loadId, "111")
        XCTAssertEqual(out.rate, 1000)
        XCTAssertEqual(out.pickup, "Gary")
    }

    func testFreeTextIsNotStructured() {
        XCTAssertNil(StructuredLoadParser.extract("Pickup Dallas, TX tomorrow, delivery Atlanta, GA, rate $1,800"))
    }
}

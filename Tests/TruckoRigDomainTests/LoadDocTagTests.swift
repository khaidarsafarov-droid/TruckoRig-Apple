import XCTest
@testable import TruckoRigDomain

/// GB-138 2.7: `docTag` on scans[] uses Android's values and is left out when untagged.
final class LoadDocTagTests: XCTestCase {
    func testStoredValuesMatchAndroid() {
        XCTAssertEqual(LoadDocTag.allCases.map(\.rawValue), ["BOL", "RATE_CON", "LUMPER", "SCALE", "RECEIPT", "OTHER"])
        XCTAssertEqual(LoadDocTag.fromStored(" rate_con "), .rateCon)
        XCTAssertNil(LoadDocTag.fromStored(nil))
        XCTAssertNil(LoadDocTag.fromStored(""))
        XCTAssertNil(LoadDocTag.fromStored("INVOICE"))
    }

    func testScanDocTagRoundTripsAndIsOmittedWhenNil() throws {
        let backup = BackupData(scans: [
            BackupScan(id: "1", fileName: "a.pdf", docTag: "BOL"),
            BackupScan(id: "2", fileName: "b.pdf"),
        ])
        let json = BackupDataCodec.encode(backup)
        XCTAssertEqual(json.components(separatedBy: "\"docTag\"").count - 1, 1)
        let scans = try XCTUnwrap(try BackupDataCodec.decode(json).scans)
        XCTAssertEqual(scans.map(\.docTag), ["BOL", nil])
    }

    func testUnknownTagFromANewerFileReadsAsUntagged() throws {
        let backup = BackupData(scans: [BackupScan(id: "1", fileName: "a.pdf", docTag: "lumper")])
        let json = BackupDataCodec.encode(backup).replacingOccurrences(of: "LUMPER", with: "INVOICE")
        XCTAssertNil(try XCTUnwrap(try BackupDataCodec.decode(json).scans).first?.docTag)
        let lowered = BackupDataCodec.encode(backup)
        XCTAssertEqual(try XCTUnwrap(try BackupDataCodec.decode(lowered).scans).first?.docTag, "LUMPER")
    }

    func testPhotoDocTagRoundTripsAndIsOmittedWhenNil() throws {
        let backup = BackupData(photos: [
            BackupPhoto(id: "1", fileName: "a.jpg", docTag: "SCALE"),
            BackupPhoto(id: "2", fileName: "b.jpg"),
        ])
        let json = BackupDataCodec.encode(backup)
        XCTAssertEqual(json.components(separatedBy: "\"docTag\"").count - 1, 1)
        let photos = try XCTUnwrap(try BackupDataCodec.decode(json).photos)
        XCTAssertEqual(photos.map(\.docTag), ["SCALE", nil])
        XCTAssertEqual(photos.map(\.fileName), ["a.jpg", "b.jpg"])
    }

    func testUnknownPhotoTagFromANewerFileReadsAsUntagged() throws {
        let backup = BackupData(photos: [BackupPhoto(id: "1", fileName: "a.jpg", docTag: "receipt")])
        let json = BackupDataCodec.encode(backup)
        XCTAssertEqual(try XCTUnwrap(try BackupDataCodec.decode(json).photos).first?.docTag, "RECEIPT")
        let newer = json.replacingOccurrences(of: "RECEIPT", with: "INVOICE")
        XCTAssertNil(try XCTUnwrap(try BackupDataCodec.decode(newer).photos).first?.docTag)
    }
}

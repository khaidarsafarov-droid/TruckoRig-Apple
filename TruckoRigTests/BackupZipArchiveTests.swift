import XCTest
@testable import TruckoRig

/// GB-138 5.1: Android "backup with media" zips open on iOS, and iOS zips round-trip.
final class BackupZipArchiveTests: XCTestCase {

    /// Written like Java ZipOutputStream: deflated entries with data descriptors (sizes only in
    /// the central directory), backup.json first, then media/photos and media/scans.
    private static let androidStyle: [String] = [
        "UEsDBBQACAAIAAAAIQAAAAAAAAAAAAAAAAALAAAAYmFja3VwLmpzb26rVipOzkjNTQxLLSrOzM9TsjLUUcrLL0lVslJKzEsp",
        "ys9M0S0uqcxJVaqtpoFKAFBLBwjWdDx5LwAAAH4AAABQSwMEFAAIAAgAAAAhAAAAAAAAAAAAAAAAAA8AAABtZWRpYS9waG90",
        "b3MvcDEBAAT/+wABAgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhscHR4fICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9",
        "Pj9AQUJDREVGR0hJSktMTU5PUFFSU1RVVldYWVpbXF1eX2BhYmNkZWZnaGlqa2xtbm9wcXJzdHV2d3h5ent8fX5/gIGCg4SF",
        "hoeIiYqLjI2Oj5CRkpOUlZaXmJmam5ydnp+goaKjpKWmp6ipqqusra6vsLGys7S1tre4ubq7vL2+v8DBwsPExcbHyMnKy8zN",
        "zs/Q0dLT1NXW19jZ2tvc3d7f4OHi4+Tl5ufo6err7O3u7/Dx8vP09fb3+Pn6+/z9/v8AAQIDBAUGBwgJCgsMDQ4PEBESExQV",
        "FhcYGRobHB0eHyAhIiMkJSYnKCkqKywtLi8wMTIzNDU2Nzg5Ojs8PT4/QEFCQ0RFRkdISUpLTE1OT1BRUlNUVVZXWFlaW1xd",
        "Xl9gYWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXp7fH1+f4CBgoOEhYaHiImKi4yNjo+QkZKTlJWWl5iZmpucnZ6foKGio6Sl",
        "pqeoqaqrrK2ur7CxsrO0tba3uLm6u7y9vr/AwcLDxMXGx8jJysvMzc7P0NHS09TV1tfY2drb3N3e3+Dh4uPk5ebn6Onq6+zt",
        "7u/w8fLz9PX29/j5+vv8/f7/AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8gISIjJCUmJygpKissLS4vMDEyMzQ1",
        "Njc4OTo7PD0+P0BBQkNERUZHSElKS0xNTk9QUVJTVFVWV1hZWltcXV5fYGFiY2RlZmdoaWprbG1ub3BxcnN0dXZ3eHl6e3x9",
        "fn+AgYKDhIWGh4iJiouMjY6PkJGSk5SVlpeYmZqbnJ2en6ChoqOkpaanqKmqq6ytrq+wsbKztLW2t7i5uru8vb6/wMHCw8TF",
        "xsfIycrLzM3Oz9DR0tPU1dbX2Nna29zd3t/g4eLj5OXm5+jp6uvs7e7v8PHy8/T19vf4+fr7/P3+/wABAgMEBQYHCAkKCwwN",
        "Dg8QERITFBUWFxgZGhscHR4fICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj9AQUJDREVGR0hJSktMTU5PUFFSU1RV",
        "VldYWVpbXF1eX2BhYmNkZWZnaGlqa2xtbm9wcXJzdHV2d3h5ent8fX5/gIGCg4SFhoeIiYqLjI2Oj5CRkpOUlZaXmJmam5yd",
        "np+goaKjpKWmp6ipqqusra6vsLGys7S1tre4ubq7vL2+v8DBwsPExcbHyMnKy8zNzs/Q0dLT1NXW19jZ2tvc3d7f4OHi4+Tl",
        "5ufo6err7O3u7/Dx8vP09fb3+Pn6+/z9/v9QSwcIJkwLtwUEAAAABAAAUEsDBBQACAAIAAAAIQAAAAAAAAAAAAAAAAAOAAAA",
        "bWVkaWEvc2NhbnMvczEBDQDy/yVQREYtMS40IGZha2VQSwcI+MmTfxIAAAANAAAAUEsBAhQDFAAIAAgAAAAhANZ0PHkvAAAA",
        "fgAAAAsAAAAAAAAAAAAAAIABAAAAAGJhY2t1cC5qc29uUEsBAhQDFAAIAAgAAAAhACZMC7cFBAAAAAQAAA8AAAAAAAAAAAAA",
        "AIABaAAAAG1lZGlhL3Bob3Rvcy9wMVBLAQIUAxQACAAIAAAAIQD4yZN/EgAAAA0AAAAOAAAAAAAAAAAAAACAAaoEAABtZWRp",
        "YS9zY2Fucy9zMVBLBQYAAAAAAwADALIAAAD4BAAAAAA=",
    ]

    private var androidZip: Data {
        Data(base64Encoded: Self.androidStyle.joined()) ?? Data()
    }

    func testReadsAnAndroidStyleArchive() throws {
        let zip = androidZip
        XCTAssertTrue(BackupZipArchive.isZip(zip))
        XCTAssertEqual(
            try BackupZipArchive.entryNames(in: zip),
            ["backup.json", "media/photos/p1", "media/scans/s1"]
        )
        let json = try XCTUnwrap(BackupZipArchive.entry(named: BackupZipArchive.jsonEntry, in: zip))
        let expectedJSON = String(repeating: "{\"schemaVersion\":1,\"note\":\"android-style\"}", count: 3)
        XCTAssertEqual(String(decoding: json, as: UTF8.self), expectedJSON)
        let photo = try XCTUnwrap(BackupZipArchive.entry(named: "media/photos/p1", in: zip))
        XCTAssertEqual(photo, Data((0..<1024).map { UInt8($0 % 256) }))
        let scan = try XCTUnwrap(BackupZipArchive.entry(named: "media/scans/s1", in: zip))
        XCTAssertEqual(String(decoding: scan, as: UTF8.self), "%PDF-1.4 fake")
    }

    func testWriterRoundTrips() throws {
        let entries = [
            BackupZipArchive.Entry(name: "backup.json", data: Data("{\"a\":1}".utf8)),
            BackupZipArchive.Entry(name: "media/photos/photo-1", data: Data((0..<5000).map { UInt8($0 % 251) })),
            BackupZipArchive.Entry(name: "media/scans/scan-1", data: Data()),
        ]
        let zip = BackupZipArchive.write(entries)
        XCTAssertTrue(BackupZipArchive.isZip(zip))
        XCTAssertEqual(try BackupZipArchive.entries(in: zip), entries)
    }

    func testJSONEntryOverTheCapIsRejected() {
        let zip = BackupZipArchive.write([.init(name: "backup.json", data: Data(repeating: 0x20, count: 64))])
        XCTAssertThrowsError(try BackupZipArchive.entry(named: "backup.json", in: zip, maxBytes: 10)) { error in
            XCTAssertEqual(error as? BackupZipArchive.Failure, .tooLarge)
        }
    }

    func testCorruptedBytesAreRejected() {
        var zip = BackupZipArchive.write([.init(name: "backup.json", data: Data("{}".utf8))])
        zip[zip.startIndex + 30 + "backup.json".utf8.count] ^= 0xFF
        XCTAssertThrowsError(try BackupZipArchive.entry(named: "backup.json", in: zip))
        XCTAssertThrowsError(try BackupZipArchive.entryNames(in: Data("plain json".utf8)))
    }

    func testCRC32MatchesTheStandardCheckValue() {
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF4_3926)
    }
}

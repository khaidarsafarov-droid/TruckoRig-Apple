import XCTest
@testable import TruckoRigDomain

final class SecurityRulesTests: XCTestCase {
    func testShareFileRulesAcceptKnownTypesAndRefuseMismatches() {
        let pdf = Data("%PDF-1.7\n".utf8)
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        XCTAssertEqual(ShareFileRules.storedExtension(pathExtension: "pdf", header: pdf), "pdf")
        XCTAssertEqual(ShareFileRules.storedExtension(pathExtension: "jpeg", header: jpeg), "jpg")
        XCTAssertEqual(ShareFileRules.storedExtension(pathExtension: "PNG", header: png), "png")
        XCTAssertEqual(ShareFileRules.storedExtension(pathExtension: "", header: pdf), "pdf")
        XCTAssertNil(ShareFileRules.storedExtension(pathExtension: "pdf", header: jpeg))
        XCTAssertNil(ShareFileRules.storedExtension(pathExtension: "exe", header: pdf))
        XCTAssertEqual(ShareFileRules.storedExtension(pathExtension: "txt", header: Data("hello".utf8)), "txt")
        let xlsx = Data([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00])
        let xls = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1])
        XCTAssertEqual(ShareFileRules.storedExtension(pathExtension: "xlsx", header: xlsx), "xlsx")
        XCTAssertEqual(ShareFileRules.storedExtension(pathExtension: "xls", header: xls), "xls")
        XCTAssertEqual(ShareFileRules.storedExtension(pathExtension: "csv", header: Data("a,b\n".utf8)), "csv")
        XCTAssertEqual(ShareFileRules.storedExtension(pathExtension: "", header: xlsx), "xlsx")
        XCTAssertNil(ShareFileRules.storedExtension(pathExtension: "xlsx", header: pdf))
        XCTAssertNil(ShareFileRules.storedExtension(pathExtension: "csv", header: pdf))
        XCTAssertEqual(ShareFileRules.maxBytes, 20 * 1024 * 1024)
        XCTAssertEqual(ShareFileRules.maxPages, 30)
    }

    func testMediaPathsStayInsideTheRoot() throws {
        let root = URL(fileURLWithPath: "/tmp/truckorig-media", isDirectory: true)
        XCTAssertEqual(MediaPathRules.fileName("a.jpg"), "a.jpg")
        XCTAssertEqual(MediaPathRules.fileName("a..b.jpg"), "a..b.jpg")
        XCTAssertNil(MediaPathRules.fileName(".."))
        XCTAssertNil(MediaPathRules.fileName("../a.jpg"))
        XCTAssertNil(MediaPathRules.fileName("photos/a.jpg"))
        XCTAssertNil(MediaPathRules.fileName("/tmp/a.jpg"))
        let nested = try XCTUnwrap(MediaPathRules.url(relative: "photos/a.jpg", under: root))
        XCTAssertTrue(nested.path.hasPrefix(root.path))
        XCTAssertNil(MediaPathRules.url(relative: "../secret", under: root))
        XCTAssertNil(MediaPathRules.url(relative: "/etc/passwd", under: root))
        XCTAssertNil(MediaPathRules.url(relative: "photos/../../secret", under: root))
        XCTAssertNotNil(MediaPathRules.url(relative: "photos/a..b.jpg", under: root))
    }

    func testInboxSweepRemovesStaleRowsAndOrphanFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = ShareImportInbox(root: root.appendingPathComponent("inbox", isDirectory: true))
        let source = root.appendingPathComponent("page.pdf")
        try Data("%PDF-1.4".utf8).write(to: source)
        let fields = ShareLoadFields(
            tripId: "NW-1",
            broker: "Northwind",
            origin: "Dallas, TX",
            destination: "Atlanta, GA",
            pickupDate: nil,
            deliveryDate: nil,
            rate: 1000,
            miles: 100,
            missing: [],
            score: 80
        )
        var record = ShareImportRecord(sourceText: "demo", originalFileName: "page.pdf", load: fields)
        record.createdAt = Date().addingTimeInterval(-(ShareFileRules.staleInterval + 60))
        let stored = try inbox.enqueue(record, file: source)
        let files = inbox.root.appendingPathComponent("files", isDirectory: true)
        let orphan = files.appendingPathComponent("orphan.bin")
        try Data("leftover".utf8).write(to: orphan)
        inbox.sweep()
        XCTAssertTrue(try inbox.pending().isEmpty)
        XCTAssertNil(inbox.fileURL(for: stored))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
    }

    func testSweepKeepsTheRowWhenOpenThrows() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            ShareInboxCodec.open = nil
            try? FileManager.default.removeItem(at: root)
        }
        let inbox = ShareImportInbox(root: root.appendingPathComponent("inbox", isDirectory: true))
        let source = root.appendingPathComponent("page.pdf")
        try Data("%PDF-1.4".utf8).write(to: source)
        let fields = ShareLoadFields(
            tripId: "NW-9",
            broker: "Northwind",
            origin: "Dallas, TX",
            destination: "Atlanta, GA",
            pickupDate: nil,
            deliveryDate: nil,
            rate: 1000,
            miles: 100,
            missing: [],
            score: 80
        )
        let record = ShareImportRecord(sourceText: "demo", originalFileName: "page.pdf", load: fields)
        let stored = try inbox.enqueue(record, file: source)
        let files = inbox.root.appendingPathComponent("files", isDirectory: true)
        let orphan = files.appendingPathComponent("orphan.bin")
        try Data("leftover".utf8).write(to: orphan)
        ShareInboxCodec.open = { _ in throw ShareInboxOpenError.keyUnavailable }
        inbox.sweep()
        let recordURL = inbox.root
            .appendingPathComponent("records", isDirectory: true)
            .appendingPathComponent("\(stored.id.uuidString).json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: recordURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: orphan.path))
    }
}

extension SecurityRulesTests {
    func testLongPDFKeepsItsLastPage() {
        XCTAssertEqual(ShareFileRules.pageIndices(total: 0), [])
        XCTAssertEqual(ShareFileRules.pageIndices(total: 12), Array(0..<12))
        XCTAssertEqual(ShareFileRules.pageIndices(total: 30), Array(0..<30))
        XCTAssertEqual(ShareFileRules.pageIndices(total: 31), Array(0..<29) + [30])
        XCTAssertEqual(ShareFileRules.pageIndices(total: 80), Array(0..<29) + [79])
    }

    func testJoinKeepsTheLastPageWithinTheTextLimit() {
        let head = [String(repeating: "a", count: 90)]
        let joined = ShareFileRules.joinWithinLimit(head: head, tail: "TOTAL $3,200", limit: 50)
        XCTAssertEqual(joined.count, 50)
        XCTAssertTrue(joined.hasSuffix("\n\nTOTAL $3,200"))
        XCTAssertEqual(ShareFileRules.joinWithinLimit(head: ["x", "y"], tail: nil, limit: 50), "x\n\ny")
    }
}

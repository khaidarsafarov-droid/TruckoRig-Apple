import Compression
import XCTest
@testable import TruckoRig

/// Carbon review: deflated .docx/.xlsx parts are raw DEFLATE, which COMPRESSION_ZLIB reads as is.
final class LoadDocumentTextTests: XCTestCase {

    func testInflateReadsRawDeflate() throws {
        let text = Data(String(repeating: "Rate confirmation 1250.00 USD ", count: 40).utf8)
        let deflated = try XCTUnwrap(Self.deflate(text))
        XCTAssertEqual(ZipArchive.inflate(deflated), text)
    }

    func testDeflatedWordDocumentGivesItsText() throws {
        let xml = "<w:document><w:body><w:p><w:r><w:t>Pickup Allentown PA</w:t></w:r></w:p></w:body></w:document>"
        let deflated = try XCTUnwrap(Self.deflate(Data(xml.utf8)))
        let zip = Self.zip(name: "word/document.xml", method: 8, payload: deflated)
        let entries = try ZipArchive.entries(in: zip)
        let document = try XCTUnwrap(entries.first { $0.name == "word/document.xml" })
        XCTAssertEqual(document.text, xml)
    }

    private static func deflate(_ data: Data) -> Data? {
        let capacity = data.count + 1024
        var output = Data(count: capacity)
        let written = output.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
            data.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
                guard let dstBase = dst.bindMemory(to: UInt8.self).baseAddress,
                      let srcBase = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(dstBase, capacity, srcBase, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return output.prefix(written)
    }

    /// One-entry zip: local header, payload, central directory, end record. CRC is not checked here.
    private static func zip(name: String, method: UInt16, payload: Data) -> Data {
        let nameBytes = Data(name.utf8)
        var data = Data()
        data.append(le32(0x04034b50))
        data.append(le16(20))
        data.append(le16(0))
        data.append(le16(method))
        data.append(le32(0))
        data.append(le32(0))
        data.append(le32(UInt32(payload.count)))
        data.append(le32(0))
        data.append(le16(UInt16(nameBytes.count)))
        data.append(le16(0))
        data.append(nameBytes)
        data.append(payload)
        let central = UInt32(data.count)
        data.append(le32(0x02014b50))
        data.append(le16(20))
        data.append(le16(20))
        data.append(le16(0))
        data.append(le16(method))
        data.append(le32(0))
        data.append(le32(0))
        data.append(le32(UInt32(payload.count)))
        data.append(le32(0))
        data.append(le16(UInt16(nameBytes.count)))
        data.append(le16(0))
        data.append(le16(0))
        data.append(le16(0))
        data.append(le16(0))
        data.append(le32(0))
        data.append(le32(0))
        data.append(nameBytes)
        let size = UInt32(data.count) - central
        data.append(le32(0x06054b50))
        data.append(le16(0))
        data.append(le16(0))
        data.append(le16(1))
        data.append(le16(1))
        data.append(le32(size))
        data.append(le32(central))
        data.append(le16(0))
        return data
    }

    private static func le16(_ value: UInt16) -> Data {
        Data([UInt8(value & 0xff), UInt8(value >> 8)])
    }

    private static func le32(_ value: UInt32) -> Data {
        le16(UInt16(value & 0xffff)) + le16(UInt16(value >> 16))
    }
}

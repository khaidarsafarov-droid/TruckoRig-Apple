import Compression
import Foundation

/// Android "backup with media" archive (BackupArchive.kt): backup.json first, then
/// media/photos/<id> and media/scans/<id> with the original bytes (GB-138 5.1).
///
/// A minimal ZIP reader and writer with no third-party code. Reading walks the central directory,
/// so entries written with data descriptors (Java ZipOutputStream) work; methods 0 (stored) and
/// 8 (deflate) are supported. Writing uses stored entries with CRC-32, which every unzip reads.
enum BackupZipArchive {
    static let jsonEntry = "backup.json"
    static let photoPrefix = "media/photos/"
    static let scanPrefix = "media/scans/"

    enum Failure: Error, Equatable {
        case notZip
        case corrupted
        case unsupported
        case tooLarge
    }

    struct Entry: Equatable {
        var name: String
        var data: Data
    }

    /// Zip local-file signature PK\u{3}\u{4}.
    static func isZip(_ data: Data) -> Bool {
        data.count >= 4 && data.prefix(4).elementsEqual([0x50, 0x4B, 0x03, 0x04])
    }

    /// Names of the files in the archive, in central-directory order.
    static func entryNames(in data: Data) throws -> [String] {
        try directory(of: data).map(\.name)
    }

    /// The bytes of one entry, or nil when the archive has no such file.
    static func entry(named name: String, in data: Data, maxBytes: Int = .max) throws -> Data? {
        guard let record = try directory(of: data).first(where: { $0.name == name }) else { return nil }
        return try extract(record, from: data, maxBytes: maxBytes)
    }

    /// Calls body for each wanted entry, parsing the directory once and holding one file at a time.
    static func forEach(
        in data: Data,
        named names: Set<String>,
        maxEntryBytes: Int = .max,
        _ body: (String, Data) throws -> Void
    ) throws {
        for record in try directory(of: data) where names.contains(record.name) {
            try body(record.name, try extract(record, from: data, maxBytes: maxEntryBytes))
        }
    }

    /// Every file entry (folders skipped).
    static func entries(in data: Data, maxEntryBytes: Int = .max) throws -> [Entry] {
        try directory(of: data).filter { !$0.name.hasSuffix("/") }.map {
            Entry(name: $0.name, data: try extract($0, from: data, maxBytes: maxEntryBytes))
        }
    }

    /// A stored (uncompressed) archive. JPEG and PDF are already compressed, as on Android.
    static func write(_ entries: [Entry]) -> Data {
        var out = Data()
        var central = Data()
        for entry in entries {
            let name = Data(entry.name.utf8)
            let crc = CRC32.checksum(entry.data)
            let offset = UInt32(out.count)
            out.appendLE(UInt32(0x0403_4B50))
            out.appendLE(UInt16(20))
            out.appendLE(UInt16(0x0800)) // UTF-8 names
            out.appendLE(UInt16(0)) // stored
            out.appendLE(UInt16(0)) // time
            out.appendLE(UInt16(0x21)) // 1980-01-01
            out.appendLE(crc)
            out.appendLE(UInt32(entry.data.count))
            out.appendLE(UInt32(entry.data.count))
            out.appendLE(UInt16(name.count))
            out.appendLE(UInt16(0))
            out.append(name)
            out.append(entry.data)

            central.appendLE(UInt32(0x0201_4B50))
            central.appendLE(UInt16(20))
            central.appendLE(UInt16(20))
            central.appendLE(UInt16(0x0800))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0x21))
            central.appendLE(crc)
            central.appendLE(UInt32(entry.data.count))
            central.appendLE(UInt32(entry.data.count))
            central.appendLE(UInt16(name.count))
            central.appendLE(UInt16(0)) // extra
            central.appendLE(UInt16(0)) // comment
            central.appendLE(UInt16(0)) // disk
            central.appendLE(UInt16(0)) // internal attributes
            central.appendLE(UInt32(0)) // external attributes
            central.appendLE(offset)
            central.append(name)
        }
        let centralOffset = UInt32(out.count)
        out.append(central)
        out.appendLE(UInt32(0x0605_4B50))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(entries.count))
        out.appendLE(UInt16(entries.count))
        out.appendLE(UInt32(central.count))
        out.appendLE(centralOffset)
        out.appendLE(UInt16(0))
        return out
    }

    // MARK: - Reading

    private struct Record {
        var name: String
        var method: UInt16
        var crc: UInt32
        var compressedSize: Int
        var size: Int
        var localOffset: Int
    }

    private static func directory(of data: Data) throws -> [Record] {
        guard isZip(data) else { throw Failure.notZip }
        guard let end = endOfCentralDirectory(in: data) else { throw Failure.corrupted }
        let count = Int(data.le16(at: end + 10))
        var cursor = Int(data.le32(at: end + 16))
        var records: [Record] = []
        records.reserveCapacity(count)
        for _ in 0..<count {
            guard cursor + 46 <= data.count, data.le32(at: cursor) == 0x0201_4B50 else { throw Failure.corrupted }
            let nameLength = Int(data.le16(at: cursor + 28))
            let extraLength = Int(data.le16(at: cursor + 30))
            let commentLength = Int(data.le16(at: cursor + 32))
            let nameStart = cursor + 46
            guard nameStart + nameLength <= data.count else { throw Failure.corrupted }
            let nameData = data.subdata(in: (data.startIndex + nameStart)..<(data.startIndex + nameStart + nameLength))
            let name = String(decoding: nameData, as: UTF8.self)
            records.append(Record(
                name: name,
                method: data.le16(at: cursor + 10),
                crc: data.le32(at: cursor + 16),
                compressedSize: Int(data.le32(at: cursor + 20)),
                size: Int(data.le32(at: cursor + 24)),
                localOffset: Int(data.le32(at: cursor + 42))
            ))
            cursor = nameStart + nameLength + extraLength + commentLength
        }
        return records
    }

    private static func endOfCentralDirectory(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        let lowest = max(0, data.count - 22 - 65_535)
        var index = data.count - 22
        while index >= lowest {
            if data.le32(at: index) == 0x0605_4B50 { return index }
            index -= 1
        }
        return nil
    }

    private static func extract(_ record: Record, from data: Data, maxBytes: Int) throws -> Data {
        if record.size > maxBytes { throw Failure.tooLarge }
        let local = record.localOffset
        guard local + 30 <= data.count, data.le32(at: local) == 0x0403_4B50 else { throw Failure.corrupted }
        let start = local + 30 + Int(data.le16(at: local + 26)) + Int(data.le16(at: local + 28))
        guard start + record.compressedSize <= data.count else { throw Failure.corrupted }
        let raw = data.subdata(in: (data.startIndex + start)..<(data.startIndex + start + record.compressedSize))
        let output: Data
        switch record.method {
        case 0:
            output = raw
        case 8:
            output = try inflate(raw, size: record.size)
        default:
            throw Failure.unsupported
        }
        guard output.count == record.size, CRC32.checksum(output) == record.crc else { throw Failure.corrupted }
        return output
    }

    /// Raw DEFLATE (RFC 1951), which is what COMPRESSION_ZLIB decodes.
    private static func inflate(_ raw: Data, size: Int) throws -> Data {
        if size == 0 { return Data() }
        var output = Data(count: size)
        let written = output.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
            raw.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
                guard let dstBase = dst.bindMemory(to: UInt8.self).baseAddress,
                      let srcBase = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dstBase, size, srcBase, raw.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw Failure.corrupted }
        return output
    }
}

/// CRC-32 (IEEE 802.3), as zip stores it.
enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) != 0 ? (0xEDB8_8320 ^ (value >> 1)) : (value >> 1)
        }
        return value
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            for byte in buffer {
                crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

private extension Data {
    func le16(at offset: Int) -> UInt16 {
        let base = startIndex + offset
        return UInt16(self[base]) | (UInt16(self[base + 1]) << 8)
    }

    func le32(at offset: Int) -> UInt32 {
        let base = startIndex + offset
        return UInt32(self[base]) | (UInt32(self[base + 1]) << 8)
            | (UInt32(self[base + 2]) << 16) | (UInt32(self[base + 3]) << 24)
    }

    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func appendLE(_ value: UInt32) {
        for shift in stride(from: 0, to: 32, by: 8) {
            append(UInt8((value >> UInt32(shift)) & 0xFF))
        }
    }
}

import Foundation
import Compression

/// Read-only ZIP access for print containers: central directory, stored/deflate entries, CRC-checked.
/// ZIP64, encryption, and multi-disk archives are rejected rather than guessed at.
public struct ZipArchive: Sendable {
    public struct Entry: Sendable {
        public let name: String
        let method: UInt16
        let crc: UInt32
        public let compressedSize: Int
        public let uncompressedSize: Int
        let localHeaderOffset: Int
    }
    private let data: Data
    public let entries: [String: Entry]
    public var names: [String] { entries.keys.sorted() }

    public init(url: URL) throws { try self.init(data: Data(contentsOf: url, options: .alwaysMapped)) }

    public init(data: Data) throws {
        self.data = data
        func fail(_ reason: String) -> ModelError { .invalid("Not a readable print file: \(reason).") }
        guard data.count >= 22 else { throw fail("too short") }
        let searchStart = max(0, data.count - 65_557)
        guard let end = stride(from: data.count - 22, through: searchStart, by: -1).first(where: { data.u32($0) == 0x0605_4b50 }) else {
            throw fail("no ZIP directory")
        }
        let count = Int(data.u16(end + 10)), size = Int(data.u32(end + 12)), start = Int(data.u32(end + 16))
        guard data.u16(end + 4) == 0, count != 0xffff, start != 0xffff_ffff else { throw fail("ZIP64 or multi-disk archive") }
        guard start + size <= end else { throw fail("corrupt directory") }
        var entries: [String: Entry] = [:], offset = start
        for _ in 0..<count {
            guard offset + 46 <= end, data.u32(offset) == 0x0201_4b50 else { throw fail("corrupt directory entry") }
            let flags = data.u16(offset + 8), method = data.u16(offset + 10)
            let compressed = Int(data.u32(offset + 20)), uncompressed = Int(data.u32(offset + 24))
            let nameLength = Int(data.u16(offset + 28)), extra = Int(data.u16(offset + 30)), comment = Int(data.u16(offset + 32))
            let local = Int(data.u32(offset + 42))
            guard flags & 0x1 == 0 else { throw fail("encrypted entry") }
            guard compressed != 0xffff_ffff, uncompressed != 0xffff_ffff, local != 0xffff_ffff else { throw fail("ZIP64 entry") }
            guard offset + 46 + nameLength <= end else { throw fail("corrupt entry name") }
            let name = String(decoding: data[(data.startIndex + offset + 46)..<(data.startIndex + offset + 46 + nameLength)], as: UTF8.self)
            guard entries[name] == nil else { throw fail("duplicate entry \(name)") }
            entries[name] = Entry(name: name, method: method, crc: data.u32(offset + 16), compressedSize: compressed,
                                  uncompressedSize: uncompressed, localHeaderOffset: local)
            offset += 46 + nameLength + extra + comment
        }
        self.entries = entries
    }

    /// Returns the entry's bytes after verifying size and CRC-32. `limit` bounds memory per entry.
    public func read(_ name: String, limit: Int = 256 << 20) throws -> Data {
        guard let entry = entries[name] else { throw ModelError.invalid("The print file is missing \(name).") }
        guard entry.uncompressedSize <= limit else { throw ModelError.invalid("\(name) exceeds the \(limit >> 20) MB limit.") }
        let local = entry.localHeaderOffset
        guard local + 30 <= data.count, data.u32(local) == 0x0403_4b50 else { throw ModelError.invalid("\(name) has a corrupt header.") }
        let start = local + 30 + Int(data.u16(local + 26)) + Int(data.u16(local + 28))
        guard start + entry.compressedSize <= data.count else { throw ModelError.invalid("\(name) is truncated.") }
        let compressed = data[(data.startIndex + start)..<(data.startIndex + start + entry.compressedSize)]
        let output: Data
        switch entry.method {
        case 0: output = Data(compressed)
        case 8: output = try Self.inflate(compressed, size: entry.uncompressedSize, name: name)
        default: throw ModelError.invalid("\(name) uses unsupported compression \(entry.method).")
        }
        guard output.count == entry.uncompressedSize, CRC32.checksum(output) == entry.crc else {
            throw ModelError.invalid("\(name) failed its integrity check.")
        }
        return output
    }

    static func inflate(_ input: Data, size: Int, name: String) throws -> Data {
        guard size > 0 else { return Data() }
        var output = Data(count: size)
        let written = output.withUnsafeMutableBytes { out in
            input.withUnsafeBytes { inp in
                // COMPRESSION_ZLIB is raw DEFLATE (RFC 1951), which is what ZIP method 8 stores.
                compression_decode_buffer(out.bindMemory(to: UInt8.self).baseAddress!, size,
                                          inp.bindMemory(to: UInt8.self).baseAddress!, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw ModelError.invalid("\(name) could not be decompressed.") }
        return output
    }
}

enum CRC32 {
    static let table: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }
    static func checksum(_ data: Data) -> UInt32 {
        ~data.withUnsafeBytes { bytes in bytes.reduce(UInt32.max) { table[Int(($0 ^ UInt32($1)) & 0xff)] ^ ($0 >> 8) } }
    }
}

extension Data {
    func u16(_ offset: Int) -> UInt16 { UInt16(self[startIndex + offset]) | UInt16(self[startIndex + offset + 1]) << 8 }
    func u32(_ offset: Int) -> UInt32 { UInt32(u16(offset)) | UInt32(u16(offset + 2)) << 16 }
}

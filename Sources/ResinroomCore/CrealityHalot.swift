import Foundation
import CommonCrypto

/// Creality HALOT network printing: JSON text frames over a plain WebSocket on port 18188, file data in binary frames.
/// From the MIT-licensed ResinDeck (docs/PROTOCOL.md, tested on a HALOT-R6) and HalotMageProSharp. Every command but
/// `VERSION_CHECK` and the upload ones carries a token made from the network password shown on the printer's screen.
/// The printer never says which model it is, so its model is chosen when it's added.
public enum CrealityHalot {
    public static let port = 18188
    /// Uploads go in 1 MiB parts, each answered before the next.
    public static let uploadChunk = 1 << 20

    /// The token for a 1–8 character ASCII password: PKCS#7-padded, single DES-CBC with key "a85e9d68" and a zero IV,
    /// first 8 bytes, base64. HalotMageProSharp adds a fixed 8 bytes for passwords over 4 characters
    /// (`extended`); HALOT BOX 4.7 was seen sending only the 8. A wrong token is answered `TOKEN_ERROR`, so both are tried.
    public static func token(password: String, extended: Bool) throws -> String {
        guard (1...8).contains(password.count), password.allSatisfy(\.isASCII) else {
            throw ModelError.invalid("The printer’s password is 1 to 8 letters or digits, as shown on its screen.")
        }
        var input = Array(password.utf8)
        let pad = 8 - input.count % 8
        input += Array(repeating: UInt8(pad), count: pad)
        let key = Array("a85e9d68".utf8), iv = [UInt8](repeating: 0, count: 8)
        var output = [UInt8](repeating: 0, count: input.count + 8), moved = 0
        let status = CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmDES), 0, key, key.count, iv,
                             input, input.count, &output, output.count, &moved)
        guard status == kCCSuccess, moved >= 8 else { throw ModelError.invalid("Couldn’t make the printer’s token.") }
        var token = Array(output[0..<8])
        if extended && password.count > 4 { token += [0xAC, 0x47, 0xB0, 0x02, 0x88, 0x15, 0x6E, 0x5C] }
        return Data(token).base64EncodedString()
    }

    public enum Command: String, Sendable {
        case version = "VERSION_CHECK", status = "GET_PRINT_STATUS", start = "START_PRINT", pause = "PRINT_PAUSE"
        case stop = "PRINT_STOP", startFile = "START_FILE", startData = "START_DATA", checkData = "CHECK_DATA", cancelFile = "CANCEL_FILE"
    }

    /// A command frame. Every value is a string.
    public static func request(_ command: Command, token: String? = nil, fields: [String: String] = [:]) -> String {
        var object = fields
        object["cmd"] = command.rawValue
        if let token { object["token"] = token }
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// The upload's key: the file's last 4 bytes (a `.cxdlp` file's CRC) as a signed little-endian number in
    /// lowercase hex, with a minus sign when negative.
    public static func uploadKey(_ file: Data) -> String {
        let tail = [UInt8](file.suffix(4)) + [UInt8](repeating: 0, count: max(0, 4 - file.count))
        let value = Int32(bitPattern: UInt32(tail[0]) | UInt32(tail[1]) << 8 | UInt32(tail[2]) << 16 | UInt32(tail[3]) << 24)
        return value < 0 ? "-" + String(-Int64(value), radix: 16) : String(value, radix: 16)
    }

    public static func startFile(_ fileName: String, file: Data) -> String {
        request(.startFile, fields: ["filename": fileName, "key": uploadKey(file), "offset": "0", "size": String(file.count)])
    }
    public static func cancelFile(_ fileName: String, file: Data) -> String {
        request(.cancelFile, fields: ["filename": fileName, "key": uploadKey(file)])
    }

    /// One upload part as the printer wants it: as is, or (when `START_FILE` answered `compress`) as Qt's qCompress,
    /// the part's length big-endian then a zlib stream of it.
    public static func uploadPart(_ part: Data, compress: Bool) -> Data {
        guard compress else { return part }
        var out = Data(capacity: part.count / 2 + 16)
        out.be32(UInt32(part.count))
        out.append(contentsOf: [0x78, 0x9C])
        out.append(ZipWriter.deflate(part) ?? storedDeflate(part))
        out.be32(adler32(part))
        return out
    }

    /// DEFLATE stored blocks, for data that didn't compress.
    static func storedDeflate(_ data: Data) -> Data {
        var out = Data(), start = data.startIndex
        repeat {
            let n = min(65_535, data.endIndex - start), last = start + n == data.endIndex
            out.append(last ? 1 : 0); out.le16(UInt16(n)); out.le16(~UInt16(n))
            out.append(data[start..<(start + n)]); start += n
        } while start < data.endIndex
        return out
    }

    static func adler32(_ data: Data) -> UInt32 {
        var a: UInt32 = 1, b: UInt32 = 0
        data.withUnsafeBytes { raw in
            var bytes = raw.bindMemory(to: UInt8.self)[...]
            while !bytes.isEmpty {
                let block = bytes.prefix(5552)
                for byte in block { a &+= UInt32(byte); b &+= a }
                a %= 65_521; b %= 65_521
                bytes = bytes.dropFirst(block.count)
            }
        }
        return b << 16 | a
    }

    /// A file name the printer keeps as given: letters, digits, spaces, dashes, underscores and dots.
    public static func printFileName(_ name: String, extension ext: String) -> String {
        let kept = String(name.map { $0.isASCII && ($0.isLetter || $0.isNumber || " -_.".contains($0)) ? $0 : "_" })
            .trimmingCharacters(in: .whitespaces)
        return String((kept.isEmpty ? "Resinroom" : kept).prefix(80)) + "." + ext
    }

    /// A frame from the printer.
    public struct Message: Sendable {
        public var command: String?
        /// `VERSION_CHECK`'s answer, which has no `cmd`.
        public var version: String?
        public var fields: [String: String]
        public var tokenRejected: Bool { fields["printStatus"] == "TOKEN_ERROR" }
        public var errorCode: Int { fields["errorcode"].flatMap { Int($0) } ?? 0 }
        public subscript(_ key: String) -> String? { fields[key] }

        /// `GET_PRINT_STATUS` as Resinroom's print fields (times in minutes, as the other printers report them).
        public var printFields: [String: String] {
            var out: [String: String] = [:]
            if let code = fields["printStatus"] { out["state"] = CrealityHalot.states[code] ?? "idle" }
            if let name = fields["filename"], !name.isEmpty { out["filename"] = name }
            if let layer = fields["curSliceLayer"].flatMap(Int.init) { out["curr_layer"] = String(layer) }
            if let total = fields["sliceLayerCount"].flatMap(Int.init), total > 0 { out["total_layers"] = String(total) }
            if let remaining = fields["printRemainTime"].flatMap(Double.init) { out["remain_time"] = String(remaining / 60) }
            return out
        }
    }

    /// `printStatus` values (ResinDeck, from HALOT BOX) as Resinroom's job states. "STOPING" is the firmware's spelling.
    static let states = ["PRINT_GENERAL": "idle", "PRINT_PROCESSING": "printing", "PRINT_PROGRESS": "printing",
                         "PRINT_PRINTING": "printing", "PRINT_PAUSING": "printing", "PRINT_PAUSE": "paused",
                         "PRINT_STOPING": "printing", "PRINT_STOPPING": "printing", "PRINT_STOP": "stopped",
                         "PRINT_COMPLETING": "printing", "PRINT_COMPLETE": "finished", "PRINT_END": "finished",
                         "PRINT_FAIL": "stopped"]

    public static func message(_ text: String) -> Message? {
        guard let root = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return nil }
        var fields: [String: String] = [:]
        for (key, value) in root {
            switch value {
            case let s as String: fields[key] = s
            case let n as NSNumber: fields[key] = CFGetTypeID(n) == CFBooleanGetTypeID() ? (n.boolValue ? "true" : "false") : n.stringValue
            default: break
            }
        }
        return Message(command: fields["cmd"], version: fields["version"], fields: fields)
    }
}

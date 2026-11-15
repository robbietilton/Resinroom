import Foundation

/// A ChiTu mainboard's network sending, as CHITUBOX's "Network Sending" uses it (Phrozen Sonic Mega 8K and Mighty 8K):
/// G-code text in UDP datagrams to port 3000, each answered in text. No password. From the community notes at
/// improwis.com/projects/sw_PhotonControl; untested on these printers.
///
/// Upload: `M28 name`, then the file in parts, each part followed by a 6-byte tail (its offset little-endian, the XOR
/// of the part and offset bytes, and 0x83) and answered "ok", then `M29`. Start with `M6030 'name'`; `M25` pauses,
/// `M24` resumes, `M33 I5` stops. `M4000` reports the job; `M99999` sent to the broadcast address finds printers.
public enum ChituNetwork {
    public static let port: UInt16 = 3000
    /// File data per datagram, as the original tools send it.
    public static let chunk = 1280

    public static let discover = "M99999", status = "M4000", selectedFile = "M4006", version = "M4002"
    public static let closeFile = "M22", endUpload = "M29", pause = "M25", resume = "M24", stop = "M33 I5"
    public static func beginUpload(_ name: String) -> String { "M28 \(name)" }
    public static func start(_ name: String) -> String { "M6030 '\(name)'" }

    /// One part of an upload, with its tail.
    public static func part(_ data: Data, offset: Int) -> Data {
        var out = Data(data)
        out.le32(UInt32(offset))
        out.append(out.reduce(0, ^))
        out.append(0x83)
        return out
    }

    /// A file name the printer keeps: letters, digits, dashes, underscores and dots, no spaces (`M28` ends the name
    /// at a space), at most 60 characters before the extension.
    public static func printFileName(_ name: String, extension ext: String) -> String {
        let kept = String(name.map { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) ? $0 : "_" })
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return String((kept.isEmpty ? "Resinroom" : kept).prefix(60)) + "." + ext
    }

    /// `M4000`'s answer, like "ok B:186/0 ... Z:0.150 F:256/256 D:254395/15020812/0 T:267": D is how far through the file
    /// the print is, its size and (it seems) 1 while paused; T the seconds printing so far.
    public static func printFields(_ reply: String) -> [String: String]? {
        guard reply.contains("D:") else { return nil }
        var values: [String: String] = [:]
        for word in reply.split(whereSeparator: \.isWhitespace) {
            let parts = word.split(separator: ":", maxSplits: 1)
            if parts.count == 2 { values[String(parts[0])] = String(parts[1]) }
        }
        let d = (values["D"] ?? "").split(separator: "/").compactMap { Int($0) }
        guard d.count >= 2 else { return nil }
        let (done, total) = (d[0], d[1]), paused = d.count > 2 && d[2] == 1
        guard total > 0, done < total else { return ["state": "idle"] }
        var fields = ["state": paused ? "paused" : "printing", "progress": String(Double(done) / Double(total) * 100)]
        if let seconds = values["T"].flatMap(Double.init) { fields["print_time"] = String(seconds / 60) }
        return fields
    }

    /// `M4006`'s answer, "ok 'name.ctb'": the file the printer has selected.
    public static func selectedName(_ reply: String) -> String? {
        guard reply.hasPrefix("ok '"), let end = reply.lastIndex(of: "'"), end > reply.index(reply.startIndex, offsetBy: 3) else { return nil }
        let name = reply[reply.index(reply.startIndex, offsetBy: 4)..<end]
        return name.isEmpty ? nil : String(name.drop { $0 == ":" || $0 == "/" })
    }

    /// `M99999`'s answer: "ok MAC:… IP:… VER:… ID:… NAME:…".
    public struct Found: Sendable, Equatable {
        public let host: String, name: String
        public init(host: String, name: String) { self.host = host; self.name = name }
    }
    public static func discovered(_ reply: String) -> Found? {
        guard reply.hasPrefix("ok"), reply.contains("MAC:") else { return nil }
        var values: [String: String] = [:]
        for word in reply.split(whereSeparator: \.isWhitespace) {
            let parts = word.split(separator: ":", maxSplits: 1)
            if parts.count == 2 { values[String(parts[0])] = String(parts[1]) }
        }
        guard let ip = values["IP"] else { return nil }
        return Found(host: ip, name: values["NAME"] ?? "")
    }
}

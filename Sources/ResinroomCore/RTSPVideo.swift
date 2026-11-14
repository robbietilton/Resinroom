import Foundation

/// The little of RTSP a printer camera needs: DESCRIBE, SETUP, PLAY, keep-alive and TEARDOWN, with video over RTP/UDP.
/// The Saturn 4 Ultra's camera (rtsp://printer:554/video) refuses RTP over TCP and streams H.264 to the UDP port the
/// client names, once the client has sent a packet to the camera's port first. Sockets live in the app.
public enum RTSP {
    public struct Response: Sendable, Equatable {
        public let status: Int
        public let headers: [String: String]
        public let body: Data
        public func header(_ name: String) -> String? { headers[name.lowercased()] }
        /// "Session: 1234;timeout=60" → "1234".
        public var session: String? { header("session")?.split(separator: ";").first.map { String($0).trimmingCharacters(in: .whitespaces) } }
        /// From "Transport: …;server_port=55532-55533": the camera's RTP port.
        public var serverPort: UInt16? {
            guard let transport = header("transport"), let range = transport.range(of: "server_port=") else { return nil }
            return UInt16(transport[range.upperBound...].prefix { $0.isNumber })
        }
        /// The track to SETUP, from the SDP's media-level "a=control:" (relative to `base`, or absolute).
        public func track(base: String) -> String {
            let sdp = String(decoding: body, as: UTF8.self)
            var inMedia = false, control: String?
            for line in sdp.split(whereSeparator: \.isNewline) {
                if line.hasPrefix("m=") { inMedia = line.hasPrefix("m=video") }
                if inMedia, line.hasPrefix("a=control:") { control = String(line.dropFirst("a=control:".count)) }
            }
            guard let control, control != "*" else { return base }
            if control.hasPrefix("rtsp://") { return control }
            return base.hasSuffix("/") ? base + control : base + "/" + control
        }
    }

    public static func request(_ method: String, _ url: String, cseq: Int, headers: [(String, String)] = []) -> Data {
        var text = "\(method) \(url) RTSP/1.0\r\nCSeq: \(cseq)\r\nUser-Agent: Resinroom\r\n"
        for (name, value) in headers { text += "\(name): \(value)\r\n" }
        return Data((text + "\r\n").utf8)
    }

    /// Takes one whole response off the front of `buffer`, or nil until it has all arrived.
    public static func response(from buffer: inout Data) -> Response? {
        guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: buffer[buffer.startIndex..<end.lowerBound], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let statusLine = lines.removeFirst().split(separator: " ")
        guard statusLine.count >= 2, statusLine[0].hasPrefix("RTSP/"), let status = Int(statusLine[1]) else {
            buffer.removeAll(); return nil
        }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        guard buffer.distance(from: buffer.startIndex, to: end.upperBound) + length <= buffer.count else { return nil }
        let bodyStart = end.upperBound, bodyEnd = buffer.index(bodyStart, offsetBy: length)
        let body = Data(buffer[bodyStart..<bodyEnd])
        buffer.removeSubrange(buffer.startIndex..<bodyEnd)
        return Response(status: status, headers: headers, body: body)
    }
}

/// Reassembles H.264 from RTP packets (RFC 6184: single NAL units, STAP-A and FU-A) into what the camera decoder takes:
/// The Saturn's camera bends the format: it sends an Annex-B byte stream (start codes and all) cut into RTP packets,
/// the pieces of a frame as FU-A fragments whose header says type 0, its picture settings as packets that begin with a
/// start code, and no marker bits. So anything that begins with a start code is split into its real NAL units, and a
/// frame also ends where the timestamp changes.
/// a configuration packet (avcC) whenever the picture settings change, then whole frames as 4-byte length-prefixed NAL
/// units. Starts at the first keyframe after the settings arrive, and after a lost packet waits for the next keyframe,
/// so the decoder never sees a frame with missing pieces.
public struct RTPH264Depacketizer: Sendable {
    private var sps: Data?, pps: Data?, configured: (Data, Data)?
    private var frame: [Data] = [], frameTime: UInt32?, fragment: Data?
    private var lastSequence: UInt16?, broken = true
    public init() {}

    public mutating func push(_ packet: Data) -> [FLVVideoParser.Packet] {
        let p = [UInt8](packet)
        guard p.count >= 12, p[0] >> 6 == 2 else { return [] }
        let sequence = UInt16(p[2]) << 8 | UInt16(p[3])
        let time = UInt32(p[4]) << 24 | UInt32(p[5]) << 16 | UInt32(p[6]) << 8 | UInt32(p[7])
        var start = 12 + Int(p[0] & 0x0F) * 4
        if p[0] & 0x10 != 0 {
            guard p.count >= start + 4 else { return [] }
            start += 4 + (Int(p[start + 2]) << 8 | Int(p[start + 3])) * 4
        }
        var end = p.count
        if p[0] & 0x20 != 0, let padding = p.last { end -= Int(padding) }
        guard start < end else { return [] }
        if let last = lastSequence, sequence != last &+ 1 { lose() }
        lastSequence = sequence

        var out: [FLVVideoParser.Packet] = []
        if let current = frameTime, current != time { out += finish() }
        frameTime = time
        let payload = Array(p[start..<end])
        switch payload[0] & 0x1F {
        case 0...23: take(Data(payload)) // 0: the Saturn's start-code packets.
        case 24: // STAP-A: several small NAL units, each with a 2-byte size.
            var at = 1
            while at + 2 <= payload.count {
                let size = Int(payload[at]) << 8 | Int(payload[at + 1]); at += 2
                guard size > 0, at + size <= payload.count else { break }
                take(Data(payload[at..<at + size])); at += size
            }
        case 28: // FU-A: one NAL unit in pieces.
            guard payload.count > 2 else { break }
            let header = payload[1]
            if header & 0x80 != 0 { fragment = Data([payload[0] & 0xE0 | header & 0x1F]) }
            guard fragment != nil else { break }
            fragment!.append(contentsOf: payload[2...])
            if header & 0x40 != 0 { take(fragment!); fragment = nil }
        default: break
        }
        if p[1] & 0x80 != 0 { out += finish() } // Marker: the frame is complete.
        return out
    }

    private mutating func lose() { frame.removeAll(); fragment = nil; broken = true }

    private mutating func take(_ nal: Data) {
        if let units = Self.annexB(nal) { units.forEach { take($0) }; return }
        guard let first = nal.first else { return }
        switch first & 0x1F {
        case 7: sps = nal
        case 8: pps = nal
        case 9: break // Access unit delimiter.
        default: frame.append(nal)
        }
    }

    private mutating func finish() -> [FLVVideoParser.Packet] {
        defer { frame.removeAll(); fragment = nil; frameTime = nil }
        var out: [FLVVideoParser.Packet] = []
        let time = Int64((frameTime ?? 0) / 90) // 90 kHz clock.
        if let sps, let pps, configured.map({ $0.0 != sps || $0.1 != pps }) ?? true {
            configured = (sps, pps); broken = true
            out.append(FLVVideoParser.Packet(configuration: true, bytes: Self.avcC(sps: sps, pps: pps), milliseconds: time))
        }
        guard configured != nil, !frame.isEmpty else { return out }
        if broken {
            guard frame.contains(where: { ($0.first ?? 0) & 0x1F == 5 }) else { return out }
            broken = false
        }
        var bytes = Data()
        for nal in frame {
            var size = UInt32(nal.count).bigEndian
            bytes.append(Data(bytes: &size, count: 4)); bytes.append(nal)
        }
        out.append(FLVVideoParser.Packet(configuration: false, bytes: bytes, milliseconds: time))
        return out
    }

    /// The NAL units in an Annex-B run (bytes beginning 00 00 01 or 00 00 00 01), or nil if it isn't one.
    static func annexB(_ data: Data) -> [Data]? {
        let b = [UInt8](data)
        func code(at i: Int) -> Int? {
            if i + 3 <= b.count, b[i] == 0, b[i + 1] == 0, b[i + 2] == 1 { return 3 }
            if i + 4 <= b.count, b[i] == 0, b[i + 1] == 0, b[i + 2] == 0, b[i + 3] == 1 { return 4 }
            return nil
        }
        guard let first = code(at: 0) else { return nil }
        var units: [Data] = [], start = first, i = first
        while i + 3 <= b.count {
            if b[i] == 0, b[i + 1] == 0, let length = code(at: i) {
                if i > start { units.append(Data(b[start..<i])) }
                i += length; start = i
            } else { i += 1 }
        }
        if start < b.count { units.append(Data(b[start...])) }
        return units.filter { !$0.isEmpty && Self.annexBCode($0) == nil }
    }
    private static func annexBCode(_ d: Data) -> Int? { d.count >= 3 && d[d.startIndex] == 0 && d[d.startIndex + 1] == 0 ? 0 : nil }

    /// AVCDecoderConfigurationRecord with one SPS and one PPS and 4-byte lengths.
    static func avcC(sps: Data, pps: Data) -> Data {
        let s = [UInt8](sps)
        var d = Data([1, s.count > 1 ? s[1] : 0, s.count > 2 ? s[2] : 0, s.count > 3 ? s[3] : 0, 0xFF, 0xE1])
        d.append(contentsOf: [UInt8(sps.count >> 8), UInt8(sps.count & 0xFF)]); d.append(sps)
        d.append(1); d.append(contentsOf: [UInt8(pps.count >> 8), UInt8(pps.count & 0xFF)]); d.append(pps)
        return d
    }
}

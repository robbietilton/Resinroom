import Foundation

/// Observed P1 LAN fields: progress is percent; both time fields are minutes.
public struct PrinterJob: Sendable {
    public let state: String
    public let name: String?
    public let identity: String?
    public let progress: Double?
    public let elapsed: Double?
    public let remaining: Double?
    public let currentLayer: Int?
    public let totalLayers: Int?
    public var total: Double? { if let elapsed, let remaining { return elapsed+remaining }; return nil }
    public var isPrinting: Bool { state == "printing" }
    public var isPaused: Bool { state == "paused" }
    public init(fields: [String:String],state: String?) {
        self.state = (fields["state"] ?? state ?? "unknown").lowercased()
        name = fields["filename"].flatMap { $0.isEmpty ? nil : $0 }
        identity = fields["taskid"].map { $0 + ":" + (fields["filename"] ?? "") } ?? name
        func number(_ key: String) -> Double? {
            guard let n = fields[key].flatMap(Double.init), n.isFinite,n >= 0,n < 1e9 else { return nil }; return n
        }
        elapsed = number("print_time").map { $0*60 }
        remaining = number("remain_time").map { $0*60 }
        currentLayer = number("curr_layer").map(Int.init)
        totalLayers = number("total_layers").flatMap { $0 > 0 ? Int($0) : nil }
        if let p = number("progress"),p <= 100 { progress = p/100 }
        else if let currentLayer,let totalLayers,currentLayer <= totalLayers { progress = Double(currentLayer)/Double(totalLayers) }
        else { progress = nil }
    }
}

extension AnycubicLAN {
    /// Restricted to documented device monitoring/print actions. No arbitrary hardware commands.
    public enum DeviceAction: String, Sendable {
        case query, pause, resume, stop, startCapture, stopCapture
        public var type: String { self == .startCapture || self == .stopCapture ? "video" : "print" }
    }
    public static func deviceCommand(_ c: Credentials,action: DeviceAction,timestamp: Int,msgid: String) throws -> (topic:String,payload:Data) {
        let payload = try JSONSerialization.data(withJSONObject:["type":action.type,"action":action.rawValue,
            "timestamp":timestamp,"msgid":msgid,"data":NSNull()],options:.sortedKeys)
        return ("\(topicBase)/pc/printer/\(c.modeId)/\(c.deviceId)/\(action.type)",payload)
    }
}

/// Bounded incremental FLV demuxer. Delivers only AVC sequence headers and NALU packets.
public struct FLVVideoParser: Sendable {
    public struct Packet: Sendable { public let configuration: Bool; public let bytes: Data; public let milliseconds: Int64 }
    private var buffer = Data(), header = false
    public init() {}
    public mutating func append(_ bytes: Data) throws -> [Packet] {
        guard buffer.count+bytes.count <= 4*1024*1024 else { throw ModelError.invalid("Camera buffer exceeded its limit.") }
        buffer.append(bytes)
        var offset = 0, packets: [Packet] = []
        func uint(_ at: Int,_ count: Int) -> Int { (at..<at+count).reduce(0) { ($0<<8)|Int(buffer[$1]) } }
        if !header {
            guard buffer.count >= 9 else { return [] }
            guard Array(buffer.prefix(3)) == [70,76,86],buffer[3] == 1 else { throw ModelError.invalid("Printer did not return an FLV camera stream.") }
            let length = uint(5,4)
            guard length >= 9,length <= 4096 else { throw ModelError.invalid("Invalid camera header.") }
            guard buffer.count >= length+4 else { return [] }
            offset = length+4; header = true
        }
        while buffer.count-offset >= 11 {
            let length = uint(offset+1,3)
            guard length <= 2*1024*1024 else { throw ModelError.invalid("Camera frame exceeded its limit.") }
            guard buffer.count-offset >= 11+length+4 else { break }
            guard uint(offset+11+length,4) == 11+length else { throw ModelError.invalid("Invalid camera tag length.") }
            if buffer[offset] == 9,length >= 5 {
                let at = offset+11
                guard buffer[at]&15 == 7 else { throw ModelError.invalid("Camera codec is not H.264.") }
                let kind = buffer[at+1]
                if kind == 0 || kind == 1 {
                    let composition = uint(at+2,3), signed = composition&0x800000 != 0 ? composition-0x1000000 : composition
                    let timestamp = uint(offset+4,3)|(Int(buffer[offset+7])<<24)
                    packets.append(Packet(configuration:kind == 0,bytes:buffer.subdata(in:at+5..<at+length),milliseconds:Int64(timestamp+signed)))
                }
            }
            offset += 11+length+4
        }
        if offset > 0 { buffer = Data(buffer.dropFirst(offset)) }
        return packets
    }
}

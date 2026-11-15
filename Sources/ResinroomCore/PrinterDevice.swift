import Foundation
import CryptoKit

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
    /// During Z bottom compensation the P1 counts "cp" layers (`compensation_layers`) while its layer and percent
    /// stay at 0; this is that count while it's ahead of the normal layer.
    public let compensationLayer: Int?
    public var total: Double? { if let elapsed, let remaining { return elapsed+remaining }; return nil }
    /// The P1 reports "monitoring" while it checks itself (resin, plate, levelling) and "preheating" while it warms
    /// the resin, before the first layer and again after resuming; all count as printing, and before layer 1 as starting.
    public var isPrinting: Bool { ["printing", "monitoring", "preheating"].contains(state) }
    public var isStarting: Bool { ["monitoring", "preheating"].contains(state) && (currentLayer ?? 0) == 0 && compensationLayer == nil }

    /// The P1's pre-print checks in the order its screen runs them. Each reports 0 once done, -1 until then, and -2
    /// when it isn't part of this print; nothing marks one as running, so the running one is the first not done.
    public static let preprintChecks: [(name: String, label: String)] = [
        ("FileVerification", "Checking the file"), ("platform", "Checking the platform"),
        ("residual", "Checking for leftover resin"), ("resin", "Checking the resin level"), ("levelling", "Testing the levelling")]
    /// What the printer is doing before the first layer: warming the resin, or "Checking for leftover resin · 3 of 5"
    /// from the latest check statuses. Nil before anything has arrived.
    public static func preprintProgress(_ checks: [String: String], state: String = "") -> String? {
        if state == "preheating" { return "Warming the resin" }
        let used = preprintChecks.filter { checks[$0.name] != nil && checks[$0.name] != "-2" }
        guard !used.isEmpty else { return nil }
        let done = used.filter { checks[$0.name] == "0" }.count
        guard let current = used.first(where: { checks[$0.name] != "0" }) else { return "Checks done · starting the first layer" }
        return "\(current.label) · \(done + 1) of \(used.count)"
    }
    public var isPaused: Bool { state == "paused" }
    public init(fields: [String:String],state: String?) {
        self.state = (fields["state"] ?? state ?? "unknown").lowercased()
        name = fields["filename"].flatMap { $0.isEmpty ? nil : $0 }
        // The P1's taskid is 0 for every print, so a reprint of the same file looked like the last one (and was taken as
        // already seen). `localtask` is unique to each print.
        if let task = fields["localtask"], !task.isEmpty { identity = task }
        else { identity = fields["taskid"].map { $0 + ":" + (fields["filename"] ?? "") } ?? name }
        func number(_ key: String) -> Double? {
            guard let n = fields[key].flatMap(Double.init), n.isFinite,n >= 0,n < 1e9 else { return nil }; return n
        }
        elapsed = number("print_time").map { $0*60 }
        remaining = number("remain_time").map { $0*60 }
        currentLayer = number("curr_layer").map(Int.init)
        totalLayers = number("total_layers").flatMap { $0 > 0 ? Int($0) : nil }
        // During compensation the P1 sends "cp6"; afterwards a plain number that follows curr_layer. "cp0" already shows
        // during the pre-print checks, so compensation starts at cp1.
        if let cp = fields["compensation_layers"], cp.lowercased().hasPrefix("cp"), let n = Int(cp.dropFirst(2)) { compensationLayer = n > 0 ? n : nil }
        else { compensationLayer = number("compensation_layers").map(Int.init).flatMap { $0 > (number("curr_layer").map(Int.init) ?? 0) ? $0 : nil } }
        // By time when it's known: the printer's own percent stays at 0 through bottom compensation, while time moves.
        if let elapsed, let remaining, elapsed + remaining > 0 { progress = elapsed / (elapsed + remaining) }
        else if let p = number("progress"),p <= 100 { progress = p/100 }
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
    /// Pause, resume and stop must name the print (`taskid` from its report): the P1 ignores them without it.
    public static func deviceCommand(_ c: Credentials,action: DeviceAction,taskID: String? = nil,timestamp: Int,msgid: String) throws -> (topic:String,payload:Data) {
        let data: Any = taskID.map { ["taskid": $0] } ?? NSNull()
        let payload = try JSONSerialization.data(withJSONObject:["type":action.type,"action":action.rawValue,
            "timestamp":timestamp,"msgid":msgid,"data":data],options:.sortedKeys)
        return ("\(topicBase)/pc/printer/\(c.modeId)/\(c.deviceId)/\(action.type)",payload)
    }

    /// The P1's light (type 3): `on` nil asks whether it's on; true or false switches it. Verified on the printer.
    public static func light(_ c: Credentials, on: Bool?, timestamp: Int, msgid: String) throws -> (topic: String, payload: Data) {
        let data: Any = on.map { ["type": 3, "status": $0 ? 1 : 0] } ?? NSNull()
        let payload = try JSONSerialization.data(withJSONObject: ["type": "light", "action": on == nil ? "query" : "control",
                                                                  "timestamp": timestamp, "msgid": msgid, "data": data], options: .sortedKeys)
        return ("\(topicBase)/pc/printer/\(c.modeId)/\(c.deviceId)/light", payload)
    }

    /// A name the printer stores as is: letters, digits, `-`, `_` and `.` only, ending in the printer's extension
    /// (.pp1 for the P1, .pp1m for the P1 Max).
    public static func printFileName(_ name: String, extension ext: String = "pp1") -> String {
        var base = name.hasSuffix("." + ext) ? String(name.dropLast(ext.count + 1)) : name
        base = String(base.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) && $0.isASCII || "-_.".unicodeScalars.contains($0) ? Character($0) : "_" })
        base = String(base.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: "._"))
        return (base.isEmpty ? "plate" : base) + "." + ext
    }

    /// The file's bytes as the whole body (not a form), as Photon Workshop sends it. Works with LAN Mode on or off.
    public static func uploadRequest(host: String, fileName: String) -> URLRequest? {
        guard let url = URL(string: "http://\(host):\(httpPort)/upload/\(fileName)") else { return nil }
        var request = URLRequest(url: url); request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue("", forHTTPHeaderField: "Expect")
        return request
    }
    /// The printer answers `{"code":200,"filePath":<name>,"message":"OK"}`.
    public static func uploadAccepted(_ data: Data) -> Bool {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["code"] as? Int == 200
    }

    /// Starts a file uploaded to the printer's top folder. `filepath` is the folder: the file's own path fails with
    /// code 113. Verified on a Photon P1 in LAN Mode. Any option left out of `task_settings` is off (without `autoTop`
    /// the plate stays in the vat when the print ends), and the printer keeps them as its options for next time.
    public static func startPrint(_ c: Credentials, fileName: String, file: Data, options: PrintOptions = PrintOptions(),
                                  timestamp: Int, msgid: String) throws -> (topic: String, payload: Data) {
        let md5 = Insecure.MD5.hash(data: file).map { String(format: "%02x", $0) }.joined()
        let data: [String: Any] = ["taskid": "-1", "task_mode": 1, "modelname": String(fileName.dropLast(4)), "url": "",
                                   "filename": fileName, "filesize": file.count, "md5": md5, "filetype": 1, "filepath": "/",
                                   "project_type": 1, "ignoreType": 0, "detectType": 0, "file_id": "", "task_settings": options.taskSettings]
        let payload = try JSONSerialization.data(withJSONObject: ["type": "print", "action": "start", "timestamp": timestamp,
                                                                  "msgid": msgid, "data": data], options: .sortedKeys)
        return ("\(topicBase)/pc/printer/\(c.modeId)/\(c.deviceId)/print", payload)
    }

    /// Photon Workshop's print options for the P1, as sent with each print. The printer keeps the last print's
    /// options, and Workshop shows those, so these defaults are the ones the user's printer had before Resinroom.
    public struct PrintOptions: Codable, Equatable, Sendable {
        public var timelapse = false            // camera_timelapse: "time-lapse photography"
        public var liftWhenDone = true          // autoTop: "Lift Z-axis to Top"
        public var pauseOnFailure = true        // failDetection: "Failure Detection"
        public var warmResin = true             // resinHeat: "Preprint heating"
        public var intelligentRelease = true    // dynamicRelease: "Intelligent Release"
        public var offCompensation = true       // offLightCompensation: "Off Compensation"
        public var bottomCompensation = true    // platformOffsetComp: "Z Bottom Compensation"
        public var aiDetection = false          // ai_detect: "AI detection" (Workshop shows it for the P1)
        public init() {}
        /// `task_settings` for the start message, in the shape Photon Workshop sends (from its log of a P1 print with AI
        /// detection on): flags, plus `ai_settings` and `timelapse` objects whose `status` follows their switch.
        public var taskSettings: [String: Any] {
            ["camera_timelapse": timelapse ? 1 : 0, "autoTop": liftWhenDone ? 1 : 0, "failDetection": pauseOnFailure ? 1 : 0,
             "resinHeat": warmResin ? 1 : 0, "dynamicRelease": intelligentRelease ? 1 : 0,
             "offLightCompensation": offCompensation ? 1 : 0, "platformOffsetComp": bottomCompensation ? 1 : 0,
             "ai_detect": aiDetection ? 1 : 0, "ai_settings": ["count": 60, "status": aiDetection ? 1 : 0, "type": 2],
             "timelapse": ["mode": 0, "status": timelapse ? 1 : 0]]
        }
    }

    /// Why the printer refused a print, from Photon Workshop's error table where known.
    public static func explainPrintCode(_ code: Int) -> String {
        switch code {
        case 113: "The printer couldn’t read the print file. Send it again."
        default: "The printer refused the print (code \(code))."
        }
    }
}

extension PrinterReport {
    /// Pause answers 401 and resume 501 while they work, and stopping the camera answers 1404, so a code alone isn't
    /// a failure when the state says the request is going through.
    public var isFailure: Bool {
        if state?.lowercased() == "failed" { return true }
        guard let code, code != 0, code != 200 else { return false }
        if type == "video", action == "stopCapture" { return false }
        // Pause, resume and stop answer 401, 501 and 601 while they happen (the stop one also when stopped on the printer).
        if type == "print", ["pause", "resume", "stop"].contains(action), [401, 501, 601].contains(code) { return false }
        // The P1 spells it "stoped"; the correct spelling too, in case a firmware update fixes it.
        return !["pausing", "paused", "resuming", "resumed", "stopping", "stopped", "stoped"].contains(state ?? "")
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

/// Pictures of plates sent to a printer, by print file name, so the printer popover can show what's printing. Kept in
/// Caches (they're redrawn on the next send); only the latest few are kept.
public enum PrintPreviews {
    static var folder: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("com.robbietilton.Resinroom/print-previews", isDirectory: true)
    }
    static func file(for name: String) -> URL? {
        folder?.appendingPathComponent(AnycubicLAN.printFileName(name) + ".png")
    }
    public static func save(_ png: Data, for name: String) {
        guard let folder, let url = file(for: name) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? png.write(to: url, options: .atomic)
        // Keep the 20 newest.
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        for (old, _) in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(20) { try? FileManager.default.removeItem(at: old) }
    }
    public static func load(for name: String) -> Data? { file(for: name).flatMap { try? Data(contentsOf: $0) } }
}

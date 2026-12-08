// Exercise actual PrinterLink control/report handling with captured MQTT sends. No connection is opened.
import Foundation
let lan = try String(contentsOfFile:"Sources/ResinroomCore/AnycubicLAN.swift",encoding:.utf8)
let retryPolicy = try String(contentsOfFile:"Sources/ResinroomCore/ConnectionRetry.swift",encoding:.utf8)
let device = try String(contentsOfFile:"Sources/ResinroomCore/PrinterDevice.swift",encoding:.utf8)
let elegoo = try String(contentsOfFile:"Sources/ResinroomCore/ElegooSDCP.swift",encoding:.utf8)
let halot = try String(contentsOfFile:"Sources/ResinroomCore/CrealityHalot.swift",encoding:.utf8)
let chitu = try String(contentsOfFile:"Sources/ResinroomCore/ChituNetwork.swift",encoding:.utf8)
var link = try String(contentsOfFile:"App/PrinterLink.swift",encoding:.utf8)
link = link.replacingOccurrences(of:"import ResinroomCore",with:"import Combine")
    .replacingOccurrences(of:"private(set) ",with:"").replacingOccurrences(of:"private ",with:"")
link = link.replacingOccurrences(of:"func send(_ data: Data) { connection?.send(content: data, completion: .idempotent) }",with:"var sent: [Data] = []\n    func send(_ data: Data) { sent.append(data) }")
// Capture Elegoo requests instead of sending them.
link = link.replacingOccurrences(of:"""
        guard let elegooSocket, let mainboardID else { return }
""",with:"""
        guard mainboardID != nil else { return }
        elegooSent.append(command.rawValue); return
        guard let elegooSocket, let mainboardID else { return }
""")
link = link.replacingOccurrences(of:"    var mainboardID: String?",with:"    var mainboardID: String?\n    var elegooSent: [Int] = []\n    var halotSent: [String] = []")
link = link.replacingOccurrences(of:"    var mainboardID: String?\n",with:"    var mainboardID: String?\n    var chituSent: [String] = []\n")
link = link.replacingOccurrences(of:"func sendChitu(_ text: String) { chituConnection?.send(content: Data(text.utf8), completion: .idempotent) }",with:"func sendChitu(_ text: String) { chituSent.append(text) }")
// Capture HALOT frames too.
link = link.replacingOccurrences(of:"func sendHalot(_ text: String) { halotSocket?.send(.string(text)) { _ in } }",with:"func sendHalot(_ text: String) { halotSent.append(CrealityHalot.message(text)?.command ?? \"?\") }")
let checks = #"""
MainActor.assumeIsolated {
    let retrying = PrinterLink()
    retrying.wantsConnection = true; retrying.phase = .failed("Unreachable")
    precondition(retrying.connectionMenuStatus == "Reconnecting…" && retrying.connectionMenuCanDisconnect)
    retrying.phase = .connecting
    precondition(retrying.connectionMenuStatus == "Connecting…" && retrying.connectionMenuCanDisconnect)
    precondition(retrying.retryPolicy.failed() == 2)
    precondition(retrying.retryPolicy.failed() == 4)
    precondition(retrying.retryPolicy.failed() == 10)
    precondition(retrying.connectionMenuStatus == "Offline" && retrying.connectionMenuCanDisconnect)
    retrying.phase = .connecting
    precondition(retrying.connectionMenuStatus == "Offline" && retrying.isOffline,"Background probes must not flash Connecting")
    retrying.retryPolicy.reset(); retrying.phase = .online
    precondition(!retrying.isOffline && retrying.connectionMenuStatus == "Connected")
    retrying.disconnect()
    precondition(retrying.connectionMenuStatus == "Offline" && !retrying.connectionMenuCanDisconnect)

    do {
        let c = try JSONDecoder().decode(AnycubicLAN.Credentials.self,from:Data(#"{"broker":"127.0.0.1:8883","clientId":"c","deviceId":"d","username":"u","password":"p","cacrt":"","modeId":"131"}"#.utf8))
        @MainActor func ready() -> PrinterLink {
            let link = PrinterLink(); link.host = "127.0.0.1"; link.credentials = c; link.phase = .online
            link.printFields = ["filename":"a.pp1","taskid":"0","state":"printing"]
            return link
        }
        @MainActor func report(_ link: PrinterLink,_ name: String?,_ state: String,code: Int = 200) throws {
            var fields = ["taskid":"0"]; if let name { fields["filename"] = name }
            let payload = try JSONSerialization.data(withJSONObject:["type":"print","action":"update","state":state,"data":fields,"code":code])
            link.handle(.publish(topic:"test",payload:payload),revision:link.generation)
        }
        @MainActor func actions(_ link: PrinterLink) -> [String] {
            var parser = MQTT.Parser()
            return try! link.sent.flatMap { try parser.append($0) }.compactMap { packet in
                if case .publish(_,let data) = packet { return (try? JSONSerialization.jsonObject(with:data) as? [String:Any])?["action"] as? String }
                return nil
            }
        }
        let paused = ready(); paused.control(.pause)
        precondition(actions(paused) == ["query"],"Control must query first, without sending pause")
        try report(paused,nil,"printing")
        precondition(actions(paused) == ["query"],"An incomplete report cannot authorize control")
        try report(paused,"a.pp1","printing")
        precondition(actions(paused) == ["query","pause"] && paused.pendingControl == "pause")
        var pauseParser = MQTT.Parser()
        let pauseBody = try JSONSerialization.jsonObject(with:pauseParser.append(paused.sent.last!).compactMap { packet -> Data? in
            if case .publish(_,let data) = packet { return data }; return nil }[0]) as! [String:Any]
        precondition((pauseBody["data"] as? [String:String]) == ["taskid":"0"],"Pause must name the print or the P1 ignores it")
        // Pausing answers 401 while it works; that is not a refusal.
        try report(paused,"a.pp1","pausing",code:401)
        precondition(paused.pendingControl == "pause" && !paused.notices.contains { $0.warning })
        try report(paused,"a.pp1","paused")
        precondition(paused.pendingControl == nil && paused.canResume)
        // While paused the P1 doesn't answer a print query, so Resume goes out at once (it timed out unsent before).
        let resuming = ready(); resuming.printFields["state"] = "paused"; resuming.control(.resume)
        precondition(actions(resuming) == ["resume"] && resuming.pendingControl == "resume","Resume while paused")
        // Stop during the pre-print checks: the printer doesn't answer a print query then, so Stop goes out at once.
        let checking = ready(); checking.printFields["state"] = "monitoring"; checking.control(.stop)
        precondition(actions(checking) == ["stop"] && checking.pendingControl == "stop","Stop during the checks")
        // Stop during Z bottom compensation ("cp0" of the layers): the printer doesn't answer a query then either.
        let compensating = ready(); compensating.printFields["compensation_layers"] = "cp3"; compensating.printFields["curr_layer"] = "0"
        precondition(compensating.canPause,"Pause is offered during compensation")
        // "cp0" shows during the checks already: that's still the checks, where Pause isn't offered.
        let checks = ready(); checks.printFields["state"] = "monitoring"; checks.printFields["compensation_layers"] = "cp0"
        precondition(checks.job.isStarting && checks.job.compensationLayer == nil && !checks.canPause,"cp0 is still the checks")
        compensating.control(.stop)
        precondition(actions(compensating) == ["stop"] && compensating.pendingControl == "stop","Stop during compensation")
        // After the first layer, "monitoring" still asks first.
        let later = ready(); later.printFields["state"] = "monitoring"; later.printFields["curr_layer"] = "5"; later.control(.stop)
        try report(later,"a.pp1","monitoring")
        precondition(actions(later) == ["query","stop"],"Stop after the first layer asks first")
        let changed = ready(); changed.control(.stop); try report(changed,"other.pp1","printing")
        precondition(actions(changed) == ["query"] && changed.pendingControl == nil,"Changed job must never receive stop")
        let offline = ready(); offline.phase = .off; offline.control(.stop)
        precondition(offline.sent.isEmpty)
        let rejected = ready(); rejected.control(.pause); try report(rejected,"a.pp1","printing",code:500)
        precondition(rejected.pendingControl == nil && rejected.notices.first!.warning)
        // The printer's own refusal of a pause (code 102 after quick repeat clicks) warns only briefly.
        let refused = ready(); refused.control(.pause); try report(refused,"a.pp1","printing")
        refused.handle(.publish(topic:"test",payload:Data(#"{"type":"print","action":"pause","state":"failed","code":102,"data":{"taskid":"0"}}"#.utf8)),revision:refused.generation)
        precondition(refused.pendingControl == "pause" && !refused.notices.contains { $0.warning },"Busy (102): still pending, no warning")
        for _ in 0..<3 { refused.handle(.publish(topic:"test",payload:Data(#"{"type":"print","action":"pause","state":"failed","code":102,"data":{"taskid":"0"}}"#.utf8)),revision:refused.generation) }
        precondition(refused.pendingControl == nil && refused.notices.first!.expires != nil && refused.notices.first!.message.hasPrefix("Pause didn't go through"),"Still busy after the retries: a brief warning")
        let camera = ready(); camera.setCameraEnabled(true)
        precondition(actions(camera) == ["startCapture"])
        let payload = Data(#"{"type":"video","action":"startCapture","state":"initSuccess","code":200}"#.utf8)
        camera.handle(.publish(topic:"test",payload:payload),revision:camera.generation)
        precondition(camera.cameraURL?.absoluteString == "http://127.0.0.1:18088/flv")
        camera.setCameraEnabled(false)
        precondition(actions(camera) == ["startCapture","stopCapture"] && camera.cameraURL == nil)

        // Clean disconnect payload flushes stopCapture before MQTT DISCONNECT when the camera was active.
        let bareDisconnect = camera.cleanDisconnectPayload(stopCamera: false, credentials: c)
        precondition(bareDisconnect == MQTT.disconnect, "Disconnect without active camera sends only MQTT DISCONNECT")
        let camDisconnect = camera.cleanDisconnectPayload(stopCamera: true, credentials: c)
        precondition(camDisconnect.suffix(MQTT.disconnect.count) == MQTT.disconnect && camDisconnect.count > MQTT.disconnect.count,
                     "Disconnect with active camera appends MQTT DISCONNECT after stopCapture")
        var stopParser = MQTT.Parser()
        let stopActions = try stopParser.append(Data(camDisconnect.dropLast(MQTT.disconnect.count))).compactMap { packet -> String? in
            if case .publish(_, let data) = packet { return (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["action"] as? String }
            return nil
        }
        precondition(stopActions == ["stopCapture"], "Active camera sends stopCapture before MQTT DISCONNECT")
        var flushed = false
        let closing = ready(); closing.cameraRequested = true
        closing.disconnectAndFlush { flushed = true }
        precondition(flushed && closing.phase == .off && !closing.cameraRequested, "disconnectAndFlush clears state and runs completion")

        // Upload timeouts/drops explain the upload failure instead of claiming the printer IP is unreachable.
        precondition(PrinterLink.explain(URLError(.timedOut)) == "Printer not reachable. Check the IP and that it’s on.")
        precondition(PrinterLink.explain(URLError(.timedOut), uploading: true).contains("timed out"))
        precondition(PrinterLink.explain(URLError(.networkConnectionLost), uploading: true).contains("closed the upload connection"))
        print("PASS: fresh-job control gating, changed/offline job rejection, error acknowledgement, explicit camera lifecycle, clean disconnect payload, upload errors (captured sends only).")

        // Elegoo: status reports drive the job; pause/stop/resume go straight out and are confirmed by status.
        let saturn = PrinterLink(); saturn.model = .saturn4Ultra16K; saturn.mainboardID = "abc"; saturn.phase = .online
        let printing = #"{"Status":{"CurrentStatus":[1],"PrintInfo":{"Status":3,"CurrentLayer":5,"TotalLayer":50,"Filename":"a.ctb","TaskId":"t"}},"Topic":"sdcp/status/abc"}"#
        saturn.handleElegoo(printing, revision: saturn.generation)
        precondition(saturn.job.isPrinting && saturn.canPause && !saturn.canResume)
        saturn.control(.pause); precondition(saturn.elegooSent == [129] && saturn.pendingControl == "pause")
        saturn.handleElegoo(printing.replacingOccurrences(of:"\"Status\":3",with:"\"Status\":6"), revision: saturn.generation)
        precondition(saturn.job.isPaused && saturn.pendingControl == nil && saturn.canResume)
        saturn.control(.stop); precondition(saturn.elegooSent == [129,130])
        saturn.handleElegoo(#"{"Id":"x","Data":{"Cmd":130,"Data":{"Ack":1}},"Topic":"sdcp/response/abc"}"#, revision: saturn.generation)
        precondition(saturn.pendingControl == nil, "A refused request clears the pending control")
        saturn.setCameraEnabled(true); precondition(!saturn.cameraRequested && saturn.cameraError != nil)
        print("PASS: Elegoo status mapping, pause/stop requests and confirmation, refused request, no camera.")

        // HALOT: a status poll drives the job; pause and resume are one command, confirmed by the next status.
        let halot = PrinterLink(); halot.model = .halotX1; halot.password = "1234"; halot.halotToken = "t"
        let busy = #"{"cmd":"GET_PRINT_STATUS","printStatus":"PRINT_PROCESSING","filename":"a.cxdlpv4","curSliceLayer":"5","sliceLayerCount":"50","printRemainTime":"600"}"#
        halot.handleHalot(busy, revision: halot.generation)
        precondition(halot.phase == .online && halot.job.isPrinting && halot.canPause)
        halot.control(.pause); precondition(halot.halotSent == ["PRINT_PAUSE"] && halot.pendingControl == "pause")
        halot.handleHalot(busy.replacingOccurrences(of:"PRINT_PROCESSING",with:"PRINT_PAUSE"), revision: halot.generation)
        precondition(halot.job.isPaused && halot.pendingControl == nil && halot.canResume)
        halot.control(.resume); precondition(halot.halotSent == ["PRINT_PAUSE","PRINT_PAUSE"])
        halot.handleHalot(busy, revision: halot.generation); precondition(halot.pendingControl == nil)
        halot.control(.stop); precondition(halot.halotSent.last == "PRINT_STOP")
        halot.handleHalot(busy.replacingOccurrences(of:"PRINT_PROCESSING",with:"PRINT_STOP"), revision: halot.generation)
        precondition(halot.pendingControl == nil && !halot.job.isPrinting)
        halot.handleHalot(#"{"cmd":"GET_PRINT_STATUS","printStatus":"PRINT_GENERAL"}"#, revision: halot.generation)
        precondition(halot.printFields.isEmpty && halot.job.state == "idle")
        let locked = PrinterLink(); locked.model = .halotX1; locked.password = "abc"; locked.halotToken = "t"; locked.wantsConnection = false
        locked.handleHalot(#"{"cmd":"GET_PRINT_STATUS","printStatus":"TOKEN_ERROR"}"#, revision: locked.generation)
        precondition(locked.phase != .online, "A wrong password never counts as connected")
        print("PASS: HALOT status mapping, one-command pause and resume, stop, idle, wrong password.")

        // ChiTu board (Phrozen): M4000 reports drive the job; M25, M24 and M33 control it.
        let mighty = PrinterLink(); mighty.model = .mighty8K
        let going = "ok B:0/0 X:0.000 Y:0.000 Z:1.500 F:256/256 D:2000/10000/0 T:300\r\n"
        mighty.handleChitu(going, revision: mighty.generation)
        precondition(mighty.phase == .online && mighty.job.isPrinting && mighty.chituSent.contains("M4006"))
        mighty.handleChitu("ok ':part.ctb'\r\n", revision: mighty.generation); precondition(mighty.job.name == "part.ctb")
        mighty.control(.pause); precondition(mighty.chituSent.last == "M25" && mighty.pendingControl == "pause")
        mighty.handleChitu(going.replacingOccurrences(of:"/10000/0",with:"/10000/1"), revision: mighty.generation)
        precondition(mighty.job.isPaused && mighty.pendingControl == nil && mighty.job.name == "part.ctb")
        mighty.control(.resume); precondition(mighty.chituSent.last == "M24")
        mighty.handleChitu(going, revision: mighty.generation)
        mighty.control(.stop); precondition(mighty.chituSent.last == "M33 I5")
        mighty.handleChitu("ok B:0/0 D:0/0/0 T:0\r\n", revision: mighty.generation)
        precondition(mighty.pendingControl == nil && mighty.printFields.isEmpty)
        print("PASS: ChiTu status mapping, file name, pause, resume and stop.")
    } catch { fatalError(error.localizedDescription) }
}
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-control-check-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at:file) }
let stub = """
enum ModelError: LocalizedError { case invalid(String); var errorDescription: String? { switch self { case .invalid(let s): return s } } }
struct PrinterModel: Codable, Equatable {
    enum Kind: String, Codable { case anycubicLAN, elegooSDCP, crealityHalot, chituNetwork, none }
    var connection: Kind; var hasCamera = true; var hasLight = true
    struct Definition: Codable, Equatable { struct File: Codable, Equatable { var `extension` = "pp1" }; var file = File() }
    var definition = Definition()
    var canSend: Bool { connection == .anycubicLAN }
    static let fallback = PrinterModel(connection: .anycubicLAN), photonP1 = fallback
    static let saturn4Ultra16K = PrinterModel(connection: .elegooSDCP, hasCamera: false, hasLight: false)
    static let halotX1 = PrinterModel(connection: .crealityHalot, hasCamera: false, hasLight: false)
    static let mighty8K = PrinterModel(connection: .chituNetwork, hasCamera: false, hasLight: false)
}
enum ZipWriter { static func deflate(_ data: Data) -> Data? { nil } }
extension Data {
    mutating func be32(_ v: UInt32) { for s in [24, 16, 8, 0] { append(UInt8((v >> UInt32(s)) & 0xFF)) } }
    mutating func le16(_ v: UInt16) { append(UInt8(v & 0xff)); append(UInt8(v >> 8)) }
    mutating func le32(_ v: UInt32) { le16(UInt16(v & 0xffff)); le16(UInt16(v >> 16)) }
}
enum PrinterDiscovery { static func askElegoo(host: String) async throws -> ElegooSDCP.Printer { throw ModelError.invalid("not in checks") } }

"""
try (lan+device+retryPolicy+elegoo+halot+chitu+link+stub+checks).write(to:file,atomically:true,encoding:.utf8)
let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/swift"); process.arguments = [file.path]
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)

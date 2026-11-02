// Exercise actual PrinterLink control/report handling with captured MQTT sends. No connection is opened.
import Foundation
let lan = try String(contentsOfFile:"Sources/ResinroomCore/AnycubicLAN.swift",encoding:.utf8)
let retryPolicy = try String(contentsOfFile:"Sources/ResinroomCore/ConnectionRetry.swift",encoding:.utf8)
let device = try String(contentsOfFile:"Sources/ResinroomCore/PrinterDevice.swift",encoding:.utf8)
var link = try String(contentsOfFile:"App/PrinterLink.swift",encoding:.utf8)
link = link.replacingOccurrences(of:"import ResinroomCore",with:"import Combine")
    .replacingOccurrences(of:"private(set) ",with:"").replacingOccurrences(of:"private ",with:"")
link = link.replacingOccurrences(of:"func send(_ data: Data) { connection?.send(content: data, completion: .idempotent) }",with:"var sent: [Data] = []\n    func send(_ data: Data) { sent.append(data) }")
let checks = #"""
MainActor.assumeIsolated {
    let retrying = PrinterLink()
    retrying.wantsConnection = true; retrying.phase = .failed("Unreachable")
    precondition(retrying.connectionMenuStatus == "Reconnecting…" && retrying.connectionMenuCanDisconnect)
    retrying.phase = .connecting
    precondition(retrying.connectionMenuStatus == "Connecting…" && retrying.connectionMenuCanDisconnect)
    precondition(retrying.retryPolicy.failed() == 5)
    precondition(retrying.retryPolicy.failed() == 15)
    precondition(retrying.retryPolicy.failed() == 60)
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
        try report(paused,"a.pp1","paused")
        precondition(paused.pendingControl == nil && paused.canResume)
        let changed = ready(); changed.control(.stop); try report(changed,"other.pp1","printing")
        precondition(actions(changed) == ["query"] && changed.pendingControl == nil,"Changed job must never receive stop")
        let offline = ready(); offline.phase = .off; offline.control(.stop)
        precondition(offline.sent.isEmpty)
        let rejected = ready(); rejected.control(.pause); try report(rejected,"a.pp1","printing",code:500)
        precondition(rejected.pendingControl == nil && rejected.notices.first!.warning)
        let camera = ready(); camera.setCameraEnabled(true)
        precondition(actions(camera) == ["startCapture"])
        let payload = Data(#"{"type":"video","action":"startCapture","state":"initSuccess","code":200}"#.utf8)
        camera.handle(.publish(topic:"test",payload:payload),revision:camera.generation)
        precondition(camera.cameraURL?.absoluteString == "http://127.0.0.1:18088/flv")
        camera.setCameraEnabled(false)
        precondition(actions(camera) == ["startCapture","stopCapture"] && camera.cameraURL == nil)
        print("PASS: fresh-job control gating, changed/offline job rejection, error acknowledgement, explicit camera lifecycle (captured sends only).")
    } catch { fatalError(error.localizedDescription) }
}
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-control-check-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at:file) }
let stub = "enum ModelError: LocalizedError { case invalid(String); var errorDescription: String? { switch self { case .invalid(let s): return s } } }\n"
try (lan+device+retryPolicy+link+stub+checks).write(to:file,atomically:true,encoding:.utf8)
let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/swift"); process.arguments = [file.path]
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)

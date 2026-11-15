// A print that ends while Resinroom is quit or the Mac sleeps: the followed print is saved, and when the printer is
// next seen idle it shows as Finished (stopped prints don't). Uses the real PrinterLink and PrinterStatusModel.
import Foundation
let lan = try String(contentsOfFile:"Sources/ResinroomCore/AnycubicLAN.swift",encoding:.utf8)
let retryPolicy = try String(contentsOfFile:"Sources/ResinroomCore/ConnectionRetry.swift",encoding:.utf8)
let device = try String(contentsOfFile:"Sources/ResinroomCore/PrinterDevice.swift",encoding:.utf8)
let elegoo = try String(contentsOfFile:"Sources/ResinroomCore/ElegooSDCP.swift",encoding:.utf8)
let halot = try String(contentsOfFile:"Sources/ResinroomCore/CrealityHalot.swift",encoding:.utf8)
let chitu = try String(contentsOfFile:"Sources/ResinroomCore/ChituNetwork.swift",encoding:.utf8)
func appSource(_ path: String) throws -> String {
    try String(contentsOfFile:path,encoding:.utf8).replacingOccurrences(of:"import ResinroomCore",with:"import Combine")
        .replacingOccurrences(of:"private(set) ",with:"").replacingOccurrences(of:"private ",with:"")
}
let link = try appSource("App/PrinterLink.swift")
var status = try appSource("App/PrinterStatus.swift")
// Notifications need an app bundle; count them instead.
status = status.replacingOccurrences(of:"PrintNotifications.post(",with:"CheckNotify.post(")
let checks = #"""
MainActor.assumeIsolated {
    let defaults = UserDefaults.standard
    let keys = ["printers.seenOutcomes","printers.unseenOutcome","printers.followedPrint"]
    let saved = keys.map { defaults.object(forKey: $0) }
    defer { for (key, value) in zip(keys, saved) { if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) } } }
    keys.forEach(defaults.removeObject(forKey:))
    let printer = PrinterConfig(id: UUID(), model: .photonP1, name: "P1", host: "127.0.0.1")
    let printing = ["state":"printing","filename":"cube.pp1","taskid":"0","localtask":"L1","curr_layer":"20","total_layers":"60",
                    "print_time":"10","remain_time":"20"]

    // Followed while printing, then the app quits (or the Mac sleeps).
    let link = PrinterLink(); link.phase = .online; link.printFields = printing; link.workState = "busy"
    let model = PrinterStatusModel(link: link, selected: { printer }); model.track()
    precondition(defaults.data(forKey: "printers.followedPrint") != nil, "The followed print is saved")

    // Relaunched: connected, but the printer hasn't reported yet. Nothing is decided.
    let back = PrinterLink(); back.phase = .online
    let relaunched = PrinterStatusModel(link: back, selected: { printer }); relaunched.track()
    precondition(relaunched.outcome == nil && CheckNotify.posted == 0, "No result before the printer reports")
    // It reports idle: the print ended while we were away, shown as Finished with its expected length.
    back.workState = "free"; relaunched.track()
    precondition(relaunched.outcome?.activity == .finished && relaunched.outcome?.jobName == "cube.pp1", "Idle after a followed print is Finished")
    precondition(relaunched.outcome?.elapsed == nil && relaunched.outcome?.finishedAt == nil && relaunched.outcome?.layer == 60 && relaunched.outcome?.progress == 1)
    precondition(CheckNotify.posted == 1 && defaults.data(forKey: "printers.followedPrint") == nil)
    relaunched.markSeen()
    relaunched.track(); precondition(relaunched.outcome == nil, "Done clears it, and it doesn't come back")

    // Stopped while the app was watching: no Finished.
    let watched = PrinterLink(); watched.phase = .online; watched.printFields = printing.merging(["localtask":"L2"]) { $1 }
    let watching = PrinterStatusModel(link: watched, selected: { printer }); watching.track()
    watched.printFields["state"] = "stoped"; watching.track()
    watched.printFields = [:]; watched.workState = "free"; watching.track()
    precondition(watching.outcome == nil && CheckNotify.posted == 1, "A stop the app saw isn't Finished")
    print("PASS: followed print saved, finished while away shown on idle, nothing before the printer reports, stops stay unfinished.")
}
"""#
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
}
struct PrinterConfig: Codable, Identifiable, Equatable { var id = UUID(); var model: PrinterModel; var name: String; var host: String }
enum ZipWriter { static func deflate(_ data: Data) -> Data? { nil } }
extension Data {
    mutating func be32(_ v: UInt32) { for s in [24, 16, 8, 0] { append(UInt8((v >> UInt32(s)) & 0xFF)) } }
    mutating func le16(_ v: UInt16) { append(UInt8(v & 0xff)); append(UInt8(v >> 8)) }
    mutating func le32(_ v: UInt32) { le16(UInt16(v & 0xffff)); le16(UInt16(v >> 16)) }
}
enum PrinterDiscovery { static func askElegoo(host: String) async throws -> ElegooSDCP.Printer { throw ModelError.invalid("not in checks") } }
enum PrinterStatusPopover { static func duration(_ t: Double) -> String { "" } }
@MainActor enum CheckNotify { static var posted = 0; static func post(_ s: PrinterStatus, printer: String?) { posted += 1 } }

"""
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-outcome-check-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at:file) }
try (lan+device+retryPolicy+elegoo+halot+chitu+link+status+stub+checks).write(to:file,atomically:true,encoding:.utf8)
let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/swift"); process.arguments = [file.path]
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)

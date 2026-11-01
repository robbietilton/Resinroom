// Consume a generated H.264 FLV fixture directly; no network, windows, or camera access.
import Foundation
let path = CommandLine.arguments.dropFirst().first ?? "/private/tmp/resinroom-camera-test.flv"
let core = try String(contentsOfFile:"Sources/ResinroomCore/PrinterDevice.swift",encoding:.utf8)
let parser = String(core[core.range(of:"public struct FLVVideoParser:")!.lowerBound...])
let app = try String(contentsOfFile:"App/PrinterCamera.swift",encoding:.utf8)
let start = app.range(of:"@MainActor")!.lowerBound
let end = app.range(of:"\nstruct PrinterCameraView:")!.lowerBound
let decoder = String(app[start..<end]).replacingOccurrences(of:"private func consume",with:"func consume")
let checks = #"""
let data = try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
MainActor.assumeIsolated {
    do {
        let camera = PrinterCamera()
        var parser = FLVVideoParser(), packets: [FLVVideoParser.Packet] = []
        for offset in stride(from:0,to:data.count,by:37) {
            packets += try parser.append(data.subdata(in:offset..<min(offset+37,data.count)))
        }
        precondition(packets.contains(where: { $0.configuration }))
        precondition(packets.filter { !$0.configuration }.count >= 3)
        for packet in packets { try camera.consume(packet) }
        precondition(camera.error == nil)
        precondition(camera.hasFrame,"Native display layer should accept decoded video samples")
        camera.stop()
        precondition(!camera.hasFrame && camera.error == nil)
        print("PASS: fragmented real FLV → H.264 format/sample buffers → native display queue, clean stop (offscreen; no network).")
    } catch { fatalError(error.localizedDescription) }
}
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-camera-check-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at:file) }
let imports = "import Foundation\nimport AppKit\nimport SwiftUI\nimport AVFoundation\nenum ModelError: LocalizedError { case invalid(String); var errorDescription: String? { switch self { case .invalid(let s): return s } } }\n"
try (imports+parser+decoder+checks).write(to:file,atomically:true,encoding:.utf8)
let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/swift"); process.arguments = [file.path,path]
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)

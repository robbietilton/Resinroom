import Foundation
import Darwin

/// A small bundled arm64 worker reads FBX/STEP. It returns millimetre geometry; no installed CAD app is needed.
enum NativeModelImporter {
    /// `progress` gets what the helper reports on stdout ("progress 0.42" lines). Only FBX reports; STEP can't say.
    static func load(url: URL, helperURL: URL? = nil, timeout: TimeInterval = 65, progress: MeshImporter.Progress? = nil) throws -> Mesh {
        try Task.checkCancellation()
        let override = ProcessInfo.processInfo.environment["RESINROOM_IMPORT_HELPER"].map { URL(fileURLWithPath: $0) }
        let helper = helperURL ?? override ?? Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/resinroom-import")
        guard FileManager.default.isExecutableFile(atPath: helper.path) else {
            throw ModelError.invalid("The FBX/STEP import helper is missing. Rebuild Resinroom with Scripts/build.sh.")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-import-"+UUID().uuidString,isDirectory: true)
        try FileManager.default.createDirectory(at: directory,withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("geometry.stl"), log = directory.appendingPathComponent("import.log")
        FileManager.default.createFile(atPath: log.path,contents: nil)
        let errors = try FileHandle(forWritingTo: log)
        defer { try? errors.close() }
        let process = Process()
        process.executableURL = helper; process.arguments = [url.path,output.path]
        let reports = Pipe()
        process.standardOutput = reports; process.standardError = errors
        let pending = PendingLines()
        reports.fileHandleForReading.readabilityHandler = { handle in
            for line in pending.add(handle.availableData) {
                if line.hasPrefix("progress "), let fraction = Double(line.dropFirst(9)) { progress?(fraction) }
            }
        }
        defer { reports.fileHandleForReading.readabilityHandler = nil }
        try process.run()
        let deadline = ProcessInfo.processInfo.systemUptime+timeout
        while process.isRunning {
            if Task.isCancelled || ProcessInfo.processInfo.systemUptime > deadline {
                kill(process.processIdentifier,SIGKILL); process.waitUntilExit()
                try Task.checkCancellation()
                throw ModelError.invalid("Import exceeded the 65-second limit. Try a simpler model or export an STL from your CAD application.")
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        process.waitUntilExit()
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else {
            let reader = try FileHandle(forReadingFrom: log)
            defer { try? reader.close() }
            let details = String(decoding: (try? reader.read(upToCount: 8192)) ?? Data(),as: UTF8.self).prefix(2000)
            throw ModelError.invalid("Couldn’t import \(url.lastPathComponent). \(details.isEmpty ? "The importer stopped before producing a complete mesh." : String(details))")
        }
        // Reuse the validated STL reader and its triangle/coordinate checks for worker output.
        return try MeshImporter.load(url: output,unit: .millimeters)
    }
}

/// Collects the helper's output into whole lines (a read can end mid-line).
private final class PendingLines: @unchecked Sendable {
    private var buffer = Data(), lock = NSLock()
    func add(_ data: Data) -> [String] {
        lock.lock(); defer { lock.unlock() }
        buffer.append(data)
        guard let end = buffer.lastIndex(of: 10) else { return [] }
        let complete = buffer[..<end]; buffer = Data(buffer[(end + 1)...])
        return String(decoding: complete, as: UTF8.self).split(separator: "\n").map(String.init)
    }
}

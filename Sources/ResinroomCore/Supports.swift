import Foundation
import CoreGraphics
import ImageIO
import simd

/// SLA supports via a separate PrusaSlicer command-line process (kept out of the app binary).
/// Verified on PrusaSlicer 2.9.6 with an asymmetric part: with `--dont-arrange` parts keep their XY position, and its
/// PNG layers are Resinroom's P1 raster rotated 180° (PNG row 0 is +Y, column 0 is +X). `--display-mirror-x` has no effect on them.
public enum PrusaSupports {
    public struct Settings: Sendable, Equatable {
        public var layerHeight: Double
        public var elevation: Double = 5      // mm the part is lifted above the pad
        public var pad = true
        public init(layerHeight: Double) { self.layerHeight = layerHeight }
    }

    /// Binary STL of one object in PrusaSlicer bed coordinates (origin at the plate corner).
    public static func stl(_ object: SceneObject, raster: PlateRaster) -> Data {
        let m = object.transform.matrix, mesh = object.mesh
        let ox = Float(Double(raster.width) * raster.pitchX / 2), oy = Float(Double(raster.height) * raster.pitchY / 2)
        var out = Data(count: 80)
        out.le32(UInt32(mesh.triangleCount))
        for i in stride(from: 0, to: mesh.indices.count, by: 3) {
            for _ in 0..<3 { out.leFloat(0) } // Normal: readers recompute from winding.
            for k in 0..<3 {
                let p = m * SIMD4(mesh.positions[Int(mesh.indices[i + k])], 1)
                out.leFloat(p.x + ox); out.leFloat(p.y + oy); out.leFloat(p.z)
            }
            out.le16(0)
        }
        return out
    }

    public static func arguments(inputs: [URL], output: URL, settings: Settings, raster: PlateRaster, height: Double) -> [String] {
        let w = Double(raster.width) * raster.pitchX, h = Double(raster.height) * raster.pitchY
        func n(_ v: Double) -> String { String(format: "%.4f", v) }
        return ["--printer-technology", "SLA", "--export-sla", "--dont-arrange",
                "--supports-enable", settings.pad ? "--pad-enable" : "--no-pad-enable",
                "--support-object-elevation", n(settings.elevation),
                "--bed-shape", "0x0,\(n(w))x0,\(n(w))x\(n(h)),0x\(n(h))", "--max-print-height", n(height),
                "--display-width", n(w), "--display-height", n(h),
                "--display-pixels-x", String(raster.width), "--display-pixels-y", String(raster.height),
                "--display-orientation", "landscape",
                "--layer-height", n(settings.layerHeight), "--initial-layer-height", n(settings.layerHeight),
                "-o", output.path] + inputs.map(\.path)
    }

    /// Runs PrusaSlicer and returns the `.sl1` it wrote. Progress comes from its "NN% =>" lines.
    public static func run(binary: URL, objects: [SceneObject], settings: Settings, raster: PlateRaster, maxHeight: Double,
                           in directory: URL, progress: @escaping @Sendable (Double) -> Void = { _ in },
                           isCancelled: @escaping @Sendable () -> Bool = { false }) throws -> URL {
        guard FileManager.default.isExecutableFile(atPath: binary.path) else {
            throw ModelError.invalid("The PrusaSlicer support engine was not found at \(binary.path).")
        }
        let inputs = try objects.enumerated().map { i, object -> URL in
            let url = directory.appendingPathComponent("part\(i).stl")
            try stl(object, raster: raster).write(to: url); return url
        }
        let output = directory.appendingPathComponent("supported.sl1")
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments(inputs: inputs, output: output, settings: settings, raster: raster, height: maxHeight)
        let pipe = Pipe(); process.standardOutput = pipe; process.standardError = pipe
        let log = LockedText()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let text = String(decoding: handle.availableData, as: UTF8.self)
            log.append(text)
            for line in text.split(whereSeparator: \.isNewline) {
                if let pct = line.split(separator: "%").first.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }) { progress(pct / 100) }
            }
        }
        try process.run()
        while process.isRunning {
            if isCancelled() { process.terminate(); process.waitUntilExit(); throw CancellationError() }
            Thread.sleep(forTimeInterval: 0.1)
        }
        pipe.fileHandleForReading.readabilityHandler = nil
        guard process.terminationStatus == 0, FileManager.default.fileExists(atPath: output.path) else {
            let tail = log.text.split(whereSeparator: \.isNewline).suffix(3).joined(separator: " ")
            throw ModelError.invalid("PrusaSlicer could not generate supports: \(tail.isEmpty ? "exit \(process.terminationStatus)" : tail)")
        }
        return output
    }
}

final class LockedText: @unchecked Sendable {
    private let lock = NSLock(); private var value = ""
    func append(_ s: String) { lock.lock(); value += s; lock.unlock() }
    var text: String { lock.lock(); defer { lock.unlock() }; return value }
}

/// PrusaSlicer `.sl1` output: ZIP with `config.ini` and one greyscale PNG per layer.
public struct SL1Archive: Sendable {
    public let layerNames: [String]
    public let config: [String: String]
    private let archive: ZipArchive

    public init(url: URL) throws { try self.init(archive: ZipArchive(url: url)) }
    public init(archive: ZipArchive) throws {
        self.archive = archive
        let text = String(decoding: try archive.read("config.ini", limit: 1 << 20), as: UTF8.self)
        var config: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 { config[parts[0]] = parts[1] }
        }
        self.config = config
        let job = config["jobDir"] ?? ""
        let names = archive.names.filter { $0.hasPrefix(job) && $0.hasSuffix(".png") && Int($0.dropFirst(job.count).dropLast(4)) != nil }
        layerNames = names.sorted { Int($0.dropFirst(job.count).dropLast(4))! < Int($1.dropFirst(job.count).dropLast(4))! }
        let expected = (Int(config["numFast"] ?? "") ?? 0) + (Int(config["numSlow"] ?? "") ?? 0)
        guard !layerNames.isEmpty, expected == 0 || expected == layerNames.count else {
            throw ModelError.invalid("The support engine's output has \(layerNames.count) layers but declares \(expected).")
        }
    }

    /// Converts one PNG layer to a P1 layer: rotated 180°, 8-bit grey rounded to the PW0 codec's 16 levels.
    public func layer(_ index: Int, raster: PlateRaster) throws -> EncodedLayer {
        let data = try archive.read(layerNames[index], limit: 256 << 20)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == raster.width, image.height == raster.height else {
            throw ModelError.invalid("Support layer \(index) is not a \(raster.width) × \(raster.height) image.")
        }
        let grey = try Self.greyRows(image)
        var runs: [(level: UInt8, count: Int)] = []
        var lit = 0, minC = Int.max, maxC = -1, minR = Int.max, maxR = -1
        grey.withUnsafeBufferPointer { p in
            for row in 0..<raster.height {
                let base = (raster.height - 1 - row) * raster.width
                for column in 0..<raster.width {
                    let level = UInt8((Int(p[base + raster.width - 1 - column]) + 8) / 17)
                    if let last = runs.last, last.level == level { runs[runs.count - 1].count += 1 } else { runs.append((level, 1)) }
                    if level > 0 { lit += 1; minC = min(minC, column); maxC = max(maxC, column); minR = min(minR, row); maxR = row }
                }
            }
        }
        let bounds = maxC < 0 ? nil : PlateRect(x0: raster.x(column: minC), y0: raster.y(row: minR),
                                                x1: raster.x(column: maxC + 1), y1: raster.y(row: maxR + 1))
        return EncodedLayer(image: PW0.encode(runs: runs), litPixels: lit, bounds: bounds, contours: lit > 0 ? 1 : 0)
    }

    /// Image rows top to bottom (as stored in the PNG) as 8-bit grey. PrusaSlicer writes 8-bit greyscale PNGs;
    /// anything else is refused rather than converted with an unverified orientation.
    static func greyRows(_ image: CGImage) throws -> [UInt8] {
        let w = image.width, h = image.height
        guard image.bitsPerPixel == 8, image.colorSpace?.model == .monochrome, image.bytesPerRow == w,
              let bytes = image.dataProvider?.data as Data?, bytes.count == w * h else {
            throw ModelError.invalid("A support layer is not an 8-bit greyscale image.")
        }
        return [UInt8](bytes)
    }
}

extension PlateExport {
    /// Generates supports and a pad with PrusaSlicer, then writes a P1 file with the template/material settings.
    /// Parts may float: PrusaSlicer lifts every part by `elevation` above its pad.
    public static func exportWithSupports(_ objects: [SceneObject], template: PP1File, material: MaterialProfile? = nil,
                                          prusaSlicer: URL, elevation: Double = 5,
                                          progress: @escaping @Sendable (Double) -> Void = { _ in },
                                          isCancelled: @escaping @Sendable () -> Bool = { false }) throws -> Data {
        guard !objects.isEmpty else { throw ModelError.invalid("There is nothing on the plate to export.") }
        for object in objects {
            let b = object.worldBounds
            guard b.minimum.x >= -BuildPlate.size.x / 2, b.maximum.x <= BuildPlate.size.x / 2,
                  b.minimum.y >= -BuildPlate.size.y / 2, b.maximum.y <= BuildPlate.size.y / 2,
                  Double(b.size.z) + elevation + 2 <= Double(BuildPlate.size.z) else {
                throw ModelError.invalid("“\(object.name)” plus its supports doesn’t fit the build volume.")
            }
        }
        let raster = PlateRaster(machine: template.machine)
        guard let templateThickness = template.layers.last?.thickness else { throw ModelError.invalid("The template has no layers.") }
        let thickness = try material.map { try PP1Writer.LayerSettings(preset: $0).thickness } ?? templateThickness
        var settings = PrusaSupports.Settings(layerHeight: thickness); settings.elevation = elevation
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-supports-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        // PrusaSlicer reports its own percentage; it takes about half the time, layer conversion the rest.
        let sl1 = try SL1Archive(url: PrusaSupports.run(binary: prusaSlicer, objects: objects, settings: settings, raster: raster,
                                                         maxHeight: Double(BuildPlate.size.z), in: directory,
                                                         progress: { progress($0 * 0.5) }, isCancelled: isCancelled))
        let results = LayerResults(count: sl1.layerNames.count), failure = LockedText()
        DispatchQueue.concurrentPerform(iterations: sl1.layerNames.count) { i in
            guard !isCancelled(), failure.text.isEmpty else { return }
            do { results.set(i, try sl1.layer(i, raster: raster)); progress(0.5 + results.fraction * 0.5) }
            catch { failure.append(error.localizedDescription) }
        }
        guard !isCancelled() else { throw CancellationError() }
        guard failure.text.isEmpty else { throw ModelError.invalid(failure.text) }
        let preview = objects.map(\.worldBounds).map { PlateRect(x0: Double($0.minimum.x), y0: Double($0.minimum.y), x1: Double($0.maximum.x), y1: Double($0.maximum.y)) }
        let name = objects.count == 1 ? objects[0].name : "\(objects.count) parts"
        return try PP1Writer.write(PP1Writer.Job(modelName: name, layers: results.layers.map { $0! }, preview: preview, material: material), template: template)
    }
}

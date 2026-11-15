import Foundation

/// Reader for Anycubic Photon P1 `.pp1` print files as exported by Photon Workshop 4.2.1.
/// Structure verified against one known-good export; `scene.slice` and `calc_layer_volumes.data` are not interpreted.
public struct PP1File: Sendable {
    public struct Machine: Decodable, Sendable {
        public let name: String
        public let resolutionX: Int, resolutionY: Int
        public let pixelX: Double, pixelY: Double // µm, as declared; Y is not yet physically verified.
        public let printSize: SIMD3<Double>       // mm
        public let rotateZ: Double
        enum CodingKeys: String, CodingKey {
            case name, res_x, res_y, xy_pixel, xy_pixel_y, print_xsize, print_ysize, print_zsize, rotate_z
        }
        public init(name: String, resolutionX: Int, resolutionY: Int, pixelX: Double, pixelY: Double,
                    printSize: SIMD3<Double>, rotateZ: Double) {
            self.name = name; self.resolutionX = resolutionX; self.resolutionY = resolutionY
            self.pixelX = pixelX; self.pixelY = pixelY; self.printSize = printSize; self.rotateZ = rotateZ
        }
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            resolutionX = try c.decode(Int.self, forKey: .res_x); resolutionY = try c.decode(Int.self, forKey: .res_y)
            pixelX = try c.decode(Double.self, forKey: .xy_pixel)
            pixelY = try c.decodeIfPresent(Double.self, forKey: .xy_pixel_y) ?? pixelX
            printSize = SIMD3(try c.decode(Double.self, forKey: .print_xsize), try c.decode(Double.self, forKey: .print_ysize),
                              try c.decode(Double.self, forKey: .print_zsize))
            rotateZ = try c.decodeIfPresent(Double.self, forKey: .rotate_z) ?? 0
        }
    }
    public struct Layer: Decodable, Sendable, Equatable {
        public let index: Int
        public let height: Double      // mm, bottom of layer
        public let thickness: Double   // mm
        public let exposure: Double    // s
        public let liftHeight: Double  // mm
        public let liftSpeed: Double   // mm/s as declared by Workshop
        enum CodingKeys: String, CodingKey {
            case layer_index, layer_minheight, layer_thickness, exposure_time, zup_height, zup_speed
        }
        public init(index: Int, height: Double, thickness: Double, exposure: Double, liftHeight: Double, liftSpeed: Double) {
            self.index = index; self.height = height; self.thickness = thickness; self.exposure = exposure
            self.liftHeight = liftHeight; self.liftSpeed = liftSpeed
        }
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            index = try c.decode(Int.self, forKey: .layer_index); height = try c.decode(Double.self, forKey: .layer_minheight)
            thickness = try c.decode(Double.self, forKey: .layer_thickness); exposure = try c.decode(Double.self, forKey: .exposure_time)
            liftHeight = try c.decode(Double.self, forKey: .zup_height); liftSpeed = try c.decode(Double.self, forKey: .zup_speed)
        }
    }
    public struct Summary: Decodable, Sendable {
        public let printTime: Double  // s
        public let volume: Double     // ml
        public let weight: Double     // g
        enum CodingKeys: String, CodingKey { case print_time, volume, weight }
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            printTime = try c.decode(Double.self, forKey: .print_time)
            volume = try c.decode(Double.self, forKey: .volume); weight = try c.decode(Double.self, forKey: .weight)
        }
    }

    public let machine: Machine
    public let layers: [Layer]
    public let summary: Summary?
    public let activeResin: String?
    public let softwareVersion: String?
    public let previewNames: [String]
    private let archive: ZipArchive
    private let layerEntries: [String]

    public init(url: URL) throws { try self.init(archive: ZipArchive(url: url)) }

    public init(archive: ZipArchive) throws {
        self.archive = archive
        struct Profile: Decodable {
            struct Extern: Decodable { let active_resins: [String]? }
            let machine_type: Machine
            let machine_extern: Extern?
        }
        struct Controller: Decodable { let count: Int; let paras: [Layer] }
        struct Software: Decodable { let version: String? }
        let profile = try JSONDecoder().decode(Profile.self, from: archive.read("anycubic_photon_resins.pwsp", limit: 16 << 20))
        let controller = try JSONDecoder().decode(Controller.self, from: archive.read("layers_controller.conf", limit: 64 << 20))
        machine = profile.machine_type
        activeResin = profile.machine_extern?.active_resins?.first
        layers = controller.paras
        summary = try? JSONDecoder().decode(Summary.self, from: archive.read("print_info.json", limit: 1 << 20))
        softwareVersion = (try? JSONDecoder().decode(Software.self, from: archive.read("software_info.conf", limit: 1 << 20)))?.version
        previewNames = archive.names.filter { $0.hasPrefix("preview_images/") && $0.hasSuffix(".png") }

        guard machine.resolutionX > 0, machine.resolutionY > 0, machine.resolutionX * machine.resolutionY <= 200_000_000 else {
            throw ModelError.invalid("The print file declares an invalid screen resolution.")
        }
        guard controller.count == layers.count, layers.enumerated().allSatisfy({ $0.offset == $0.element.index }),
              layers.allSatisfy({ $0.thickness > 0 && $0.exposure >= 0 && $0.height.isFinite }) else {
            throw ModelError.invalid("The print file's layer table is inconsistent.")
        }
        let entries = layers.indices.map { i in archive.names.first { $0.hasPrefix("layer_images/layer_\(i).") } }
        guard entries.allSatisfy({ $0 != nil }),
              archive.names.filter({ $0.hasPrefix("layer_images/") }).count == layers.count else {
            throw ModelError.invalid("The print file's layer images don't match its layer table.")
        }
        layerEntries = entries.compactMap { $0 }
    }

    /// Decodes one layer to 8-bit grey (0 = dark, 255 = full exposure). Allocates resolutionX × resolutionY bytes.
    public func layer(_ index: Int) throws -> LayerRaster {
        guard layerEntries.indices.contains(index) else { throw ModelError.invalid("Layer \(index) is out of range.") }
        if layerEntries[index].hasSuffix(".pwszImg") {
            return try PWSZ.rasterize(archive.read(layerEntries[index], limit: 256 << 20), on: PlateRaster(machine: machine))
        }
        return try PW0.decode(archive.read(layerEntries[index], limit: 2 * machine.resolutionX * machine.resolutionY),
                              width: machine.resolutionX, height: machine.resolutionY)
    }
    public func preview(_ name: String) throws -> Data { try archive.read(name, limit: 16 << 20) }
    /// Raw bytes of a metadata entry, for building new files from a known-good template.
    public func entry(_ name: String) throws -> Data { try archive.read(name, limit: 64 << 20) }
    public var entryNames: [String] { archive.names }
}

public struct LayerRaster: Sendable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8] // Row-major, `width` pixels per row.
    /// Basic raster checks only; connectivity/island analysis is a separate operation.
    public var basicIssues: [String] {
        guard pixels.contains(where: { $0 > 0 }) else { return ["Empty layer"] }
        guard width > 0, height > 0 else { return [] }
        let top = pixels.prefix(width).contains { $0 > 0 }
        let bottom = pixels.suffix(width).contains { $0 > 0 }
        let side = (0..<height).contains { pixels[$0*width] > 0 || pixels[$0*width+width-1] > 0 }
        return top || bottom || side ? ["Exposure touches the screen edge"] : []
    }
    public var litPixels: Int { pixels.withUnsafeBufferPointer { p in var n = 0; for v in p where v > 0 { n += 1 }; return n } }
    /// Exposure-weighted pixel count: antialiased edge pixels count by their grey level.
    public var coveredPixels: Double { pixels.withUnsafeBufferPointer { p in var n = 0; for v in p { n += Int(v) }; return Double(n) / 255 } }
    /// Inclusive pixel bounds of exposed pixels, or nil for an empty layer.
    public var litBounds: (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            let row = y * width
            guard let first = (0..<width).first(where: { pixels[row + $0] > 0 }) else { continue }
            let last = (0..<width).last(where: { pixels[row + $0] > 0 })!
            minX = min(minX, first); maxX = max(maxX, last); minY = min(minY, y); maxY = y
        }
        return maxX < 0 ? nil : (minX, minY, maxX, maxY)
    }
    /// A piece of the layer, max-pooled by `factor` like `downsampled`. For showing a zoomed slice sharply.
    public func region(columns: Range<Int>, rows: Range<Int>, factor: Int) -> LayerRaster {
        let c = columns.clamped(to: 0..<width), r = rows.clamped(to: 0..<height), f = max(factor, 1)
        let w = max((c.count + f - 1) / f, 1), h = max((r.count + f - 1) / f, 1)
        var out = [UInt8](repeating: 0, count: w * h)
        for y in r {
            let row = y * width, outRow = ((y - r.lowerBound) / f) * w
            for x in c where pixels[row + x] > out[outRow + (x - c.lowerBound) / f] { out[outRow + (x - c.lowerBound) / f] = pixels[row + x] }
        }
        return LayerRaster(width: w, height: h, pixels: out)
    }
    /// Max-pooled reduction for display, so thin features stay visible. `factor` pixels collapse to one.
    public func downsampled(factor: Int) -> LayerRaster {
        let f = max(factor, 1), w = (width + f - 1) / f, h = (height + f - 1) / f
        var out = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                for y in 0..<height {
                    let row = y * width, outRow = (y / f) * w
                    for x in 0..<width where src[row + x] > dst[outRow + x / f] { dst[outRow + x / f] = src[row + x] }
                }
            }
        }
        return LayerRaster(width: w, height: h, pixels: out)
    }
}

/// Anycubic PW0 run-length layer codec (4-bit grey).
/// Each run starts with a byte: high nibble = grey level. Levels 0x0 and 0xF carry a 12-bit run length
/// (low nibble + next byte); other levels carry a 4-bit run length in the low nibble. Lengths are pixel counts.
public enum PW0 {
    public static func decode(_ data: Data, width: Int, height: Int) throws -> LayerRaster {
        let total = width * height
        var pixels = [UInt8](repeating: 0, count: total)
        var position = 0
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var i = 0
            while i < bytes.count {
                let byte = bytes[i]; i += 1
                let level = byte >> 4
                var run = Int(byte & 0x0f)
                if level == 0 || level == 0xf {
                    guard i < bytes.count else { throw ModelError.invalid("A layer image is truncated.") }
                    run = run << 8 | Int(bytes[i]); i += 1
                }
                guard position + run <= total else { throw ModelError.invalid("A layer image has more pixels than the screen.") }
                if level != 0 { pixels.withUnsafeMutableBufferPointer { _ = $0[position..<(position + run)].update(repeating: level * 17) } }
                position += run
            }
        }
        guard position == total else { throw ModelError.invalid("A layer image has fewer pixels than the screen.") }
        return LayerRaster(width: width, height: height, pixels: pixels)
    }

    /// Encodes 8-bit grey by rounding to 4-bit levels.
    public static func encode(_ pixels: [UInt8]) -> Data {
        var runs: [(level: UInt8, count: Int)] = []
        for pixel in pixels {
            let level = UInt8((Int(pixel) + 8) / 17)
            if let last = runs.last, last.level == level { runs[runs.count - 1].count += 1 } else { runs.append((level, 1)) }
        }
        return encode(runs: runs)
    }

    /// Encodes (4-bit level, pixel count) runs, splitting each at the codec's per-run maximum.
    public static func encode(runs: [(level: UInt8, count: Int)]) -> Data {
        var out = Data()
        for (level, count) in runs {
            let limit = (level == 0 || level == 0xf) ? 0xfff : 0xf
            var remaining = count
            while remaining > 0 {
                let run = min(remaining, limit)
                if limit == 0xfff { out.append(level << 4 | UInt8(run >> 8)); out.append(UInt8(run & 0xff)) }
                else { out.append(level << 4 | UInt8(run)) }
                remaining -= run
            }
        }
        return out
    }
}

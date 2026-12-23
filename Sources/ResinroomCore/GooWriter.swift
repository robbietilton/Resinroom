import Foundation
import CoreGraphics

/// Elegoo `.goo` print files, from Elegoo's published "Goo Format Spec V1.2" (github.com/elegooofficial/GOO), checked
/// against a CHITUBOX export for the Saturn 4 Ultra 16K: big-endian numbers, `V3.0` + `07 00 00 00 "DLP" 00`, each
/// layer's image framed by 0x55 … checksum (NOT of the byte sum between them), and an 11-byte end marker.
/// Phrozen's `.prz` is the same format, without the run type that codes a change from the last value (never written here).
public enum GooWriter {
    /// One printer's fixed facts, as written into the header. From the printer's definition (`file.goo`).
    public struct Printer: Codable, Sendable, Hashable {
        public let name: String
        public let resolutionX: Int, resolutionY: Int
        public let size: SIMD3<Float> // mm
        /// CHITUBOX mirrors the image left to right for this printer and says so in the header.
        public let mirrorX: Bool
        /// Image row 0 is the plate's back (+Y) edge, as in an ordinary picture.
        public let topRowIsBack: Bool

        public init(name: String, resolutionX: Int, resolutionY: Int, size: SIMD3<Float>, mirrorX: Bool, topRowIsBack: Bool) {
            self.name = name; self.resolutionX = resolutionX; self.resolutionY = resolutionY; self.size = size
            self.mirrorX = mirrorX; self.topRowIsBack = topRowIsBack
        }
        public var machine: PP1File.Machine {
            PP1File.Machine(name: name, resolutionX: resolutionX, resolutionY: resolutionY,
                            pixelX: Double(size.x) / Double(resolutionX) * 1000, pixelY: Double(size.y) / Double(resolutionY) * 1000,
                            printSize: SIMD3<Double>(size), rotateZ: 0)
        }
    }

    /// Exposure and motion. A printer's starting values are in its definition (`file.defaults`); these are
    /// CHITUBOX's for the Saturn 4 Ultra 16K, which tilts its vat to release, so the lift fields hold placeholders.
    public struct Settings: Codable, Sendable, Hashable {
        public var thickness = 0.05, exposure = 2.3, bottomExposure = 32.0
        public var bottomLayers = 5, transitionLayers = 10
        public var waitAfterRetract = 1.2
        public var liftDistance = 0.05, liftSpeed = 0.05, retractDistance = 0.05, retractSpeed = 0.05
        /// Printers that lift in two stages (Mars 4 Ultra, Saturn 3 Ultra: slow off the film, then fast; fast back
        /// down, then slow): the second stage. None on printers that tilt their vat.
        public var secondLiftDistance: Double?, secondLiftSpeed: Double?, secondRetractDistance: Double?, secondRetractSpeed: Double?
        public var profileName = "Default"
        public init() {}
        var secondStage: [Double] {
            [secondLiftDistance ?? 0, secondLiftSpeed ?? 0, secondRetractDistance ?? 0, secondRetractSpeed ?? 0]
        }

        /// Bottom layers, then `transitionLayers` stepping evenly down to the normal exposure.
        public func exposure(layer i: Int) -> Double {
            if i < bottomLayers { return bottomExposure }
            let step = i - bottomLayers + 1
            guard step <= transitionLayers else { return exposure }
            return bottomExposure - Double(step) * (bottomExposure - exposure) / Double(transitionLayers + 1)
        }
    }

    public static let magic = Data([0x07, 0x00, 0x00, 0x00, 0x44, 0x4C, 0x50, 0x00])
    public static let ending = Data([0x00, 0x00, 0x00]) + magic
    static let delimiter = Data([0x0D, 0x0A])

    /// `layers` are PW0-encoded on `printer.machine`'s raster (row 0 = front, column 0 = left, as the slicer makes them).
    public static func write(layers: [EncodedLayer], preview: [PlateRect], printer: Printer, settings: Settings,
                             created: Date = Date()) throws -> Data {
        guard !layers.isEmpty else { throw ModelError.invalid("A print needs at least one layer.") }
        let machine = printer.machine, pixelArea = machine.pixelX * machine.pixelY / 1_000_000
        let volume = layers.reduce(0) { $0 + Double($1.litPixels) * pixelArea * settings.thickness } // mm³
        let time = layers.indices.reduce(0.0) { $0 + settings.exposure(layer: $1) + settings.waitAfterRetract + 2 }

        var out = Data()
        out.text("V3.0", 4); out.append(magic)
        out.text("Resinroom", 32); out.text("1.0", 24)
        let stamp = DateFormatter(); stamp.locale = Locale(identifier: "en_US_POSIX"); stamp.dateFormat = "yyyy-MM-dd HH:mm:ss"
        out.text(stamp.string(from: created), 24)
        out.text(printer.name, 32); out.text(printer.name, 32); out.text(settings.profileName, 32)
        out.be16(4); out.be16(3); out.be16(0) // Antialiasing, grey and blur levels: informational.
        out.append(preview565(preview, plate: printer.size, width: 116, height: 116)); out.append(delimiter)
        out.append(preview565(preview, plate: printer.size, width: 290, height: 290)); out.append(delimiter)
        out.be32(UInt32(layers.count)); out.be16(UInt16(printer.resolutionX)); out.be16(UInt16(printer.resolutionY))
        out.append(printer.mirrorX ? 1 : 0); out.append(0)
        for v in [Double(printer.size.x), Double(printer.size.y), Double(printer.size.z), settings.thickness, settings.exposure] { out.beFloat(v) }
        out.append(1) // Waits are fixed times, not "turn off" times.
        // Turn-off time; bottom waits before lift, after lift, after retract; the same for normal layers; bottom exposure.
        for v in [0, 0, 0, settings.waitAfterRetract, 0, 0, settings.waitAfterRetract, settings.bottomExposure] { out.beFloat(v) }
        out.be32(UInt32(settings.bottomLayers))
        let motion = [settings.liftDistance, settings.liftSpeed, settings.liftDistance, settings.liftSpeed,       // bottom, normal lift
                      settings.retractDistance, settings.retractSpeed, settings.retractDistance, settings.retractSpeed] // bottom, normal retract
        // Second-stage lift (bottom, normal) and retract (bottom, normal); zero for tilting printers.
        let second = settings.secondStage
        for v in motion + [second[0], second[1], second[0], second[1], second[2], second[3], second[2], second[3]] { out.beFloat(v) }
        out.be16(255); out.be16(255); out.append(0) // Full light power; the header's settings, not per-layer ones.
        out.be32(UInt32(time.rounded())); out.beFloat(volume); out.beFloat(volume * 1.1 / 1000); out.beFloat(0); out.text("$", 8)
        out.be32(UInt32(out.count + 4 + 1 + 2)) // Layer content starts right after this field, the grey flag and transitions.
        out.append(1); out.be16(UInt16(settings.transitionLayers))

        for (i, layer) in layers.enumerated() {
            let top = Double(i + 1) * settings.thickness
            out.be16(0); out.beFloat(top); out.beFloat(top); out.beFloat(settings.exposure(layer: i))
            let second = settings.secondStage
            for v in [0, 0, 0, settings.waitAfterRetract, settings.liftDistance, settings.liftSpeed, second[0], second[1],
                      settings.retractDistance, settings.retractSpeed, second[2], second[3]] { out.beFloat(v) }
            out.be16(255); out.append(delimiter)
            let image = try encode(layer.image, printer: printer)
            out.be32(UInt32(image.count)); out.append(image); out.append(delimiter)
        }
        out.append(ending)
        return out
    }

    /// Re-encodes one PW0 layer as GOO run-lengths, turned to the printer's image orientation.
    static func encode(_ pw0: Data, printer: Printer) throws -> Data {
        let width = printer.resolutionX, height = printer.resolutionY
        var rows: [[(UInt8, Int)]] = []; rows.reserveCapacity(height)
        var row: [(UInt8, Int)] = [], filled = 0
        for (level, count) in try PW0.runs(pw0) {
            var left = count
            while left > 0 {
                let n = min(left, width - filled)
                row.append((level, n)); filled += n; left -= n
                if filled == width { rows.append(row); row = []; filled = 0 }
            }
        }
        guard rows.count == height, filled == 0 else { throw ModelError.invalid("A layer image doesn’t fill the screen.") }
        if printer.topRowIsBack { rows.reverse() } // Slicer row 0 is the front.
        var body = Data(), last: (value: UInt8, count: Int)?
        func flush() {
            guard let run = last else { return }
            var left = run.count
            while left > 0 { let n = min(left, (1 << 28) - 1); chunk(run.value, n, into: &body); left -= n }
        }
        for r in rows {
            for (level, count) in printer.mirrorX ? r.reversed() : r {
                let value = level * 17 // 4-bit level to 0…255.
                if last?.value == value { last!.count += count } else { flush(); last = (value, count) }
            }
        }
        flush()
        let sum = body.reduce(UInt8(0)) { $0 &+ $1 }
        return Data([0x55]) + body + Data([~sum])
    }

    /// One run: type in bits 7–6 (0 off, 1 grey with its value next, 3 full), length-byte count in bits 5–4,
    /// the low four bits of the length in bits 3–0, then the higher length bits, most significant first.
    static func chunk(_ value: UInt8, _ count: Int, into out: inout Data) {
        let type: UInt8 = value == 0 ? 0 : value == 255 ? 3 : 1
        let extra = count < 1 << 4 ? 0 : count < 1 << 12 ? 1 : count < 1 << 20 ? 2 : 3
        out.append(type << 6 | UInt8(extra) << 4 | UInt8(count & 0xF))
        if type == 1 { out.append(value) }
        for k in stride(from: extra - 1, through: 0, by: -1) { out.append(UInt8((count >> (4 + 8 * k)) & 0xFF)) }
    }

    /// Decodes one layer's image data (with its 0x55 and checksum) to (value, count) runs, checking the checksum.
    public static func runs(_ data: Data) throws -> [(value: UInt8, count: Int)] {
        let bytes = [UInt8](data)
        guard bytes.count >= 2, bytes[0] == 0x55 else { throw ModelError.invalid("A GOO layer doesn’t start with 0x55.") }
        let body = bytes[1..<(bytes.count - 1)]
        guard ~body.reduce(UInt8(0), { $0 &+ $1 }) == bytes[bytes.count - 1] else { throw ModelError.invalid("A GOO layer’s checksum is wrong.") }
        var out: [(UInt8, Int)] = [], i = body.startIndex, previous: UInt8 = 0
        func next() throws -> UInt8 {
            guard i < body.endIndex else { throw ModelError.invalid("A GOO layer is truncated.") }
            defer { i += 1 }; return body[i]
        }
        while i < body.endIndex {
            let b0 = try next(), type = b0 >> 6, length = Int(b0 >> 4 & 3)
            var value: UInt8, count: Int
            if type == 2 { // Change from the previous value, by the low four bits.
                count = length & 1 == 1 ? Int(try next()) : 1
                let diff = b0 & 0xF
                value = length & 2 == 0 ? previous &+ diff : previous &- diff
            } else {
                value = type == 0 ? 0 : type == 3 ? 255 : try next()
                count = Int(b0 & 0xF)
                for k in stride(from: length - 1, through: 0, by: -1) { count |= Int(try next()) << (4 + 8 * k) }
            }
            out.append((value, count)); previous = value
        }
        return out
    }

    /// Reads a written file back: header markers, every layer's framing and checksum, and that each image fills the
    /// screen exactly. Returns the layer count.
    @discardableResult
    public static func verify(_ data: Data, printer: Printer) throws -> Int {
        let bytes = [UInt8](data)
        func u32(_ at: Int) throws -> Int {
            guard at + 4 <= bytes.count else { throw ModelError.invalid("The print file is truncated.") }
            return bytes[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }
        }
        guard bytes.count > 0x200, Array(bytes[0..<4]) == Array("V3.0".utf8), Data(bytes[4..<12]) == magic,
              Data(bytes.suffix(ending.count)) == ending else { throw ModelError.invalid("The print file’s header or ending is wrong.") }
        let previews = 0xC2 + 2 * 116 * 116 + 2 + 2 * 290 * 290 + 2
        let count = try u32(previews)
        var at = try u32(previews + 4 + 2 + 2 + 1 + 1 + 5 * 4 + 1 + 8 * 4 + 4 + 16 * 4 + 2 + 2 + 1 + 4 + 3 * 4 + 8)
        for _ in 0..<count {
            at += 2 + 15 * 4 + 2
            guard at + 2 <= bytes.count, bytes[at] == 0x0D, bytes[at + 1] == 0x0A else { throw ModelError.invalid("A layer’s settings are out of place.") }
            let size = try u32(at + 2); at += 6
            guard at + size + 2 <= bytes.count else { throw ModelError.invalid("The print file is truncated.") }
            let pixels = try runs(Data(bytes[at..<at + size])).reduce(0) { $0 + $1.count }
            guard pixels == printer.resolutionX * printer.resolutionY else { throw ModelError.invalid("A layer image doesn’t fill the screen.") }
            at += size + 2
        }
        guard at + ending.count == bytes.count else { throw ModelError.invalid("The print file has unexpected data at the end.") }
        return count
    }

    /// Top view of the plate with the parts' outlines, as 16-bit RGB565 (big-endian).
    static func preview565(_ rects: [PlateRect], plate: SIMD3<Float>, width: Int, height: Int) -> Data {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return Data(count: 2 * width * height)
        }
        let plateX = Double(plate.x), plateY = Double(plate.y)
        let scale = 0.9 * min(Double(width) / plateX, Double(height) / plateY)
        context.setFillColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2); context.scaleBy(x: scale, y: scale)
        context.setFillColor(red: 0.25, green: 0.26, blue: 0.28, alpha: 1)
        context.fill(CGRect(x: -plateX / 2, y: -plateY / 2, width: plateX, height: plateY))
        context.setFillColor(red: 0.85, green: 0.86, blue: 0.88, alpha: 1)
        for r in rects { context.fill(CGRect(x: r.x0, y: r.y0, width: r.x1 - r.x0, height: r.y1 - r.y0)) }
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return Data(count: 2 * width * height) }
        var out = Data(capacity: 2 * width * height)
        for y in 0..<height { // CGContext row 0 is the top of the picture.
            for x in 0..<width {
                let p = pixels + (y * width + x) * 4
                let v = UInt16(p[0] >> 3) << 11 | UInt16(p[1] >> 2) << 5 | UInt16(p[2] >> 3)
                out.be16(v)
            }
        }
        return out
    }
}

extension PW0 {
    /// The (4-bit level, pixel count) runs of a PW0 layer, without expanding it to pixels.
    public static func runs(_ data: Data) throws -> [(level: UInt8, count: Int)] {
        var out: [(UInt8, Int)] = []
        var i = data.startIndex
        while i < data.endIndex {
            let byte = data[i]; i += 1
            let level = byte >> 4
            var run = Int(byte & 0x0f)
            if level == 0 || level == 0xf {
                guard i < data.endIndex else { throw ModelError.invalid("A layer image is truncated.") }
                run = run << 8 | Int(data[i]); i += 1
            }
            if let last = out.last, last.0 == level { out[out.count - 1].1 += run } else { out.append((level, run)) }
        }
        return out
    }
}

extension Data {
    mutating func be16(_ v: UInt16) { append(UInt8(v >> 8)); append(UInt8(v & 0xFF)) }
    mutating func be32(_ v: UInt32) { for s in [24, 16, 8, 0] { append(UInt8((v >> UInt32(s)) & 0xFF)) } }
    mutating func beFloat(_ v: Double) { be32(Float(v).bitPattern) }
    /// Fixed-width text, cut or zero-padded to `length` bytes.
    mutating func text(_ s: String, _ length: Int) {
        let bytes = Array(s.utf8.prefix(length)); append(contentsOf: bytes); append(Data(count: length - bytes.count))
    }
}

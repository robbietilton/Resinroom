import Foundation

/// CHITUBOX `.ctb` print files, version 4 and unencrypted: what CHITUBOX 1.9 wrote, the version Phrozen names for the
/// Sonic Mega 8K and Mighty 8K. Layout from the open-source UVtools reader's description of the format; nothing here
/// uses CHITUBOX's later encryption, so newer printers that insist on it will refuse these files.
///
/// All little-endian: header (112 bytes), large and small RGB15 run-length previews, print settings (60), slicer
/// settings (76) and the machine name, the format's notice (320), version 4 settings (464), a table of layers (36 bytes
/// each), then each layer: its settings again with motion (84 bytes) and its image as 7-bit grey runs (the same coding
/// as the HALOT Mage family's, see `CXDLPWriter.greyRun`). The layer key is 0: layers are not scrambled.
public enum CTBWriter {
    public struct Printer: Codable, Sendable, Hashable {
        /// CHITUBOX's machine name for it, written into the file.
        public let model: String
        public let resolutionX: Int, resolutionY: Int
        public let size: SIMD3<Float> // mm
        /// CHITUBOX's "Mirror" setting for this printer (its projection type 1): the image is mirrored left to right.
        public let mirrorX: Bool
        /// Image row 0 is the plate's back (+Y) edge.
        public let topRowIsBack: Bool

        public init(model: String, resolutionX: Int, resolutionY: Int, size: SIMD3<Float>, mirrorX: Bool, topRowIsBack: Bool) {
            self.model = model; self.resolutionX = resolutionX; self.resolutionY = resolutionY; self.size = size
            self.mirrorX = mirrorX; self.topRowIsBack = topRowIsBack
        }
        public var machine: PP1File.Machine {
            PP1File.Machine(name: model, resolutionX: resolutionX, resolutionY: resolutionY,
                            pixelX: Double(size.x) / Double(resolutionX) * 1000, pixelY: Double(size.y) / Double(resolutionY) * 1000,
                            printSize: SIMD3<Double>(size), rotateZ: 0)
        }
        /// For the layer encoder, which works the same way.
        var cxdlp: CXDLPWriter.Printer {
            CXDLPWriter.Printer(model: model, resolutionX: resolutionX, resolutionY: resolutionY, size: size, encoding: .runs,
                                mirrorX: mirrorX, topRowIsBack: topRowIsBack)
        }
    }

    /// Exposure and motion; a printer's starting values are in its definition (`file.defaults`). mm, mm/min, seconds.
    public struct Settings: Codable, Sendable, Hashable {
        public var thickness = 0.05, exposure = 2.0, bottomExposure = 30.0
        public var bottomLayers = 6, transitionLayers = 6
        public var bottomLiftHeight = 8.0, bottomLiftSpeed = 60.0, liftHeight = 8.0, liftSpeed = 60.0
        public var bottomRetractSpeed = 150.0, retractSpeed = 150.0
        /// Rest after the plate comes back down, before the exposure.
        public var restAfterRetract = 2.0
        public init() {}

        public func exposure(layer i: Int) -> Double {
            if i < bottomLayers { return bottomExposure }
            let step = i - bottomLayers + 1
            guard step <= transitionLayers else { return exposure }
            return bottomExposure - Double(step) * (bottomExposure - exposure) / Double(transitionLayers + 1)
        }
    }

    static let magic: UInt32 = 0x12FD_0106
    static let notice = "Layout and record format for the ctb and cbddlp file types are the copyrighted programs or codes of CBD Technology (China) Inc..The Customer or User shall not in any manner reproduce, distribute, modify, decompile, disassemble, decrypt, extract, reverse engineer, lease, assign, or sublicense the said programs or codes."

    /// `layers` are PW0-encoded on `printer.machine`'s raster (row 0 = front, column 0 = left, as the slicer makes them).
    public static func write(layers: [EncodedLayer], preview: [PlateRect], printer: Printer, settings s: Settings,
                             created: Date = Date()) throws -> Data {
        guard !layers.isEmpty else { throw ModelError.invalid("A print needs at least one layer.") }
        let encoder = printer.cxdlp
        let images = try Parallel.map(count: layers.count) { try CXDLPWriter.encode(layers[$0].image, printer: encoder) }
        let n = images.count, machine = printer.machine, pixelArea = machine.pixelX * machine.pixelY / 1_000_000
        let volume = layers.reduce(0) { $0 + Double($1.litPixels) * pixelArea * s.thickness } / 1000 // ml
        let time = (0..<n).reduce(0.0) { t, i in
            let bottom = i < s.bottomLayers
            let lift = bottom ? s.bottomLiftHeight : s.liftHeight
            return t + s.exposure(layer: i) + s.restAfterRetract
                + lift / max(bottom ? s.bottomLiftSpeed : s.liftSpeed, 1) * 60 + lift / max(bottom ? s.bottomRetractSpeed : s.retractSpeed, 1) * 60
        }

        let large = previewBlock(preview, printer: printer, width: 400, height: 300, at: 112)
        let small = previewBlock(preview, printer: printer, width: 200, height: 125, at: 112 + large.count)
        let settingsAt = 112 + large.count + small.count
        let slicerAt = settingsAt + 60
        let name = Data(printer.model.utf8)
        let noticeAt = slicerAt + 76 + name.count
        let v4At = noticeAt + notice.utf8.count
        let tableAt = v4At + 464

        var out = Data()
        out.le32(magic); out.le32(4)
        for v in [printer.size.x, printer.size.y, printer.size.z] { out.leFloat(v) }
        out.le32(0); out.le32(0)
        for v: Double in [Double(n) * s.thickness, s.thickness, s.exposure, s.bottomExposure, 0] { out.leFloat(Float(v)) } // Light-off: rests instead.
        for v in [s.bottomLayers, printer.resolutionX, printer.resolutionY, 112, tableAt, n, 112 + large.count,
                  Int(time.rounded()), printer.mirrorX ? 1 : 0, settingsAt, 60, 1] { out.le32(UInt32(v)) }
        out.le16(255); out.le16(255) // Light power, normal and bottom.
        out.le32(0) // Layer key: not scrambled.
        out.le32(UInt32(slicerAt)); out.le32(76)
        out.append(large); out.append(small)

        for v in [s.bottomLiftHeight, s.bottomLiftSpeed, s.liftHeight, s.liftSpeed, s.retractSpeed, volume, volume * 1.1, 0, 0, 0] {
            out.leFloat(Float(v))
        }
        out.le32(UInt32(s.bottomLayers)); out.append(Data(count: 16))

        for _ in 0..<7 { out.leFloat(0) } // Second-stage lift and retract, rest after lift: none.
        out.le32(UInt32(slicerAt + 76)); out.le32(UInt32(name.count))
        out.append(contentsOf: [0x0F, 0, 0, 0x40]) // Anti-aliasing flag; per-layer settings, version 4.
        out.le32(UInt32(created.timeIntervalSince1970 / 60)); out.le32(1); out.le32(0x0109_0000) // CHITUBOX 1.9.0.
        out.leFloat(Float(s.restAfterRetract)); out.leFloat(0); out.le32(UInt32(s.transitionLayers))
        out.le32(UInt32(v4At)); out.le32(0); out.le32(0)
        out.append(name)
        out.append(Data(notice.utf8))

        out.leFloat(Float(s.bottomRetractSpeed)); out.leFloat(0); out.le32(0); out.leFloat(4); out.le32(0); out.leFloat(4)
        out.leFloat(Float(s.restAfterRetract)); out.leFloat(0); out.leFloat(0); out.leFloat(0); out.leFloat(0); out.le32(0)
        out.le32(5); out.le32(UInt32(n - 1)); out.append(Data(count: 16))
        out.le32(UInt32(noticeAt)); out.le32(UInt32(notice.utf8.count)); out.le32(0)
        out.append(Data(count: 380))

        // The table, then each layer's own copy of its entry with motion, and its image.
        func entry(_ i: Int, address: Int) -> Data {
            var e = Data()
            e.leFloat(Float(Double(i + 1) * s.thickness)); e.leFloat(Float(s.exposure(layer: i))); e.leFloat(0)
            for v in [address, images[i].count, 0, 84, 0, 0] { e.le32(UInt32(v)) }
            return e
        }
        var address = tableAt + 36 * n
        var addresses: [Int] = []
        for i in 0..<n { addresses.append(address + 84); out.append(entry(i, address: address + 84)); address += 84 + images[i].count }
        for i in 0..<n {
            let bottom = i < s.bottomLayers
            out.append(entry(i, address: addresses[i]))
            out.le32(UInt32(84 + images[i].count))
            for v in [bottom ? s.bottomLiftHeight : s.liftHeight, bottom ? s.bottomLiftSpeed : s.liftSpeed, 0, 0,
                      bottom ? s.bottomRetractSpeed : s.retractSpeed, 0, 0, 0, 0, s.restAfterRetract, 255] { out.leFloat(Float(v)) }
            out.append(images[i])
        }
        return out
    }

    /// Width, height, where the image starts and its length, four zeros, then the image.
    static func previewBlock(_ rects: [PlateRect], printer: Printer, width: Int, height: Int, at offset: Int) -> Data {
        let image = CXDLPWriter.rgb15Runs(GooWriter.preview565(rects, plate: printer.size, width: width, height: height))
        var out = Data()
        for v in [width, height, offset + 32, image.count, 0, 0, 0, 0] { out.le32(UInt32(v)) }
        out.append(image)
        return out
    }

    // MARK: Reading back

    public struct Contents: Sendable {
        public var version: Int
        public var resolution: (x: Int, y: Int)
        public var model: String
        /// Each layer's table entry (36 bytes), its own copy with motion (84) and its image.
        public var table: [Data], layerSettings: [Data], layers: [Data]
        public var settings: Data, slicer: Data
    }

    /// Reads a written file back, checking where everything points.
    public static func read(_ data: Data) throws -> Contents {
        let b = [UInt8](data)
        func u32(_ o: Int) throws -> Int {
            guard o >= 0, o + 4 <= b.count else { throw ModelError.invalid("The print file is truncated.") }
            return Int(b[o]) | Int(b[o + 1]) << 8 | Int(b[o + 2]) << 16 | Int(b[o + 3]) << 24
        }
        func slice(_ o: Int, _ n: Int) throws -> Data {
            guard o >= 0, n >= 0, o + n <= b.count else { throw ModelError.invalid("The print file is truncated.") }
            return Data(b[o..<(o + n)])
        }
        guard try u32(0) == Int(magic) else { throw ModelError.invalid("This isn’t an unencrypted CHITUBOX version 4 file.") }
        guard try u32(0x64) == 0 else { throw ModelError.invalid("The print file’s layers are scrambled.") }
        let tableAt = try u32(0x40), n = try u32(0x44), settingsAt = try u32(0x54), slicerAt = try u32(0x68)
        let model = String(decoding: try slice(try u32(slicerAt + 28), try u32(slicerAt + 32)), as: UTF8.self)
        var table: [Data] = [], own: [Data] = [], layers: [Data] = []
        for i in 0..<n {
            let e = try slice(tableAt + 36 * i, 36)
            let address = try u32(tableAt + 36 * i + 12), size = try u32(tableAt + 36 * i + 16)
            table.append(e); own.append(try slice(address - 84, 84)); layers.append(try slice(address, size))
        }
        return Contents(version: try u32(4), resolution: (try u32(0x34), try u32(0x38)), model: model,
                        table: table, layerSettings: own, layers: layers,
                        settings: try slice(settingsAt, 60), slicer: try slice(slicerAt, 76))
    }

    /// Reads a written file back and decodes every layer: each must fill the screen exactly. Returns the layer count.
    @discardableResult
    public static func verify(_ data: Data, printer: Printer) throws -> Int {
        let contents = try read(data)
        guard contents.model == printer.model, contents.resolution == (printer.resolutionX, printer.resolutionY) else {
            throw ModelError.invalid("The print file is for a different printer.")
        }
        for i in contents.layers.indices where contents.layerSettings[i].prefix(36) != contents.table[i] {
            throw ModelError.invalid("Layer \(i + 1)’s settings don’t match the table.")
        }
        let encoder = printer.cxdlp
        _ = try Parallel.map(count: contents.layers.count) { _ = try CXDLPWriter.pixels(contents.layers[$0], printer: encoder) }
        return contents.layers.count
    }
}

import Foundation

/// Creality HALOT print files: `.cxdlp` (version 3: HALOT-ONE Plus, ONE Pro) and `.cxdlpv4` (version 4: Mage, Mage Pro,
/// Mage S, X1, X1 Max, X1 Neo). Worked out from CHITUBOX exports of the same model for all eight printers, each read
/// back exactly to its end with its checksum, with field meanings from the open-source ResinDeck and UVtools readers.
///
/// Version 4: a big-endian lead-in (`CXSW3DV2`, version, model code), then little-endian: header, two RGB15 run-length
/// previews, print settings, slicer settings, a table of layers, the layers (each a 44-byte motion block and its image),
/// and a CRC-32 (register starting at 0, no final inversion) stored big-endian at the end. Four image encodings:
///   - `runs` (Mage family): 7-bit grey runs that carry on across rows;
///   - `pairs` (X1): two 3-bit greys per code, repeated, within a row;
///   - `grey6` (X1 Max) and `grey7` (X1 Neo): one grey per code, repeated, within a row.
/// Version 3 is all big-endian with raw RGB565 previews, settings as text and whole numbers, and each layer as vertical
/// lines of lit pixels, column by column.
public enum CXDLPWriter {
    /// One printer's fixed facts. From the printer's definition (`file.cxdlp`).
    public struct Printer: Codable, Sendable, Hashable {
        public enum Encoding: String, Codable, Sendable { case columns, runs, pairs, grey6, grey7 }
        /// The model code the printer checks, e.g. "R009" for the X1.
        public let model: String
        public let resolutionX: Int, resolutionY: Int
        public let size: SIMD3<Float> // mm
        public let encoding: Encoding
        /// CHITUBOX mirrors the image left to right for this printer (its "projection type" 1).
        public let mirrorX: Bool
        /// Image row 0 is the plate's back (+Y) edge.
        public let topRowIsBack: Bool
        /// Version 4: the print settings' last 16 bytes as CHITUBOX writes them for this printer (hex); zeros if absent.
        public let settingsTail: String?

        public init(model: String, resolutionX: Int, resolutionY: Int, size: SIMD3<Float>, encoding: Encoding,
                    mirrorX: Bool, topRowIsBack: Bool, settingsTail: String? = nil) {
            self.model = model; self.resolutionX = resolutionX; self.resolutionY = resolutionY; self.size = size
            self.encoding = encoding; self.mirrorX = mirrorX; self.topRowIsBack = topRowIsBack; self.settingsTail = settingsTail
        }
        public var version: Int { encoding == .columns ? 3 : 4 }
        public var machine: PP1File.Machine {
            PP1File.Machine(name: model, resolutionX: resolutionX, resolutionY: resolutionY,
                            pixelX: Double(size.x) / Double(resolutionX) * 1000, pixelY: Double(size.y) / Double(resolutionY) * 1000,
                            printSize: SIMD3<Double>(size), rotateZ: 0)
        }
    }

    /// Exposure and motion. A printer's starting values are CHITUBOX's, in its definition (`file.defaults`).
    public struct Settings: Codable, Sendable, Hashable {
        public var thickness = 0.05, exposure = 2.0, bottomExposure = 30.0
        public var bottomLayers = 4
        /// Version 4 only: layers after the bottom ones stepping evenly down to the normal exposure.
        public var transitionLayers = 0
        /// Rest before each normal layer's exposure (s). Bottom layers have none.
        public var lightOff = 4.0
        /// mm and mm/min.
        public var bottomLiftHeight = 6.0, bottomLiftSpeed = 60.0, liftHeight = 8.0, liftSpeed = 300.0, retractSpeed = 60.0
        public init() {}

        public func exposure(layer i: Int) -> Double {
            if i < bottomLayers { return bottomExposure }
            let step = i - bottomLayers + 1
            guard step <= transitionLayers else { return exposure }
            return bottomExposure - Double(step) * (bottomExposure - exposure) / Double(transitionLayers + 1)
        }
    }

    static let magic = Data("CXSW3DV2\0".utf8)
    static let newline = Data([0x0D, 0x0A])

    /// `layers` are PW0-encoded on `printer.machine`'s raster (row 0 = front, column 0 = left, as the slicer makes them).
    public static func write(layers: [EncodedLayer], preview: [PlateRect], printer: Printer, settings: Settings) throws -> Data {
        guard !layers.isEmpty else { throw ModelError.invalid("A print needs at least one layer.") }
        let images = try Parallel.map(count: layers.count) { try encode(layers[$0].image, printer: printer) }
        let machine = printer.machine, pixelArea = machine.pixelX * machine.pixelY / 1_000_000
        let areas = layers.map { Double($0.litPixels) * pixelArea } // mm²
        var out = printer.version == 3
            ? version3(images: images, areas: areas, preview: preview, printer: printer, settings: settings)
            : version4(images: images, areas: areas, preview: preview, printer: printer, settings: settings)
        out.be32(crc(out))
        return out
    }

    private static func leadIn(version: UInt16, printer: Printer) -> Data {
        var out = Data()
        out.be32(UInt32(magic.count)); out.append(magic); out.be16(version)
        let model = Data((printer.model + "\0").utf8)
        out.be32(UInt32(model.count)); out.append(model)
        return out
    }

    private static func version4(images: [Data], areas: [Double], preview: [PlateRect], printer: Printer, settings s: Settings) -> Data {
        let n = images.count
        var out = leadIn(version: 4, printer: printer)
        let smallAt = out.count + 80
        let small = previewBlock(preview, printer: printer, side: 120, at: smallAt)
        let largeAt = smallAt + small.count
        let large = previewBlock(preview, printer: printer, side: 300, at: largeAt)
        let settingsAt = largeAt + large.count, slicerAt = settingsAt + 68, tableAt = slicerAt + 76
        let volume = areas.reduce(0) { $0 + $1 * s.thickness } / 1000 // ml
        let time = (0..<n).reduce(0.0) { t, i in
            let bottom = i < s.bottomLayers
            let (lift, speed) = bottom ? (s.bottomLiftHeight, s.bottomLiftSpeed) : (s.liftHeight, s.liftSpeed)
            return t + s.exposure(layer: i) + (bottom ? 0 : s.lightOff) + lift / max(speed, 1) * 60 + lift / max(s.retractSpeed, 1) * 60
        }

        out.le16(UInt16(printer.resolutionX)); out.le16(UInt16(printer.resolutionY))
        for v in [printer.size.x, printer.size.y, printer.size.z, Float(Double(n) * s.thickness), Float(s.thickness)] { out.leFloat(v) }
        for v in [s.bottomLayers, smallAt, tableAt, n, largeAt, Int(time.rounded()), 0, settingsAt, 68, 4] { out.le32(UInt32(v)) }
        out.le16(255); out.le16(255) // Light power, bottom and normal.
        out.le32(0); out.le32(UInt32(slicerAt)); out.le32(76)
        out.append(small); out.append(large)

        for v in [s.bottomLiftHeight, s.bottomLiftSpeed, s.liftHeight, s.liftSpeed, s.retractSpeed, volume, volume * 1.1, 0, 0, s.lightOff] {
            out.leFloat(Float(v))
        }
        out.le32(UInt32(s.bottomLayers)); out.leFloat(Float(s.exposure)); out.leFloat(Float(s.bottomExposure))
        let tail = printer.settingsTail.flatMap(Data.init(hex:)) ?? Data()
        out.append(tail.prefix(16)); out.append(Data(count: 16 - min(16, tail.count)))

        out.append(Data(count: 36)); out.le32(4); out.append(Data(count: 16))
        out.leFloat(Float(s.bottomExposure)); out.leFloat(Float(s.exposure)); out.le32(UInt32(s.transitionLayers))
        out.append(Data(count: 8))

        var address = tableAt + 40 * n
        for i in 0..<n {
            out.leFloat(Float(Double(i + 1) * s.thickness)); out.leFloat(Float(s.exposure(layer: i)))
            out.leFloat(Float(i < s.bottomLayers ? 0 : s.lightOff))
            for v in [address, 44 + images[i].count, 0, 0, Int(areas[i]), 0, 0] { out.le32(UInt32(v)) }
            address += 44 + images[i].count
        }
        for i in 0..<n {
            let bottom = i < s.bottomLayers
            for v in [bottom ? s.bottomLiftHeight : s.liftHeight, bottom ? s.bottomLiftSpeed : s.liftSpeed, 0, 0, s.retractSpeed,
                      0, 0, 0, 0, 0, 255] { out.leFloat(Float(v)) }
            out.append(images[i])
        }
        return out
    }

    private static func version3(images: [Data], areas: [Double], preview: [PlateRect], printer: Printer, settings s: Settings) -> Data {
        var out = leadIn(version: 3, printer: printer)
        out.be16(UInt16(images.count)); out.be16(UInt16(printer.resolutionX)); out.be16(UInt16(printer.resolutionY))
        out.append(Data(count: 64))
        for side in [116, 290, 290] {
            out.append(GooWriter.preview565(preview, plate: printer.size, width: side, height: side)); out.append(newline)
        }
        for v in [printer.size.x, printer.size.y, Float(s.thickness)] {
            let text = Data(String(format: "%.6f", Double(v)).utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] })
            out.be32(UInt32(text.count)); out.append(text)
        }
        // Speeds are whole mm/s; the normal exposure is in tenths of a second, the rest whole numbers.
        let whole = { (v: Double) in UInt16(max(0, min(65535, v.rounded()))) }
        for v in [whole(s.exposure * 10), whole(max(1, s.lightOff)), whole(s.bottomExposure), UInt16(s.bottomLayers),
                  whole(s.bottomLiftHeight), whole(max(60, s.bottomLiftSpeed) / 60), whole(s.liftHeight),
                  whole(max(60, s.liftSpeed) / 60), whole(max(60, s.retractSpeed) / 60), 255, 255] { out.be16(v) }
        for a in areas { out.be32(UInt32(a)) }
        out.append(newline)
        for text in ["0.0.22\0", "normal\0"] { out.be32(UInt32(text.utf8.count)); out.append(Data(text.utf8)) }
        out.append(Data(hex: "0000000000000000000000000000000400000102")!); out.append(newline)
        for (image, area) in zip(images, areas) {
            out.be32(Float(area).bitPattern); out.be32(UInt32(image.count / 6)); out.append(image); out.append(newline)
        }
        out.be32(7); out.append(Data("CXSW3D\0".utf8))
        return out
    }

    /// Version 4 preview: width, height, where the image starts and its length, four zeros, then the image.
    static func previewBlock(_ rects: [PlateRect], printer: Printer, side: Int, at offset: Int) -> Data {
        let image = rgb15Runs(GooWriter.preview565(rects, plate: printer.size, width: side, height: side))
        var out = Data()
        for v in [side, side, offset + 32, image.count, 0, 0, 0, 0] { out.le32(UInt32(v)) }
        out.append(image)
        return out
    }

    /// Big-endian RGB565 pixels as Chitu's RGB15 runs: little-endian words r5 g5 · b5 with 0x20 set when the next word
    /// (0x3000 | count − 1, up to 4096) repeats it.
    static func rgb15Runs(_ rgb565: Data) -> Data {
        let b = [UInt8](rgb565)
        var out = Data(capacity: b.count)
        var i = 0
        func colour(_ at: Int) -> UInt16 {
            let v = UInt16(b[at]) << 8 | UInt16(b[at + 1])
            return (v >> 11) << 11 | ((v >> 6) & 0x1F) << 6 | (v & 0x1F)
        }
        while i < b.count {
            let c = colour(i)
            var run = 1
            while run < 4096, i + 2 * run < b.count, colour(i + 2 * run) == c { run += 1 }
            if run == 1 { out.le16(c) } else { out.le16(c | 0x20); out.le16(0x3000 | UInt16(run - 1)) }
            i += 2 * run
        }
        return out
    }

    // MARK: Layer images

    /// One PW0 layer as (grey 0…255, count) runs for each image row, turned to the printer's orientation.
    static func rows(_ pw0: Data, printer: Printer) throws -> [[(value: UInt8, count: Int)]] {
        let width = printer.resolutionX, height = printer.resolutionY
        var rows: [[(value: UInt8, count: Int)]] = []; rows.reserveCapacity(height)
        var row: [(value: UInt8, count: Int)] = [], filled = 0
        for (level, count) in try PW0.runs(pw0) {
            var left = count
            while left > 0 {
                let n = min(left, width - filled)
                row.append((level * 17, n)); filled += n; left -= n
                if filled == width { rows.append(printer.mirrorX ? row.reversed() : row); row = []; filled = 0 }
            }
        }
        guard rows.count == height, filled == 0 else { throw ModelError.invalid("A layer image doesn’t fill the screen.") }
        if printer.topRowIsBack { rows.reverse() } // Slicer row 0 is the front.
        return rows
    }

    static func encode(_ pw0: Data, printer: Printer) throws -> Data {
        let rows = try rows(pw0, printer: printer)
        var out = Data()
        switch printer.encoding {
        case .columns: out = columns(rows, width: printer.resolutionX)
        case .runs:
            var last: (value: UInt8, count: Int)?
            func flush() {
                guard let run = last else { return }
                var left = run.count
                while left > 0 { let n = min(left, 0x0FFF_FFFF); greyRun(run.value >> 1, n, into: &out); left -= n }
            }
            for row in rows {
                for (value, count) in row {
                    if last?.value == value { last!.count += count } else { flush(); last = (value, count) }
                }
            }
            flush()
        case .grey6, .grey7:
            for row in rows {
                var last: (value: UInt8, count: Int)?
                for (value, count) in row {
                    if last?.value == value { last!.count += count; continue }
                    if let run = last { code(printer.encoding == .grey6 ? run.value >> 2 : run.value >> 1, run.count, into: &out) }
                    last = (value, count)
                }
                if let run = last { code(printer.encoding == .grey6 ? run.value >> 2 : run.value >> 1, run.count, into: &out) }
            }
        case .pairs:
            for row in rows {
                var pending: UInt8?, last: (pair: UInt8, count: Int)?
                func pair(_ left: UInt8, _ right: UInt8, _ count: Int) {
                    let p = (right >> 5) << 3 | left >> 5
                    if last?.pair == p { last!.count += count; return }
                    if let run = last { code(run.pair, run.count, into: &out) }
                    last = (p, count)
                }
                for (value, count) in row {
                    var left = count
                    if let l = pending { pair(l, value, 1); pending = nil; left -= 1 }
                    if left >= 2 { pair(value, value, left / 2); left %= 2 }
                    if left == 1 { pending = value }
                }
                if let l = pending { pair(l, 0, 1) } // Odd widths end on a half pair.
                if let run = last { code(run.pair, run.count, into: &out) }
            }
        }
        return out
    }

    /// Mage family: a grey byte (7 bits), with bit 7 set when a count follows in 1–4 bytes (0, 10, 110, 1110 prefixes).
    static func greyRun(_ grey: UInt8, _ count: Int, into out: inout Data) {
        guard count > 1 else { out.append(grey); return }
        out.append(0x80 | grey)
        switch count {
        case ..<0x80: out.append(UInt8(count))
        case ..<0x4000: out.append(0x80 | UInt8(count >> 8)); out.append(UInt8(count & 0xFF))
        case ..<0x20_0000: out.append(0xC0 | UInt8(count >> 16)); out.append(UInt8(count >> 8 & 0xFF)); out.append(UInt8(count & 0xFF))
        default:
            out.append(0xE0 | UInt8(count >> 24)); out.append(UInt8(count >> 16 & 0xFF))
            out.append(UInt8(count >> 8 & 0xFF)); out.append(UInt8(count & 0xFF))
        }
    }

    /// X1 family: 0x80 | the grey (or pair of greys), then the extra repeats in 7-bit groups, most significant first.
    static func code(_ value: UInt8, _ count: Int, into out: inout Data) {
        out.append(0x80 | value)
        let repeats = count - 1
        guard repeats > 0 else { return }
        var shift = 0
        while repeats >> (shift + 7) > 0 { shift += 7 }
        while shift >= 0 { out.append(UInt8(repeats >> shift & 0x7F)); shift -= 7 }
    }

    /// Version 3: each column's lit runs, left to right and top to bottom, as 13-bit start row, 13-bit end row
    /// (inclusive), 14-bit column (big-endian), then the grey.
    static func columns(_ rows: [[(value: UInt8, count: Int)]], width: Int) -> Data {
        struct Line { var x, y0, y1: Int32; var grey: UInt8 }
        var lines: [Line] = []
        var start = [Int32](repeating: 0, count: width), open = [UInt8](repeating: 0, count: width)
        var pixels = [UInt8](repeating: 0, count: width)
        for (y, row) in rows.enumerated() {
            var x = 0
            for (value, count) in row { for k in x..<(x + count) { pixels[k] = value }; x += count }
            for x in 0..<width where pixels[x] != open[x] {
                if open[x] != 0 { lines.append(Line(x: Int32(x), y0: start[x], y1: Int32(y - 1), grey: open[x])) }
                open[x] = pixels[x]; start[x] = Int32(y)
            }
        }
        for x in 0..<width where open[x] != 0 { lines.append(Line(x: Int32(x), y0: start[x], y1: Int32(rows.count - 1), grey: open[x])) }
        lines.sort { ($0.x, $0.y0) < ($1.x, $1.y0) }
        var out = Data(capacity: lines.count * 6)
        for l in lines {
            let v = UInt64(l.y0) << 27 | UInt64(l.y1) << 14 | UInt64(l.x)
            for s in stride(from: 32, through: 0, by: -8) { out.append(UInt8(v >> UInt64(s) & 0xFF)) }
            out.append(l.grey)
        }
        return out
    }

    /// One layer image back to pixels (row-major, image orientation), for checks.
    static func pixels(_ image: Data, printer: Printer) throws -> [UInt8] {
        let width = printer.resolutionX, height = printer.resolutionY
        var out = [UInt8](repeating: 0, count: width * height), at = 0
        let b = [UInt8](image)
        var i = 0
        func next() throws -> UInt8 {
            guard i < b.count else { throw ModelError.invalid("A layer image is cut short.") }
            defer { i += 1 }; return b[i]
        }
        func fill(_ value: UInt8, _ count: Int) throws {
            guard at + count <= out.count else { throw ModelError.invalid("A layer image overfills the screen.") }
            for k in at..<(at + count) { out[k] = value }; at += count
        }
        func repeats() -> Int {
            var r = 0
            while i < b.count, b[i] & 0x80 == 0 { r = r << 7 | Int(b[i]); i += 1 }
            return r + 1
        }
        switch printer.encoding {
        case .columns:
            guard b.count % 6 == 0 else { throw ModelError.invalid("A layer's lines are cut short.") }
            for k in stride(from: 0, to: b.count, by: 6) {
                let v = b[k..<(k + 5)].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                let y0 = Int(v >> 27), y1 = Int(v >> 14 & 0x1FFF), x = Int(v & 0x3FFF)
                guard y0 <= y1, y1 < height, x < width else { throw ModelError.invalid("A layer line is off the screen.") }
                for y in y0...y1 { out[y * width + x] = b[k + 5] }
            }
            return out
        case .runs:
            while i < b.count {
                let c = try next(), grey = (c & 0x7F) << 1 | (c & 1)
                guard c & 0x80 != 0 else { try fill(grey, 1); continue }
                let b1 = try next()
                var count: Int
                switch b1 {
                case ..<0x80: count = Int(b1)
                case ..<0xC0: count = Int(b1 & 0x3F) << 8 | Int(try next())
                case ..<0xE0: count = Int(b1 & 0x1F) << 16 | Int(try next()) << 8; count |= Int(try next())
                case ..<0xF0:
                    count = Int(b1 & 0x0F) << 24 | Int(try next()) << 16; count |= Int(try next()) << 8; count |= Int(try next())
                default: throw ModelError.invalid("A layer run is unreadable.")
                }
                try fill(grey, count)
            }
        case .grey6, .grey7, .pairs:
            while i < b.count {
                let c = try next()
                guard c & 0x80 != 0 else { throw ModelError.invalid("A layer code is unreadable.") }
                let n = repeats()
                let rowEnd = (at / width + 1) * width
                switch printer.encoding {
                case .pairs:
                    guard at + 2 * n <= rowEnd else { throw ModelError.invalid("A layer run crosses a row.") }
                    let left = UInt8(Int(c & 7) * 255 / 7), right = UInt8(Int(c >> 3 & 7) * 255 / 7)
                    for _ in 0..<n { try fill(left, 1); try fill(right, 1) }
                case .grey6:
                    guard at + n <= rowEnd else { throw ModelError.invalid("A layer run crosses a row.") }
                    try fill((c & 0x3F) << 2 | (c & 0x3F) >> 4, n)
                default:
                    guard at + n <= rowEnd else { throw ModelError.invalid("A layer run crosses a row.") }
                    try fill((c & 0x7F) << 1 | (c & 1), n)
                }
            }
        }
        guard at == out.count else { throw ModelError.invalid("A layer image doesn’t fill the screen.") }
        return out
    }

    // MARK: Checks

    /// What a written file holds, read back.
    public struct Contents: Sendable {
        public var model: String
        public var version: Int
        public var layers: [Data]
        /// Version 4: each layer's 44-byte motion block.
        public var motion: [Data]
        /// Version 4: the 40-byte table entries; version 3: empty.
        public var table: [Data]
        /// Version 4: print settings (68 bytes) and slicer settings (76). Version 3: the eleven whole-number settings
        /// (22 bytes) and the block after the area table.
        public var settings: Data, slicer: Data
        /// Version 3: bed width, depth and layer height as written.
        public var texts: [String]
        public var resolution: (x: Int, y: Int)
    }

    /// Reads a file back, checking its structure and checksum.
    public static func read(_ data: Data) throws -> Contents {
        let b = [UInt8](data)
        guard b.count > 32, crc(data.prefix(b.count - 4)) == b.suffix(4).reduce(UInt32(0), { $0 << 8 | UInt32($1) }) else {
            throw ModelError.invalid("The print file’s checksum is wrong.")
        }
        var at = 0
        func need(_ n: Int) throws { guard at + n <= b.count - 4 else { throw ModelError.invalid("The print file is truncated.") } }
        func be(_ n: Int) throws -> Int { try need(n); defer { at += n }; return b[at..<(at + n)].reduce(0) { $0 << 8 | Int($1) } }
        func bytes(_ n: Int) throws -> Data { try need(n); defer { at += n }; return Data(b[at..<(at + n)]) }
        guard try bytes(try be(4)) == magic else { throw ModelError.invalid("This isn’t a Creality print file.") }
        let version = try be(2)
        let model = String(decoding: try bytes(try be(4)).dropLast(), as: UTF8.self)
        if version == 4 {
            func le(_ o: Int) throws -> Int {
                guard o + 4 <= b.count else { throw ModelError.invalid("The print file is truncated.") }
                return Int(b[o]) | Int(b[o + 1]) << 8 | Int(b[o + 2]) << 16 | Int(b[o + 3]) << 24
            }
            let h = at
            let resolution = (Int(b[h]) | Int(b[h + 1]) << 8, Int(b[h + 2]) | Int(b[h + 3]) << 8)
            let tableAt = try le(h + 32), n = try le(h + 36), settingsAt = try le(h + 52), slicerAt = try le(h + 72)
            var layers: [Data] = [], motion: [Data] = [], table: [Data] = []
            for i in 0..<n {
                let e = tableAt + 40 * i
                guard e + 40 <= b.count else { throw ModelError.invalid("The print file is truncated.") }
                let address = try le(e + 12), size = try le(e + 16)
                guard size >= 44, address + size <= b.count - 4 else { throw ModelError.invalid("A layer is out of place.") }
                table.append(Data(b[e..<(e + 40)])); motion.append(Data(b[address..<(address + 44)]))
                layers.append(Data(b[(address + 44)..<(address + size)]))
            }
            return Contents(model: model, version: 4, layers: layers, motion: motion, table: table,
                            settings: Data(b[settingsAt..<(settingsAt + 68)]), slicer: Data(b[slicerAt..<(slicerAt + 76)]),
                            texts: [], resolution: resolution)
        }
        guard version == 3 else { throw ModelError.invalid("Resinroom doesn’t read version \(version) Creality files.") }
        let n = try be(2), resolution = (try be(2), try be(2))
        at += 64
        for side in [116, 290, 290] { at += 2 * side * side; guard try bytes(2) == newline else { throw ModelError.invalid("A preview is out of place.") } }
        var texts: [String] = []
        for _ in 0..<3 {
            let t = try bytes(try be(4))
            texts.append(String(decoding: stride(from: 0, to: t.count - 1, by: 2).map { UInt16(t[t.startIndex + $0]) << 8 | UInt16(t[t.startIndex + $0 + 1]) }, as: UTF16.self))
        }
        let settings = try bytes(22)
        at += 4 * n + 2
        let slicerStart = at
        _ = try bytes(try be(4)); _ = try bytes(try be(4)); at += 20
        let slicer = Data(b[slicerStart..<at])
        guard try bytes(2) == newline else { throw ModelError.invalid("The slicer settings are out of place.") }
        var layers: [Data] = []
        for _ in 0..<n {
            _ = try be(4)
            layers.append(try bytes(6 * (try be(4))))
            guard try bytes(2) == newline else { throw ModelError.invalid("A layer is out of place.") }
        }
        guard try be(4) == 7, try bytes(7) == Data("CXSW3D\0".utf8), at == b.count - 4 else {
            throw ModelError.invalid("The print file’s ending is wrong.")
        }
        return Contents(model: model, version: 3, layers: layers, motion: [], table: [], settings: settings, slicer: slicer,
                        texts: texts, resolution: resolution)
    }

    /// Reads a written file back and decodes every layer: each must fill the screen exactly. Returns the layer count.
    @discardableResult
    public static func verify(_ data: Data, printer: Printer) throws -> Int {
        let contents = try read(data)
        guard contents.model == printer.model, contents.resolution == (printer.resolutionX, printer.resolutionY) else {
            throw ModelError.invalid("The print file is for a different printer.")
        }
        _ = try Parallel.map(count: contents.layers.count) { _ = try pixels(contents.layers[$0], printer: printer) }
        return contents.layers.count
    }

    /// CRC-32 (reflected, polynomial 0xEDB88320) with the register starting at 0 and no final inversion.
    static func crc(_ data: Data) -> UInt32 {
        var c: UInt32 = 0
        data.withUnsafeBytes { raw in
            for byte in raw.bindMemory(to: UInt8.self) { c = crcTable[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        }
        return c
    }
    static let crcTable: [UInt32] = (0..<256).map { n in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }
}

extension Data {
    init?(hex: String) {
        let digits = Array(hex.utf8)
        guard digits.count % 2 == 0 else { return nil }
        var out = Data(capacity: digits.count / 2)
        for k in stride(from: 0, to: digits.count, by: 2) {
            guard let v = UInt8(String(decoding: digits[k..<(k + 2)], as: UTF8.self), radix: 16) else { return nil }
            out.append(v)
        }
        self = out
    }
}

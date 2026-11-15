import Foundation
import CoreGraphics
import ImageIO

/// Anycubic's single-file print format (Photon Mono 4, M5, M5s, M5s Pro: `.pm4n`, `.pm5`, `.pm5s`, `.m5sp`), worked
/// out from Photon Workshop 4.2.1 exports of one model for each of them (versions 517 and 518).
///
///     "ANYCUBIC" u32 0  u32 version  u32 n  n × u32 offset      (header, software, preview, colour table,
///                                                                layer table, extra, machine, layer images, model,
///                                                                and on 518 sub-images and a second preview)
///
/// Every section but the layer images starts with a 12-byte name and a u32 length, though Workshop counts the length
/// differently from section to section; so a print is the printer's own export (`printer.pws`, its layer images cut
/// off and its pictures blanked) with only what depends on the print rewritten in place:
///
/// - HEADER: layer height, exposures, bottom layers, off time, lift and retract, transition layers, volume, price and
///   print time.
/// - PREVIEW (224 × 168) and on 518 PREVIEW2 (320 × 190): RGB565, little-endian, rows from the top.
/// - LAYERDEF: u32 count, then per layer u32 offset, u32 length, f32 lift, f32 lift speed, f32 exposure, f32 layer
///   height, 8 zero bytes.
/// - MODEL: the parts' bounds (min x, y, z, max x, y, z).
/// - SUBIMGS (518): u32 count, u32 1, then per layer u32 offset, u32 length, u32 lit pixels, 32 zero bytes.
/// - The layer images: the same run-length pixels as the P1's (`PW0`), in Workshop's frame for printers whose screen it
///   doesn't turn (see `MeshSlicer.LayerForm.turnedPixels`).
public enum PWSWriter {
    struct Template {
        let version: UInt32
        let offsets: [Int]
        let data: Data
        /// The bytes from section `k` to the next one in the file.
        func region(_ k: Int) -> Data {
            let start = offsets[k], end = offsets.filter { $0 > start }.min() ?? data.count
            return data.subdata(in: start..<end)
        }
        init(_ data: Data) throws {
            guard data.count > 64, data.prefix(8) == Data("ANYCUBIC".utf8) else { throw ModelError.invalid("The printer's file template isn’t recognised.") }
            self.data = data
            version = data.u32(12)
            let n = Int(data.u32(16))
            guard (9...11).contains(n), data.count >= 20 + 4 * n else { throw ModelError.invalid("The printer's file template isn’t recognised.") }
            offsets = (0..<n).map { Int(data.u32(20 + 4 * $0)) }
            guard offsets.allSatisfy({ $0 > 0 && $0 <= data.count }) else { throw ModelError.invalid("The printer's file template is cut short.") }
        }
    }

    /// Section numbers in the offset table.
    enum Section { static let header = 0, software = 1, preview = 2, colours = 3, layers = 4, extra = 5, machine = 6, images = 7,
                   model = 8, subImages = 9, preview2 = 10 }

    public static func write(_ job: PP1Writer.Job, printer: PrinterProfile) throws -> Data {
        guard !job.layers.isEmpty, !printer.layers.isEmpty else { throw ModelError.invalid("A print needs at least one layer.") }
        let template = try Template(printer.entry("printer.pws"))
        let n = template.offsets.count
        let machine = printer.machine, pixelArea = machine.pixelX * machine.pixelY / 1_000_000
        let preset = try PresetValues(printer: printer, material: job.material)

        // Per-layer values, as the P1's writer works them out.
        var height = 0.0
        let layers: [(z: Double, thickness: Double, exposure: Double, lift: Double, speed: Double)] = job.layers.indices.map { i in
            let thickness = preset.thickness, exposure = i < preset.bottomLayers ? preset.bottomExposure : preset.exposure
            defer { height += thickness }
            return (height, thickness, exposure, preset.lift, preset.liftSpeed)
        }
        let areas = job.layers.map { Double($0.litPixels) * pixelArea }
        let volume = Swift.zip(areas, layers).reduce(0) { $0 + $1.0 * $1.1.thickness } / 1000
        let time = layers.reduce(0.0) { $0 + $1.exposure + preset.offTime + 2 * $1.lift / max($1.speed, 0.1) }

        // Sections in the template's order; the layer images go last, as Workshop writes them.
        let order = (0..<n).filter { $0 != Section.images }.sorted { template.offsets[$0] < template.offsets[$1] }
        var sections: [Int: Data] = [:]
        for k in order { sections[k] = template.region(k) }

        sections[Section.header] = patchedHeader(template.region(Section.header), preset: preset, volume: volume, time: time,
                                                 price: preset.pricePerMl * volume)
        sections[Section.preview] = try picture(template.region(Section.preview), job: job, machine: machine)
        if n > Section.preview2 { sections[Section.preview2] = try picture(template.region(Section.preview2), job: job, machine: machine) }
        sections[Section.model] = patchedModel(template.region(Section.model), job: job, height: height)

        // The layer table and sub-images point into the layer images, so their sizes fix the images' place.
        func layerTable(_ addresses: [Int]) -> Data {
            var out = Data(template.region(Section.layers).prefix(12))
            out.le32(UInt32(4 + 32 * layers.count)); out.le32(UInt32(layers.count))
            for (i, layer) in layers.enumerated() {
                out.le32(UInt32(addresses[i])); out.le32(UInt32(job.layers[i].image.count))
                [layer.lift, layer.speed, layer.exposure, layer.thickness].forEach { out.leFloat(Float($0)) }
                out.append(Data(count: 8))
            }
            return out
        }
        func subImages(_ addresses: [Int]) -> Data {
            var out = Data(template.region(Section.subImages).prefix(12))
            out.le32(UInt32(16 + 8 + 44 * layers.count)); out.le32(UInt32(layers.count)); out.le32(1)
            for (i, layer) in job.layers.enumerated() {
                out.le32(UInt32(addresses[i])); out.le32(UInt32(layer.image.count)); out.le32(UInt32(layer.litPixels))
                out.append(Data(count: 32))
            }
            return out
        }
        let zero = [Int](repeating: 0, count: layers.count)
        sections[Section.layers] = layerTable(zero)
        if n > Section.subImages { sections[Section.subImages] = subImages(zero) }
        let start = 20 + 4 * n + order.reduce(0) { $0 + sections[$1]!.count }
        var addresses: [Int] = [], at = start
        for layer in job.layers { addresses.append(at); at += layer.image.count }
        sections[Section.layers] = layerTable(addresses)
        if n > Section.subImages { sections[Section.subImages] = subImages(addresses) }

        var offsets = [Int](repeating: 0, count: n), position = 20 + 4 * n
        for k in order { offsets[k] = position; position += sections[k]!.count }
        offsets[Section.images] = position
        var out = Data("ANYCUBIC".utf8)
        out.le32(0); out.le32(template.version); out.le32(UInt32(n))
        offsets.forEach { out.le32(UInt32($0)) }
        for k in order { out.append(sections[k]!) }
        for layer in job.layers { out.append(layer.image) }
        return out
    }

    /// The print settings that go in HEADER, from the chosen resin or the printer's default one.
    struct PresetValues {
        var thickness, exposure, bottomExposure, offTime, lift, liftSpeed, retractSpeed: Double
        var bottomLayers, transitionLayers: Int
        var pricePerMl: Double
        init(printer: PrinterProfile, material: MaterialProfile?) throws {
            let preset = try material ?? printer.materials().first { $0.id == printer.activeResin }
            guard let preset, let root = try JSONSerialization.jsonObject(with: preset.originalPreset) as? [String: Any],
                  let slice = root["slicepara"] as? [String: Any] else {
                throw ModelError.invalid("The printer profile's default resin isn't in its resin list.")
            }
            let s = try PP1Writer.LayerSettings(preset: preset)
            func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
            thickness = s.thickness; exposure = s.exposure; bottomExposure = s.bottomExposure; bottomLayers = s.bottomLayers
            lift = s.liftHeight; liftSpeed = s.liftSpeed
            offTime = number(slice["off_time"]) ?? 0.5
            retractSpeed = number(slice["zdown_speed"]) ?? s.liftSpeed
            transitionLayers = Int(number((root["slice_extpara"] as? [String: Any])?["transition_layercount"]) ?? 0)
            let property = root["property"] as? [String: Any]
            let price = number(property?["price"]) ?? 0, bottle = number(property?["volume"]) ?? 0
            pricePerMl = bottle > 0 ? price / bottle : 0
        }
    }

    /// HEADER with this print's values (offsets into the section, after its name and length).
    static func patchedHeader(_ region: Data, preset p: PresetValues, volume: Double, time: Double, price: Double) -> Data {
        var out = region
        func float(_ at: Int, _ v: Double) { out.setLEFloat(16 + at, Float(v)) }
        func int(_ at: Int, _ v: Int) { out.setLE32(16 + at, UInt32(v)) }
        float(4, p.thickness); float(8, p.exposure); float(12, p.offTime); float(16, p.bottomExposure); float(20, Double(p.bottomLayers))
        float(24, p.lift); float(28, p.liftSpeed); float(32, p.retractSpeed); float(36, volume); float(56, price)
        int(68, Int(time.rounded())); int(72, p.transitionLayers)
        return out
    }

    /// MODEL with the parts' bounds, in the layers' frame; its odd length field stays as Workshop writes it.
    static func patchedModel(_ region: Data, job: PP1Writer.Job, height: Double) -> Data {
        var out = region
        let all = job.layers.compactMap(\.bounds)
        let x0: Double = all.map(\.x0).min() ?? 0, y0: Double = all.map(\.y0).min() ?? 0
        let x1: Double = all.map(\.x1).max() ?? 0, y1: Double = all.map(\.y1).max() ?? 0
        let values: [Double] = [x0, y0, 0, x1, y1, height]
        for (i, v) in values.enumerated() { out.setLEFloat(16 + 4 * i, Float(v)) }
        return out
    }

    /// A preview section redrawn: its header kept (name, length, width, a value Workshop sets, height), then the
    /// picture as RGB565.
    static func picture(_ region: Data, job: PP1Writer.Job, machine: PP1File.Machine) throws -> Data {
        let width = Int(region.u32(16)), height = Int(region.u32(24))
        guard width > 0, height > 0, region.count >= 28 + width * height * 2 else { return region }
        let png = try job.picture.flatMap { try? PP1Writer.scaledPNG($0, width: width, height: height) }
            ?? PP1Writer.previewPNG(job.preview, machine: machine, width: width, height: height)
        guard let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw ModelError.invalid("Could not draw the preview.")
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { throw ModelError.invalid("Could not draw the preview.") }
        var out = Data(region.prefix(28)); out.reserveCapacity(region.count)
        for i in 0..<(width * height) {
            let r: UInt16 = UInt16(pixels[4 * i]) >> 3, g: UInt16 = UInt16(pixels[4 * i + 1]) >> 2, b: UInt16 = UInt16(pixels[4 * i + 2]) >> 3
            let value: UInt16 = r << 11 | g << 5 | b
            out.append(UInt8(value & 0xff)); out.append(UInt8(value >> 8))
        }
        out.append(region.suffix(from: region.startIndex + 28 + width * height * 2))
        return out
    }
}

extension Data {
    mutating func setLE32(_ offset: Int, _ value: UInt32) {
        let i = startIndex + offset
        for k in 0..<4 { self[i + k] = UInt8(truncatingIfNeeded: value >> (8 * UInt32(k))) }
    }
    mutating func setLEFloat(_ offset: Int, _ value: Float) { setLE32(offset, value.bitPattern) }
}

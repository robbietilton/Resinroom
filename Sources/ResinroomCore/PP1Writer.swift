import Foundation
import CoreGraphics
import ImageIO

/// Maps build-plate millimetres to P1 LCD pixels, as verified against a Workshop 4.2.1 export:
/// column = x / pitchX + width/2, row = y / pitchY + height/2 (row 0 at −Y), in Workshop's model space.
/// How that space faces on the physical plate (`rotate_z`) is still to be confirmed by a print.
public struct PlateRaster: Sendable {
    public let width: Int, height: Int
    public let pitchX: Double, pitchY: Double // mm
    /// The plate point at the image's centre, in mm. Zero for the LCD; a detail view centres on what it shows.
    public let centerX: Double, centerY: Double
    public init(machine: PP1File.Machine) {
        width = machine.resolutionX; height = machine.resolutionY
        pitchX = machine.pixelX / 1000; pitchY = machine.pixelY / 1000
        centerX = 0; centerY = 0
    }
    public init(width: Int, height: Int, pitchX: Double, pitchY: Double, centerX: Double = 0, centerY: Double = 0) {
        self.width = width; self.height = height; self.pitchX = pitchX; self.pitchY = pitchY
        self.centerX = centerX; self.centerY = centerY
    }
    /// Pixels whose centres fall in [a, b) mm along one axis.
    func span(_ a: Double, _ b: Double, pitch: Double, count: Int, center: Double) -> Range<Int> {
        let lo = Int(((a - center) / pitch + Double(count) / 2 - 0.5).rounded(.up))
        let hi = Int(((b - center) / pitch + Double(count) / 2 - 0.5).rounded(.up))
        // In a zoomed slice an entire part or support can lie beyond the crop.
        let start = min(max(lo, 0), count)
        return start..<min(max(hi, start), count)
    }
    public func columns(_ x0: Double, _ x1: Double) -> Range<Int> { span(x0, x1, pitch: pitchX, count: width, center: centerX) }
    public func rows(_ y0: Double, _ y1: Double) -> Range<Int> { span(y0, y1, pitch: pitchY, count: height, center: centerY) }
    public func x(column: Int) -> Double { (Double(column) - Double(width) / 2) * pitchX + centerX }
    public func y(row: Int) -> Double { (Double(row) - Double(height) / 2) * pitchY + centerY }
}

/// Axis-aligned rectangle on the build plate, in mm.
public struct PlateRect: Sendable, Equatable {
    public var x0, y0, x1, y1: Double
    public init(x0: Double, y0: Double, x1: Double, y1: Double) { self.x0 = x0; self.y0 = y0; self.x1 = x1; self.y1 = y1 }
}

/// One rasterized layer plus the summary values Workshop stores alongside it.
public struct EncodedLayer: Sendable {
    public let image: Data          // PW0
    public let litPixels: Int
    public let bounds: PlateRect?   // mm, pixel edges
    public let contours: Int

    /// Hard-edged (no antialiasing) fill of the union of `rects`.
    public static func rasterize(_ rects: [PlateRect], on raster: PlateRaster, contours: Int) -> EncodedLayer {
        var runs: [(level: UInt8, count: Int)] = []
        func emit(_ level: UInt8, _ count: Int) {
            guard count > 0 else { return }
            if let last = runs.last, last.level == level { runs[runs.count - 1].count += count } else { runs.append((level, count)) }
        }
        let spans = rects.map { (rows: raster.rows($0.y0, $0.y1), columns: raster.columns($0.x0, $0.x1)) }
        var lit = 0, minC = Int.max, maxC = -1, minR = Int.max, maxR = -1
        for row in 0..<raster.height {
            let intervals = spans.filter { $0.rows.contains(row) && !$0.columns.isEmpty }.map(\.columns).sorted { $0.lowerBound < $1.lowerBound }
            var cursor = 0
            for interval in intervals {
                let start = max(interval.lowerBound, cursor)
                guard interval.upperBound > start else { continue }
                emit(0, start - cursor); emit(0xf, interval.upperBound - start)
                lit += interval.upperBound - start; cursor = interval.upperBound
                minC = min(minC, start); maxC = max(maxC, interval.upperBound - 1); minR = min(minR, row); maxR = row
            }
            emit(0, raster.width - cursor)
        }
        let bounds = maxC < 0 ? nil : PlateRect(x0: raster.x(column: minC), y0: raster.y(row: minR),
                                                x1: raster.x(column: maxC + 1), y1: raster.y(row: maxR + 1))
        return EncodedLayer(image: PW0.encode(runs: runs), litPixels: lit, bounds: bounds, contours: contours)
    }
}

/// Writes a P1 job by reusing a known-good Workshop export's printer/resin profile and per-layer
/// motion settings, and regenerating everything that depends on the geometry.
public enum PP1Writer {
    public struct Job {
        public var modelName: String
        public var layers: [EncodedLayer]
        public var preview: [PlateRect] // Top-view outline for the thumbnails.
        /// When set, per-layer settings and the file's active resin come from this preset instead of the printer's default.
        public var material: MaterialProfile?
        /// A rendered picture of the parts (PNG, 4:3) for the printer's screen, used instead of the top-view outline.
        public var picture: Data?
        public init(modelName: String, layers: [EncodedLayer], preview: [PlateRect], material: MaterialProfile? = nil, picture: Data? = nil) {
            self.modelName = modelName; self.layers = layers; self.preview = preview; self.material = material; self.picture = picture
        }
    }

    /// Per-layer values Workshop 4.2.1 derives from a preset: layers below `bott_layers` use `bott_time`,
    /// the rest `exposure_time`; thickness `zthick`; lift `zup_height` at `zup_speed`. Verified against a
    /// Workshop export for ABS-Like 2.0. Presets using transition or per-layer modes are refused.
    public struct LayerSettings: Equatable, Sendable {
        public let bottomLayers: Int, bottomExposure: Double, exposure: Double
        public let thickness: Double, liftHeight: Double, liftSpeed: Double
        public init(preset: MaterialProfile) throws {
            guard let root = try JSONSerialization.jsonObject(with: preset.originalPreset) as? [String: Any],
                  let slice = root["slicepara"] as? [String: Any],
                  let bottomLayers = slice["bott_layers"] as? Int, let bottom = slice["bott_time"] as? Double,
                  let exposure = slice["exposure_time"] as? Double, let thickness = slice["zthick"] as? Double,
                  let lift = slice["zup_height"] as? Double, let speed = slice["zup_speed"] as? Double else {
                throw ModelError.invalid("The \(preset.label) preset is missing layer settings.")
            }
            let extra = root["slice_extpara"] as? [String: Any]
            guard (extra?["transition_type"] as? Int ?? 0) == 0, (slice["use_indivi_layerpara"] as? Int ?? 0) == 0 else {
                throw ModelError.invalid("The \(preset.label) preset uses transition or per-layer settings, which Resinroom can’t reproduce yet.")
            }
            guard bottomLayers >= 1, bottom > 0, exposure > 0, thickness > 0, thickness <= 0.2, lift > 0, speed > 0 else {
                throw ModelError.invalid("The \(preset.label) preset has out-of-range layer settings.")
            }
            self.bottomLayers = bottomLayers; bottomExposure = bottom; self.exposure = exposure
            self.thickness = thickness; liftHeight = lift; liftSpeed = speed
        }
    }

    /// Replaces only the `active_resins` list in Workshop's profile text, leaving every other byte as exported.
    static func activating(_ id: String, in profile: Data) throws -> Data {
        guard var text = String(data: profile, encoding: .utf8),
              let range = text.range(of: #""active_resins"\s*:\s*\[[^\]]*\]"#, options: .regularExpression),
              text.range(of: #""name"\s*:\s*"\#(NSRegularExpression.escapedPattern(for: id))""#, options: .regularExpression) != nil else {
            throw ModelError.invalid("The printer profile doesn’t contain the selected resin preset.")
        }
        let escaped = id.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let block = String(text[range])
        // Keep Workshop's own whitespace: swap the single quoted entry when there is one.
        if let first = block.range(of: #""(?:[^"\\]|\\.)*""#, options: .regularExpression, range: block.index(block.startIndex, offsetBy: 15)..<block.endIndex),
           block[first.upperBound...].range(of: "\"") == nil {
            text.replaceSubrange(range, with: block.replacingCharacters(in: first, with: "\"\(escaped)\""))
        } else {
            text.replaceSubrange(range, with: "\"active_resins\": [\"\(escaped)\"]")
        }
        return Data(text.utf8)
    }

    public static func write(_ job: Job, printer: PrinterProfile) throws -> Data {
        guard !job.layers.isEmpty, !printer.layers.isEmpty else { throw ModelError.invalid("A print needs at least one layer.") }
        let machine = printer.machine
        let pixelArea = machine.pixelX * machine.pixelY / 1_000_000 // mm²
        // Layer i takes the preset's rule if a material is chosen, otherwise the printer's default layer i (then its last layer).
        let settings = try job.material.map(LayerSettings.init(preset:))
        var height = 0.0
        let layers: [(z: Double, thickness: Double, source: PP1File.Layer)] = job.layers.indices.map { i in
            var source = printer.layers[min(i, printer.layers.count - 1)]
            if let s = settings {
                source = PP1File.Layer(index: i, height: height, thickness: s.thickness, exposure: i < s.bottomLayers ? s.bottomExposure : s.exposure,
                                       liftHeight: s.liftHeight, liftSpeed: s.liftSpeed)
            }
            defer { height += source.thickness }
            return (height, source.thickness, source)
        }
        let areas = job.layers.map { Double($0.litPixels) * pixelArea }
        let total = layers.last.map { $0.z + $0.thickness } ?? 0

        var archive = ZipWriter()
        let profile = try printer.entry("anycubic_photon_resins.pwsp")
        // A custom resin names the factory preset it started from as the file's active resin.
        try archive.add("anycubic_photon_resins.pwsp", try job.material.map { try activating($0.baseID ?? $0.id, in: profile) } ?? profile)
        let volume = Swift.zip(areas, layers).reduce(0) { $0 + $1.0 * $1.1.thickness } / 1000 // ml
        let time = layers.reduce(0.0) { $0 + $1.source.exposure + 2 + 2 * $1.source.liftHeight / max($1.source.liftSpeed, 0.1) }
        try archive.add("print_info.json", printInfo(printer: printer, layers: job.layers.count, volume: volume, time: time))
        if printer.entryNames.contains("software_info.conf") { try archive.add("software_info.conf", printer.entry("software_info.conf")) }
        for (i, size) in [(224, 168), (336, 252), (800, 600)].enumerated() {
            let scaled = job.picture.flatMap { try? scaledPNG($0, width: size.0, height: size.1) }
            try archive.add("preview_images/preview_\(i).png", try scaled ?? previewPNG(job.preview, machine: machine, width: size.0, height: size.1))
        }
        try archive.add("layers_controller.conf", layersController(layers))
        try archive.add("lcd_function.json", lcdFunction(printer: printer, name: job.modelName))
        let kind = printer.layerForm == .outlines ? "pwszImg" : "pw0Img"
        for (i, layer) in job.layers.enumerated() { try archive.add("layer_images/layer_\(i).\(kind)", layer.image) }
        try archive.add("calc_layer_volumes.data", volumeTable(areas: areas, layers: layers))
        try archive.add("scene.slice", scene(printer: printer, job: job, layers: layers, areas: areas, height: total))
        return archive.finish()
    }

    /// Workshop writes float32 values widened to double (0.05 → 0.05000000074505806); keep that shape.
    private static func f(_ value: Double) -> Double { Double(Float(value)) }

    static func layersController(_ layers: [(z: Double, thickness: Double, source: PP1File.Layer)]) -> Data {
        let paras: [WorkshopJSON] = layers.enumerated().map { i, layer in
            .object(["exposure_time": .double(f(layer.source.exposure)), "layer_index": .int(i), "layer_minheight": .double(f(layer.z)),
                     "layer_thickness": .double(f(layer.thickness)), "zup_height": .double(f(layer.source.liftHeight)),
                     "zup_speed": .double(f(layer.source.liftSpeed))])
        }
        return WorkshopJSON.object(["count": .int(layers.count), "paras": .array(paras)]).data
    }

    static func printInfo(printer: PrinterProfile, layers: Int, volume: Double, time: Double) throws -> Data {
        let raw = (try? JSONSerialization.jsonObject(with: printer.entry("print_info.json")) as? [String: Any]) ?? [:]
        let oldVolume = (raw["volume"] as? Double) ?? 0, oldWeight = (raw["weight"] as? Double) ?? 0, oldCost = (raw["cost"] as? Double) ?? 0
        let density = oldVolume > 0 ? oldWeight / oldVolume : 1.1, price = oldVolume > 0 ? oldCost / oldVolume : 0
        let currency = WorkshopJSON.string(raw["currency"] as? String ?? "$")
        var info = WorkshopJSON(raw)
        if case .object = info {} else { info = .object([:]) }
        let estimate = WorkshopJSON.object(["estimated_cost": .double(f(volume * price)), "estimated_cost_currency": currency,
                                            "estimated_time": .int(Int(time.rounded())), "estimated_volume": .double(f(volume)),
                                            "estimated_weight": .double(f(volume * density)), "model_layers_count": .int(layers)])
        info["model_layers_count"] = .int(layers); info["print_time"] = .int(Int(time.rounded())); info["volume"] = .double(f(volume))
        info["weight"] = .double(f(volume * density)); info["cost"] = .double(f(volume * price)); info["currency"] = currency
        info["sub_estimated_infos"] = .array([estimate])
        if case .array(let options)? = info["options_infos"] {
            info["options_infos"] = .array(options.map { var option = $0; option["calced_time"] = .double(0); return option })
        }
        return info.data
    }

    static func lcdFunction(printer: PrinterProfile, name: String) throws -> Data {
        var root = (try? WorkshopJSON.parse(printer.entry("lcd_function.json"))) ?? .object([:])
        if case .object = root {} else { root = .object([:]) }
        var processed = root["models_processed_info"] ?? .object([:])
        var source = WorkshopJSON.int(0)
        if case .array(let models)? = processed["models"], let first = models.first?["source_from"] { source = first }
        processed["models"] = .array([.object(["auto_support": .int(0), "hollow": .int(0), "makeronline_sourceid": .int(0),
                                               "manual_support": .int(0), "name": .string(name), "punch": .int(0), "source_from": source])])
        root["models_processed_info"] = processed
        return root.data
    }

    /// Resin volume per 0.2 mm slab. Workshop derives these from the mesh; here they come from pixel area.
    static func volumeTable(areas: [Double], layers: [(z: Double, thickness: Double, source: PP1File.Layer)]) -> Data {
        var slabs: [(first: Int, z: Double, height: Double, volume: Double)] = []
        for (i, layer) in layers.enumerated() {
            if let last = slabs.last, layer.z + 1e-6 < last.z + 0.2 {
                slabs[slabs.count - 1].height = layer.z + layer.thickness - last.z
                slabs[slabs.count - 1].volume += areas[i] * layer.thickness
            } else {
                slabs.append((i, layer.z, layer.thickness, areas[i] * layer.thickness))
            }
        }
        var out = Data()
        out.le32(0x2025_1024); out.leFloat(0.2); out.le32(1); out.le32(UInt32(slabs.count))
        for slab in slabs {
            out.le32(UInt32(slab.first)); out.leFloat(Float(slab.z)); out.leFloat(Float(slab.height))
            for _ in 0..<8 { out.leFloat(0) }
            out.leFloat(Float(slab.volume))
        }
        return out
    }

    static func scene(printer: PrinterProfile, job: Job, layers: [(z: Double, thickness: Double, source: PP1File.Layer)],
                      areas: [Double], height: Double) throws -> Data {
        let source = try printer.entry("scene.slice")
        guard source.count >= 0x184, source.prefix(13) == Data("ANYCUBIC-PWSZ".utf8) else {
            throw ModelError.invalid("The printer profile's scene.slice is not recognised.")
        }
        var header = Data(source.prefix(0x184))
        let all = job.layers.compactMap(\.bounds)
        let box = PlateRect(x0: all.map(\.x0).min() ?? 0, y0: all.map(\.y0).min() ?? 0, x1: all.map(\.x1).max() ?? 0, y1: all.map(\.y1).max() ?? 0)
        var patch = Data()
        patch.le32(UInt32(job.layers.count))
        for v in [box.x0, box.y0, 0, box.x1, box.y1, height] { patch.leFloat(Float(v)) }
        header.replaceSubrange(0x64..<(0x64 + patch.count), with: patch)
        var out = header + Data("<---".utf8)
        out.le32(UInt32(job.layers.count))
        for (i, layer) in job.layers.enumerated() {
            let b = layer.bounds ?? PlateRect(x0: 0, y0: 0, x1: 0, y1: 0)
            out.leFloat(Float(layers[i].z + layers[i].thickness / 2)); out.leFloat(Float(areas[i]))
            for v in [b.x0, b.y0, b.x1, b.y1] { out.leFloat(Float(v)) }
            out.le32(UInt32(layer.contours)); out.le32(0); out.leFloat(0)
            out.append(Data(count: 28))
        }
        return out + Data("--->".utf8)
    }

    /// `png` redrawn at one of the printer's preview sizes, filling it (centred, cropped if the shapes differ).
    static func scaledPNG(_ png: Data, width: Int, height: Int) throws -> Data {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ModelError.invalid("Could not draw the preview.")
        }
        let scale = max(Double(width) / Double(image.width), Double(height) / Double(image.height))
        let w = Double(image.width) * scale, h = Double(image.height) * scale
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: (Double(width) - w) / 2, y: (Double(height) - h) / 2, width: w, height: h))
        guard let out = context.makeImage() else { throw ModelError.invalid("Could not draw the preview.") }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            throw ModelError.invalid("Could not encode the preview.")
        }
        CGImageDestinationAddImage(destination, out, nil)
        guard CGImageDestinationFinalize(destination) else { throw ModelError.invalid("Could not encode the preview.") }
        return data as Data
    }

    /// Top view of the plate with each part in white, at Workshop's preview sizes. The printer shows this on its screen:
    /// dark all over (a light margin showed there as white bands), the plate a step lighter, parts white to stand out.
    static func previewPNG(_ rects: [PlateRect], machine: PP1File.Machine, width: Int, height: Int) throws -> Data {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ModelError.invalid("Could not draw the preview.")
        }
        let plateX = Double(machine.resolutionX) * machine.pixelX / 1000, plateY = Double(machine.resolutionY) * machine.pixelY / 1000
        let scale = min(Double(width) * 0.94 / plateX, Double(height) * 0.94 / plateY)
        context.setFillColor(red: 0.16, green: 0.16, blue: 0.17, alpha: 1); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2); context.scaleBy(x: scale, y: scale)
        context.setFillColor(red: 0.27, green: 0.27, blue: 0.29, alpha: 1)
        context.fill(CGRect(x: -plateX / 2, y: -plateY / 2, width: plateX, height: plateY))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        // At least about 1.5% of the image wide, so a small part is still a visible mark on the printer's screen.
        let least = Double(width) * 0.015 / scale
        for r in rects {
            let w = max(r.x1 - r.x0, least), h = max(r.y1 - r.y0, least)
            context.fill(CGRect(x: (r.x0 + r.x1 - w) / 2, y: (r.y0 + r.y1 - h) / 2, width: w, height: h))
        }
        guard let image = context.makeImage() else { throw ModelError.invalid("Could not draw the preview.") }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            throw ModelError.invalid("Could not encode the preview.")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ModelError.invalid("Could not encode the preview.") }
        return data as Data
    }
}

/// Asymmetric flat "L" for checking plate orientation, XY pixel pitch, and Z on a real print.
public enum CalibrationPattern {
    public static let corner = (x: 20.0, y: 10.0), armX = 40.0, armY = 30.0, bar = 5.0
    public static let baseHeight = 2.0, stepHeight = 2.0
    /// Long arm along +X, short arm along +Y, both from `corner`.
    public static var base: [PlateRect] {
        [PlateRect(x0: corner.x, y0: corner.y, x1: corner.x + armX, y1: corner.y + bar),
         PlateRect(x0: corner.x, y0: corner.y, x1: corner.x + bar, y1: corner.y + armY)]
    }
    /// Raised step on the far half of the X arm only.
    public static var step: [PlateRect] {
        [PlateRect(x0: corner.x + armX / 2, y0: corner.y, x1: corner.x + armX, y1: corner.y + bar)]
    }
    public static func job(raster: PlateRaster, thickness: Double) -> PP1Writer.Job {
        let baseLayers = Int((baseHeight / thickness).rounded()), stepLayers = Int((stepHeight / thickness).rounded())
        let lower = EncodedLayer.rasterize(base, on: raster, contours: 1)
        let upper = EncodedLayer.rasterize(step, on: raster, contours: 1)
        return PP1Writer.Job(modelName: "resinroom-calibration-L.stl",
                             layers: Array(repeating: lower, count: baseLayers) + Array(repeating: upper, count: stepLayers),
                             preview: base)
    }
}

/// JSON written the way Workshop writes it: 4-space indent, sorted keys, and floats always with a
/// decimal point (`25.0`, `0.05000000074505806`), keeping integer/float distinctions from the source.
public indirect enum WorkshopJSON: Equatable {
    case int(Int), double(Double), string(String), bool(Bool), null
    case array([WorkshopJSON]), object([String: WorkshopJSON])

    public init(_ value: Any) {
        switch value {
        case let number as NSNumber where CFGetTypeID(number) == CFBooleanGetTypeID(): self = .bool(number.boolValue)
        case let number as NSNumber: self = CFNumberIsFloatType(number) ? .double(number.doubleValue) : .int(number.intValue)
        case let text as String: self = .string(text)
        case let list as [Any]: self = .array(list.map(WorkshopJSON.init))
        case let map as [String: Any]: self = .object(map.mapValues(WorkshopJSON.init))
        default: self = .null
        }
    }
    public static func parse(_ data: Data) throws -> WorkshopJSON { WorkshopJSON(try JSONSerialization.jsonObject(with: data)) }

    public subscript(key: String) -> WorkshopJSON? {
        get { if case .object(let map) = self { return map[key] }; return nil }
        set { if case .object(var map) = self { map[key] = newValue; self = .object(map) } }
    }

    public var data: Data { Data(render(0).utf8) }
    private func render(_ depth: Int) -> String {
        let pad = String(repeating: " ", count: 4 * (depth + 1)), close = String(repeating: " ", count: 4 * depth)
        switch self {
        case .int(let v): return String(v)
        case .double(let v): return v.isFinite ? (v == v.rounded() && abs(v) < 1e15 ? String(format: "%.1f", v) : "\(v)") : "0.0"
        case .string(let v):
            let escaped = v.unicodeScalars.map { s -> String in
                switch s {
                case "\"": return "\\\""; case "\\": return "\\\\"; case "\n": return "\\n"; case "\r": return "\\r"; case "\t": return "\\t"
                default: return s.value < 0x20 ? String(format: "\\u%04x", s.value) : String(s)
                }
            }.joined()
            return "\"\(escaped)\""
        case .bool(let v): return v ? "true" : "false"
        case .null: return "null"
        case .array(let items):
            return items.isEmpty ? "[]" : "[\n" + items.map { pad + $0.render(depth + 1) }.joined(separator: ",\n") + "\n\(close)]"
        case .object(let map):
            return map.isEmpty ? "{}" : "{\n" + map.keys.sorted().map { pad + "\"\($0)\": " + map[$0]!.render(depth + 1) }.joined(separator: ",\n") + "\n\(close)}"
        }
    }
}

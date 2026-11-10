import Foundation

/// What export needs to know about a printer: its screen, its resin presets and the Workshop file parts
/// that are copied into every print. Built-in profiles ship with the app; nothing here is user-specific.
public struct PrinterProfile: Sendable {
    /// Which print file this printer takes.
    public enum Format: Sendable { case pp1, goo(GooWriter.Printer, GooWriter.Settings) }
    public let format: Format
    /// The printer name resins are kept under (`MaterialProfile.printer`).
    public var printerKey: String { if case .goo = format { return MaterialProfile.saturn4Ultra16K }; return MaterialProfile.photonP1 }
    public var fileExtension: String { if case .goo = format { return "goo" }; return "pp1" }
    public let machine: PP1File.Machine
    /// Layer settings used when no resin is chosen: layer i uses entry i, then the last entry.
    public let layers: [PP1File.Layer]
    public let activeResin: String?
    private let entries: [String: Data]

    /// The Anycubic Photon P1, from a Photon Workshop 4.2.1 export.
    public static let photonP1: PrinterProfile = {
        do {
            let entries = ["anycubic_photon_resins.pwsp": Data(PhotonP1Data.resins.utf8),
                           "software_info.conf": Data(PhotonP1Data.softwareInfo.utf8),
                           "lcd_function.json": Data(PhotonP1Data.lcdFunction.utf8),
                           "print_info.json": Data(PhotonP1Data.printInfo.utf8),
                           "scene.slice": Data(base64Encoded: PhotonP1Data.sceneHeader) ?? Data()]
            return try PrinterProfile(entries: entries, layers: nil)
        } catch { fatalError("The built-in Photon P1 profile is unreadable: \(error)") }
    }()

    /// The Elegoo Saturn 4 Ultra 16K, with CHITUBOX's default exposure. It has no resin presets yet.
    public static let saturn4Ultra16K: PrinterProfile = {
        let printer = GooWriter.Printer.saturn4Ultra16K, settings = GooWriter.Settings()
        return PrinterProfile(goo: printer, settings: settings)
    }()

    init(goo printer: GooWriter.Printer, settings: GooWriter.Settings) {
        format = .goo(printer, settings); machine = printer.machine; activeResin = nil; entries = [:]
        layers = (0...(settings.bottomLayers + settings.transitionLayers)).map {
            PP1File.Layer(index: $0, height: Double($0) * settings.thickness, thickness: settings.thickness,
                          exposure: settings.exposure(layer: $0), liftHeight: settings.liftDistance, liftSpeed: settings.liftSpeed)
        }
    }

    /// Copies a Workshop print file's printer parts and its layer table. For adding printers.
    public init(template: PP1File) throws {
        var entries: [String: Data] = [:]
        for name in Self.copied where template.entryNames.contains(name) { entries[name] = try template.entry(name) }
        try self.init(entries: entries, layers: template.layers)
    }

    /// With no layer table, the profile's active resin preset sets one.
    init(entries: [String: Data], layers: [PP1File.Layer]?) throws {
        struct Profile: Decodable {
            struct Extern: Decodable { let active_resins: [String]? }
            let machine_type: PP1File.Machine
            let machine_extern: Extern?
        }
        guard let resins = entries["anycubic_photon_resins.pwsp"] else { throw ModelError.invalid("The printer profile has no resin list.") }
        let profile = try JSONDecoder().decode(Profile.self, from: resins)
        format = .pp1
        machine = profile.machine_type
        let active = profile.machine_extern?.active_resins?.first
        activeResin = active
        self.entries = entries
        if let layers, !layers.isEmpty {
            self.layers = layers
        } else {
            guard let preset = try WorkshopProfiles.read(resins, version: "").first(where: { $0.id == active }) else {
                throw ModelError.invalid("The printer profile's default resin isn't in its resin list.")
            }
            let s = try PP1Writer.LayerSettings(preset: preset)
            let layer = { (i: Int, exposure: Double) in
                PP1File.Layer(index: i, height: Double(i) * s.thickness, thickness: s.thickness, exposure: exposure,
                              liftHeight: s.liftHeight, liftSpeed: s.liftSpeed)
            }
            self.layers = (0..<s.bottomLayers).map { layer($0, s.bottomExposure) } + [layer(s.bottomLayers, s.exposure)]
        }
    }

    static let copied = ["anycubic_photon_resins.pwsp", "software_info.conf", "lcd_function.json", "print_info.json", "scene.slice"]

    public func entry(_ name: String) throws -> Data {
        guard let data = entries[name] else { throw ModelError.invalid("The printer profile has no \(name).") }
        return data
    }
    public var entryNames: [String] { Array(entries.keys) }

    /// The resin presets this printer comes with: Anycubic's for the P1, Elegoo's for the Saturn. Custom resins add to these.
    public func materials(version: String) throws -> [MaterialProfile] {
        guard case .pp1 = format else { return ElegooResins.saturn4Ultra16K }
        return try WorkshopProfiles.read(entry("anycubic_photon_resins.pwsp"), version: version)
    }

    /// Writes this printer's kind of print file.
    public func write(_ job: PP1Writer.Job) throws -> Data {
        if let material = job.material, material.printer != printerKey {
            throw ModelError.invalid("\(material.label) is a resin for the \(material.printer). Choose one for this printer.")
        }
        switch format {
        case .pp1: return try PP1Writer.write(job, printer: self)
        case .goo(let printer, var settings):
            if let m = job.material {
                settings.thickness = m.layerHeight; settings.exposure = m.exposure
                settings.bottomExposure = m.bottomExposure; settings.bottomLayers = m.bottomLayers
                settings.transitionLayers = m.transitionLayers; settings.profileName = m.label
            }
            return try GooWriter.write(layers: job.layers, preview: job.preview, printer: printer, settings: settings)
        }
    }
}

/// Layer and exposure settings read back from a print file, to start a custom resin from.
public struct PrintFileSettings: Sendable, Equatable {
    /// `MaterialProfile` printer name, when the file is for a printer Resinroom knows.
    public let printer: String?
    /// The resin or profile name the slicer wrote, if any.
    public let resinName: String?
    public let layerHeight: Double, exposure: Double, bottomExposure: Double
    public let bottomLayers: Int, transitionLayers: Int

    public static func read(_ url: URL) throws -> PrintFileSettings {
        switch url.pathExtension.lowercased() {
        case "goo": return try goo(Data(contentsOf: url, options: .mappedIfSafe))
        case "pp1": return try pp1(PP1File(url: url))
        default: throw ModelError.invalid("Choose a .goo or .pp1 print file.")
        }
    }

    static func goo(_ data: Data) throws -> PrintFileSettings {
        let bytes = [UInt8](data.prefix(0x400 + 2 * 290 * 290 + 2 * 116 * 116))
        let previews = 0xC2 + 2 * 116 * 116 + 2 + 2 * 290 * 290 + 2
        guard bytes.count >= previews + 167, Array(bytes[0..<4]) == Array("V3.0".utf8), Data(bytes[4..<12]) == GooWriter.magic else {
            throw ModelError.invalid("That isn’t an Elegoo .goo print file.")
        }
        func text(_ at: Int, _ n: Int) -> String { String(decoding: bytes[at..<at + n].prefix { $0 != 0 }, as: UTF8.self) }
        func u32(_ at: Int) -> Int { bytes[at..<at + 4].reduce(0) { $0 << 8 | Int($1) } }
        func float(_ at: Int) -> Double { Double(Float(bitPattern: UInt32(u32(at)))) }
        let name = text(0x5C, 32), profile = text(0x9C, 32)
        let key = name.lowercased().filter { $0.isLetter || $0.isNumber }
        return PrintFileSettings(printer: key.contains("saturn4ultra16k") ? MaterialProfile.saturn4Ultra16K : nil,
                                 resinName: profile.isEmpty ? nil : profile,
                                 layerHeight: float(previews + 22), exposure: float(previews + 26),
                                 bottomExposure: float(previews + 59), bottomLayers: u32(previews + 63),
                                 transitionLayers: Int(bytes[previews + 165]) << 8 | Int(bytes[previews + 166]))
    }

    static func pp1(_ file: PP1File) throws -> PrintFileSettings {
        guard let first = file.layers.first, let last = file.layers.last else { throw ModelError.invalid("That print file has no layers.") }
        let bottom = file.layers.prefix { $0.exposure == first.exposure }.count
        let resin = file.activeResin?.split(separator: "@").dropFirst().first.map { $0.replacingOccurrences(of: "_", with: " ").capitalized }
        return PrintFileSettings(printer: file.machine.name.contains("Photon P1") ? MaterialProfile.photonP1 : nil, resinName: resin,
                                 layerHeight: last.thickness, exposure: last.exposure, bottomExposure: first.exposure,
                                 bottomLayers: bottom, transitionLayers: 0)
    }
}

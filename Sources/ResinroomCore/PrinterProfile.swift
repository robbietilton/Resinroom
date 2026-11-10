import Foundation

/// What export needs to know about a printer: its screen, its resin presets and the Workshop file parts
/// that are copied into every print. Built-in profiles ship with the app; nothing here is user-specific.
public struct PrinterProfile: Sendable {
    /// Which print file this printer takes.
    public enum Format: Sendable { case pp1, goo(GooWriter.Printer, GooWriter.Settings) }
    public let format: Format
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

    /// The resin presets this printer offers (none yet for Elegoo).
    public func materials(version: String) throws -> [MaterialProfile] {
        guard case .pp1 = format else { return [] }
        return try WorkshopProfiles.read(entry("anycubic_photon_resins.pwsp"), version: version)
    }

    /// Writes this printer's kind of print file.
    public func write(_ job: PP1Writer.Job) throws -> Data {
        switch format {
        case .pp1: return try PP1Writer.write(job, printer: self)
        case .goo(let printer, var settings):
            if job.material != nil { throw ModelError.invalid("Resin presets aren’t supported for this printer yet.") }
            settings.profileName = "Default"
            return try GooWriter.write(layers: job.layers, preview: job.preview, printer: printer, settings: settings)
        }
    }
}

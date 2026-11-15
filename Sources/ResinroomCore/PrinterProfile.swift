import Foundation

/// What export needs to know about a printer: its screen, its resin presets and the Workshop file parts
/// that are copied into every print. Made from a `PrinterDefinition`; nothing here is user-specific.
public struct PrinterProfile: Sendable {
    /// Which print file this printer takes.
    public enum Format: Sendable { case pp1, pws, goo(GooWriter.Printer, GooWriter.Settings) }
    public let format: Format
    public let definition: PrinterDefinition
    /// The printer name resins are kept under (`MaterialProfile.printer`).
    public var printerKey: String { definition.name }
    public var fileExtension: String { definition.file.extension }
    /// How this printer takes its layers. Anycubic: Workshop draws pixel layers for printers whose screen it turns
    /// half a turn (`rotate_z` 180, as the P1) the way Resinroom's plate is; for the rest it doesn't turn them, so they
    /// are turned here. Outline layers are always in Workshop's frame.
    public var layerForm: MeshSlicer.LayerForm {
        switch format { case .pp1, .pws: break; case .goo: return .pixels }
        if definition.file.layers == .outlines { return .outlines }
        return machine.rotateZ == 180 ? .pixels : .turnedPixels
    }
    public let machine: PP1File.Machine
    /// Layer settings used when no resin is chosen: layer i uses entry i, then the last entry.
    public let layers: [PP1File.Layer]
    public let activeResin: String?
    private let entries: [String: Data]

    /// The profile for a printer, read once and kept.
    public static func of(_ definition: PrinterDefinition) throws -> PrinterProfile {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let profile = cache[definition] { return profile }
        let profile = try PrinterProfile(definition)
        cache[definition] = profile
        return profile
    }
    /// The profile for the printer with this name (`PrinterDefinition.name`).
    public static func named(_ name: String) throws -> PrinterProfile {
        guard let definition = PrinterDefinition.named(name) else { throw ModelError.invalid("Resinroom doesn’t know the \(name).") }
        return try of(definition)
    }
    nonisolated(unsafe) private static var cache: [PrinterDefinition: PrinterProfile] = [:]
    private static let cacheLock = NSLock()

    init(_ definition: PrinterDefinition) throws {
        switch definition.file.format {
        case .anycubicPP1, .anycubicPWS:
            var entries: [String: Data] = [:]
            for name in definition.file.template ?? [] { entries[name] = try definition.data(name) }
            try self.init(definition: definition, entries: entries, layers: nil)
        case .elegooGoo:
            guard let printer = definition.file.goo, let settings = definition.file.defaults else {
                throw ModelError.invalid("\(definition.name): its print file settings are incomplete.")
            }
            self.init(definition: definition, goo: printer, settings: settings)
        }
    }

    init(definition: PrinterDefinition, goo printer: GooWriter.Printer, settings: GooWriter.Settings) {
        self.definition = definition
        format = .goo(printer, settings); machine = printer.machine; activeResin = nil; entries = [:]
        layers = (0...(settings.bottomLayers + settings.transitionLayers)).map {
            PP1File.Layer(index: $0, height: Double($0) * settings.thickness, thickness: settings.thickness,
                          exposure: settings.exposure(layer: $0), liftHeight: settings.liftDistance, liftSpeed: settings.liftSpeed)
        }
    }

    /// Copies a Workshop print file's printer parts and its layer table, for the printer it was made for.
    public init(template: PP1File, definition: PrinterDefinition) throws {
        var entries: [String: Data] = [:]
        for name in Self.copied where template.entryNames.contains(name) { entries[name] = try template.entry(name) }
        try self.init(definition: definition, entries: entries, layers: template.layers)
    }

    /// With no layer table, the profile's active resin preset sets one.
    init(definition: PrinterDefinition, entries: [String: Data], layers: [PP1File.Layer]?) throws {
        struct Profile: Decodable {
            struct Extern: Decodable { let active_resins: [String]? }
            let machine_type: PP1File.Machine
            let machine_extern: Extern?
        }
        guard let resins = entries[definition.resins.file] else { throw ModelError.invalid("The printer profile has no resin list.") }
        let profile = try JSONDecoder().decode(Profile.self, from: resins)
        self.definition = definition
        format = definition.file.format == .anycubicPWS ? .pws : .pp1
        machine = profile.machine_type
        let active = profile.machine_extern?.active_resins?.first
        activeResin = active
        self.entries = entries
        if let layers, !layers.isEmpty {
            self.layers = layers
        } else {
            guard let preset = try WorkshopProfiles.read(resins, version: "", printer: definition.name, suffix: definition.file.extension)
                .first(where: { $0.id == active }) else {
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

    /// The resin presets this printer comes with, from its definition. Custom resins add to these.
    public func materials() throws -> [MaterialProfile] {
        switch definition.resins.format {
        case .photonWorkshop:
            return try WorkshopProfiles.read(entry(definition.resins.file), version: definition.resins.source,
                                             printer: definition.name, suffix: definition.file.extension)
        case .rangeTable:
            guard case .goo(_, let settings) = format else { throw ModelError.invalid("\(definition.name): a resin table needs Elegoo defaults.") }
            return try ResinTable.read(definition.data(definition.resins.file), printer: definition.name, defaults: settings)
        }
    }

    /// Writes this printer's kind of print file.
    public func write(_ job: PP1Writer.Job) throws -> Data {
        if let material = job.material, material.printer != printerKey {
            throw ModelError.invalid("\(material.label) is a resin for the \(material.printer). Choose one for this printer.")
        }
        switch format {
        case .pp1: return try PP1Writer.write(job, printer: self)
        case .pws: return try PWSWriter.write(job, printer: self)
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

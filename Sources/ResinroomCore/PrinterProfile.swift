import Foundation

/// What export needs to know about a printer: its screen, its resin presets and the Workshop file parts
/// that are copied into every print. Made from a `PrinterDefinition`; nothing here is user-specific.
public struct PrinterProfile: Sendable {
    /// Which print file this printer takes.
    public enum Format: Sendable { case pp1, goo(GooWriter.Printer, GooWriter.Settings), cxdlp(CXDLPWriter.Printer, CXDLPWriter.Settings), ctb(CTBWriter.Printer, CTBWriter.Settings) }
    public let format: Format
    public let definition: PrinterDefinition
    /// The printer name resins are kept under (`MaterialProfile.printer`).
    public var printerKey: String { definition.name }
    public var fileExtension: String { definition.file.extension }
    /// How this printer takes its layers: outlines (the Mono 4 Ultra) or pixels (everything else).
    public var layerForm: MeshSlicer.LayerForm {
        if case .pp1 = format, definition.file.layers == .outlines { return .outlines }
        return .pixels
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
        case .anycubicPP1:
            var entries: [String: Data] = [:]
            for name in definition.file.template ?? [] { entries[name] = try definition.data(name) }
            try self.init(definition: definition, entries: entries, layers: nil)
        case .elegooGoo:
            guard let printer = definition.file.goo, let settings = definition.file.defaults else {
                throw ModelError.invalid("\(definition.name): its print file settings are incomplete.")
            }
            self.init(definition: definition, format: .goo(printer, settings), machine: printer.machine, thickness: settings.thickness,
                      layerCount: settings.bottomLayers + settings.transitionLayers, exposure: settings.exposure(layer:),
                      lift: (settings.liftDistance, settings.liftSpeed))
        case .crealityCXDLP:
            guard let printer = definition.file.cxdlp, let settings = definition.file.cxdlpDefaults else {
                throw ModelError.invalid("\(definition.name): its print file settings are incomplete.")
            }
            self.init(definition: definition, format: .cxdlp(printer, settings), machine: printer.machine, thickness: settings.thickness,
                      layerCount: settings.bottomLayers + settings.transitionLayers, exposure: settings.exposure(layer:),
                      lift: (settings.liftHeight, settings.liftSpeed))
        case .chituboxCTB:
            guard let printer = definition.file.ctb, let settings = definition.file.ctbDefaults else {
                throw ModelError.invalid("\(definition.name): its print file settings are incomplete.")
            }
            self.init(definition: definition, format: .ctb(printer, settings), machine: printer.machine, thickness: settings.thickness,
                      layerCount: settings.bottomLayers + settings.transitionLayers, exposure: settings.exposure(layer:),
                      lift: (settings.liftHeight, settings.liftSpeed))
        }
    }

    /// A printer whose defaults are a bottom-and-transition rule rather than a Workshop layer table.
    init(definition: PrinterDefinition, format: Format, machine: PP1File.Machine, thickness: Double, layerCount: Int,
         exposure: (Int) -> Double, lift: (height: Double, speed: Double)) {
        self.definition = definition
        self.format = format; self.machine = machine; activeResin = nil; entries = [:]
        layers = (0...layerCount).map {
            PP1File.Layer(index: $0, height: Double($0) * thickness, thickness: thickness,
                          exposure: exposure($0), liftHeight: lift.height, liftSpeed: lift.speed)
        }
    }

    /// The default number of transition layers, for printers whose files have them (Elegoo, Creality version 4).
    public var transitionLayers: Int? {
        switch format {
        case .pp1: return nil
        case .goo(_, let s): return s.transitionLayers
        case .cxdlp(let p, let s): return p.version == 4 ? s.transitionLayers : nil
        case .ctb(_, let s): return s.transitionLayers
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
        format = .pp1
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
            let bottomLayers: Int
            switch format {
            case .goo(_, let s): bottomLayers = s.bottomLayers
            case .cxdlp(_, let s): bottomLayers = s.bottomLayers
            case .ctb(_, let s): bottomLayers = s.bottomLayers
            case .pp1: throw ModelError.invalid("\(definition.name): a resin table needs the printer's defaults.")
            }
            return try ResinTable.read(definition.data(definition.resins.file), printer: definition.name,
                                       bottomLayers: bottomLayers, transitionLayers: transitionLayers ?? 0)
        }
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
        case .cxdlp(let printer, var settings):
            if let m = job.material {
                settings.thickness = m.layerHeight; settings.exposure = m.exposure
                settings.bottomExposure = m.bottomExposure; settings.bottomLayers = m.bottomLayers
                settings.transitionLayers = printer.version == 4 ? m.transitionLayers : 0
            }
            return try CXDLPWriter.write(layers: job.layers, preview: job.preview, printer: printer, settings: settings)
        case .ctb(let printer, var settings):
            if let m = job.material {
                settings.thickness = m.layerHeight; settings.exposure = m.exposure
                settings.bottomExposure = m.bottomExposure; settings.bottomLayers = m.bottomLayers
                settings.transitionLayers = m.transitionLayers
            }
            return try CTBWriter.write(layers: job.layers, preview: job.preview, printer: printer, settings: settings)
        }
    }
}

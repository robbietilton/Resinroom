import Foundation

/// One printer Resinroom supports, read from its folder in `Printers/`: what it's called, its build volume, which
/// print file and connection it uses, and its resin presets. Adding a printer whose file format and connection are
/// already supported means adding a folder, not code. See `Printers/README.md`.
public struct PrinterDefinition: Decodable, Sendable, Identifiable, Hashable {
    /// The folder name, e.g. "anycubic-photon-p1".
    public var id: String { folder.lastPathComponent }
    /// The full name. Resins and saved printers are kept under it.
    public let name: String
    /// What a newly added printer is called.
    public let shortName: String
    /// One line for the printer list.
    public let details: String
    /// Build volume (mm) for the viewport and plate checks.
    public let plate: SIMD3<Float>
    /// Place among its maker's printers in lists: 1 first. Newer, higher-end printers come first.
    public let rank: Int
    public let file: File
    public let resins: Resins
    public let connection: Connection
    /// Where its files are.
    public let folder: URL

    public struct File: Decodable, Sendable, Hashable {
        public enum Format: String, Decodable, Sendable {
            case anycubicPP1 = "anycubic-pp1", elegooGoo = "elegoo-goo", crealityCXDLP = "creality-cxdlp", chituboxCTB = "chitubox-ctb"
        }
        public let format: Format
        /// The print file's extension.
        public let `extension`: String
        /// Anycubic: the Photon Workshop file parts copied into every print, from a Workshop export for this printer.
        public let template: [String]?
        /// Anycubic: `outlines` for printers that take outline layers (`.pwszImg`, see `PWSZ`: the Mono 4 Ultra);
        /// pixel layers otherwise.
        public let layers: Layers?
        public enum Layers: String, Decodable, Sendable { case pixels, outlines }
        /// Elegoo: the header's fixed facts, and CHITUBOX's default exposure and motion for this printer.
        public let goo: GooWriter.Printer?
        public let defaults: GooWriter.Settings?
        /// Creality: the header's fixed facts and image encoding, and CHITUBOX's default exposure and motion (`defaults`).
        public let cxdlp: CXDLPWriter.Printer?
        public let cxdlpDefaults: CXDLPWriter.Settings?
        /// CHITUBOX `.ctb` (Phrozen): the header's fixed facts, and the starting exposure and motion (`defaults`).
        public let ctb: CTBWriter.Printer?
        public let ctbDefaults: CTBWriter.Settings?

        enum CodingKeys: String, CodingKey { case format, `extension`, template, layers, goo, defaults, cxdlp, ctb }
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            format = try c.decode(Format.self, forKey: .format); `extension` = try c.decode(String.self, forKey: .extension)
            template = try c.decodeIfPresent([String].self, forKey: .template); layers = try c.decodeIfPresent(Layers.self, forKey: .layers)
            goo = try c.decodeIfPresent(GooWriter.Printer.self, forKey: .goo); cxdlp = try c.decodeIfPresent(CXDLPWriter.Printer.self, forKey: .cxdlp)
            // `defaults` holds the settings of whichever file the printer takes.
            defaults = format == .elegooGoo ? try c.decodeIfPresent(GooWriter.Settings.self, forKey: .defaults) : nil
            cxdlpDefaults = format == .crealityCXDLP ? try c.decodeIfPresent(CXDLPWriter.Settings.self, forKey: .defaults) : nil
            ctb = try c.decodeIfPresent(CTBWriter.Printer.self, forKey: .ctb)
            ctbDefaults = format == .chituboxCTB ? try c.decodeIfPresent(CTBWriter.Settings.self, forKey: .defaults) : nil
        }
    }

    public struct Resins: Decodable, Sendable, Hashable {
        public enum Format: String, Decodable, Sendable {
            /// A Photon Workshop resin library (`.pwsp`).
            case photonWorkshop = "photon-workshop"
            /// A table of the maker's recommended ranges (`resins.json`); presets use the middle of each range.
            case rangeTable = "range-table"
        }
        public let format: Format
        public let file: String
        /// Shown with the presets, e.g. "Photon Workshop 4.2.1".
        public let source: String
    }

    public struct Connection: Decodable, Sendable, Hashable {
        public enum Kind: String, Decodable, Sendable {
            /// Anycubic's LAN Mode: HTTP upload and MQTT control.
            case anycubicLAN = "anycubic-lan"
            /// Elegoo's SDCP over WebSocket.
            case elegooSDCP = "elegoo-sdcp"
            /// Creality HALOT: JSON over WebSocket on port 18188, with a password-derived token.
            case crealityHalot = "creality-halot"
            /// A ChiTu mainboard's network sending (CHITUBOX's "Network Sending"): G-code over UDP port 3000.
            case chituNetwork = "chitu-network"
            /// No network: print files are exported.
            case none
        }
        public let kind: Kind
        /// How it's recognised on the network: part of the model name it reports (Anycubic) or of its machine name,
        /// letters and digits only, lowercased (Elegoo).
        public let discovery: String?
        public let camera: Bool
        public let light: Bool
        enum CodingKeys: String, CodingKey { case kind, discovery, camera, light }
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = try c.decode(Kind.self, forKey: .kind); discovery = try c.decodeIfPresent(String.self, forKey: .discovery)
            camera = try c.decodeIfPresent(Bool.self, forKey: .camera) ?? false; light = try c.decodeIfPresent(Bool.self, forKey: .light) ?? false
        }
    }

    enum CodingKeys: String, CodingKey { case name, shortName, details, plate, rank, file, resins, connection }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name); shortName = try c.decode(String.self, forKey: .shortName)
        details = try c.decode(String.self, forKey: .details)
        let plate = try c.decode([Float].self, forKey: .plate)
        guard plate.count == 3, plate.allSatisfy({ $0 > 0 && $0.isFinite }) else {
            throw DecodingError.dataCorruptedError(forKey: .plate, in: c, debugDescription: "plate is [width, depth, height] in mm")
        }
        self.plate = SIMD3(plate[0], plate[1], plate[2])
        rank = try c.decode(Int.self, forKey: .rank)
        file = try c.decode(File.self, forKey: .file); resins = try c.decode(Resins.self, forKey: .resins)
        connection = try c.decode(Connection.self, forKey: .connection)
        guard let folder = decoder.userInfo[Self.folderKey] as? URL else { throw ModelError.invalid("A printer definition needs its folder.") }
        self.folder = folder
    }
    static let folderKey = CodingUserInfoKey(rawValue: "folder")!

    /// Reads `folder/printer.json`.
    public static func read(folder: URL) throws -> PrinterDefinition {
        let decoder = JSONDecoder(); decoder.userInfo[folderKey] = folder
        let definition = try decoder.decode(Self.self, from: Data(contentsOf: folder.appendingPathComponent("printer.json")))
        switch definition.file.format {
        case .anycubicPP1 where definition.file.template?.isEmpty != false,
             .elegooGoo where definition.file.goo == nil || definition.file.defaults == nil,
             .crealityCXDLP where definition.file.cxdlp == nil || definition.file.cxdlpDefaults == nil,
             .chituboxCTB where definition.file.ctb == nil || definition.file.ctbDefaults == nil:
            throw ModelError.invalid("\(definition.name): its print file settings are incomplete.")
        default: return definition
        }
    }

    /// A file in its folder.
    public func data(_ name: String) throws -> Data {
        guard !name.contains("/"), !name.hasPrefix(".") else { throw ModelError.invalid("\(self.name): bad file name \(name).") }
        return try Data(contentsOf: folder.appendingPathComponent(name))
    }

    /// Every printer that ships with the app: by maker, then by `rank` (newer, higher-end first).
    public static let all: [PrinterDefinition] = {
        guard let root = Bundle.module.url(forResource: "Printers", withExtension: nil),
              let folders = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
        return folders.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .compactMap { folder in
                do { return try read(folder: folder) }
                catch { assertionFailure("Printer \(folder.lastPathComponent): \(error)"); return nil }
            }
            .sorted { a, b in
                let makers = (a.name.split(separator: " ").first ?? "", b.name.split(separator: " ").first ?? "")
                return makers.0 != makers.1 ? makers.0 < makers.1 : a.rank < b.rank
            }
    }()

    public static func named(_ name: String) -> PrinterDefinition? { all.first { $0.name == name } }

    public static func == (a: Self, b: Self) -> Bool { a.folder == b.folder }
    public func hash(into hasher: inout Hasher) { hasher.combine(folder) }
}

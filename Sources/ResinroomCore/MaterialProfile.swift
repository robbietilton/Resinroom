import Foundation
import CryptoKit

public struct MaterialProfile: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let resin: String
    public let variant: String
    public let film: String
    public let layerHeight: Double
    public let exposure: Double
    public let bottomExposure: Double
    public let bottomLayers: Int
    public let temperature: Double
    public let sourceVersion: String
    public let sourceHash: String
    /// Preserve motion stages, compensation, and other currently uninterpreted vendor fields.
    public let originalPreset: Data
    /// The printer this resin's settings are for (`PrinterDefinition.name`).
    public let printer: String
    /// Layers after the bottom ones that step evenly down to the normal exposure (Elegoo .goo only).
    public let transitionLayers: Int
    /// A custom P1 resin: the factory preset it started from, whose motion settings and file entry it reuses.
    public let baseID: String?
    public var isCustom: Bool { id.hasPrefix("custom:") }
    /// The name its price is kept under: Elegoo resins carry the brand, since some share names with Anycubic's.
    public var priceKey: String { id.hasPrefix("elegoo:") ? "Elegoo " + resin : resin }
    public var label: String { "\(resin) · \(variant)" }

    public init(id: String, resin: String, variant: String, film: String, layerHeight: Double, exposure: Double,
                bottomExposure: Double, bottomLayers: Int, temperature: Double, sourceVersion: String, sourceHash: String,
                originalPreset: Data, printer: String, transitionLayers: Int = 0, baseID: String? = nil) {
        self.id = id; self.resin = resin; self.variant = variant; self.film = film; self.layerHeight = layerHeight
        self.exposure = exposure; self.bottomExposure = bottomExposure; self.bottomLayers = bottomLayers
        self.temperature = temperature; self.sourceVersion = sourceVersion; self.sourceHash = sourceHash
        self.originalPreset = originalPreset; self.printer = printer; self.transitionLayers = transitionLayers; self.baseID = baseID
    }

    enum CodingKeys: String, CodingKey {
        case id, resin, variant, film, layerHeight, exposure, bottomExposure, bottomLayers, temperature, sourceVersion,
             sourceHash, originalPreset, printer, transitionLayers, baseID
    }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), resin: try c.decode(String.self, forKey: .resin),
                  variant: try c.decode(String.self, forKey: .variant), film: try c.decode(String.self, forKey: .film),
                  layerHeight: try c.decode(Double.self, forKey: .layerHeight), exposure: try c.decode(Double.self, forKey: .exposure),
                  bottomExposure: try c.decode(Double.self, forKey: .bottomExposure), bottomLayers: try c.decode(Int.self, forKey: .bottomLayers),
                  temperature: try c.decode(Double.self, forKey: .temperature), sourceVersion: try c.decode(String.self, forKey: .sourceVersion),
                  sourceHash: try c.decode(String.self, forKey: .sourceHash), originalPreset: try c.decode(Data.self, forKey: .originalPreset),
                  printer: try c.decode(String.self, forKey: .printer),
                  transitionLayers: try c.decodeIfPresent(Int.self, forKey: .transitionLayers) ?? 0,
                  baseID: try c.decodeIfPresent(String.self, forKey: .baseID))
    }

    /// A resin made by hand or copied from a print file. On the P1 it keeps `base`'s motion settings and vendor fields
    /// and replaces only the layer height and exposures.
    public static func custom(id: String = "custom:" + UUID().uuidString, name: String, variant: String = "Custom",
                              printer: String, layerHeight: Double, exposure: Double, bottomExposure: Double,
                              bottomLayers: Int, transitionLayers: Int, base: MaterialProfile?, source: String? = nil) -> MaterialProfile {
        var root = base.flatMap { try? JSONSerialization.jsonObject(with: $0.originalPreset) as? [String: Any] } ?? [:]
        var slice = root["slicepara"] as? [String: Any] ?? ["zup_height": GooWriter.Settings().liftDistance,
                                                            "zup_speed": GooWriter.Settings().liftSpeed]
        slice["zthick"] = layerHeight; slice["exposure_time"] = exposure
        slice["bott_time"] = bottomExposure; slice["bott_layers"] = bottomLayers
        root["slicepara"] = slice
        let preset = (try? JSONSerialization.data(withJSONObject: root, options: .sortedKeys)) ?? Data()
        return MaterialProfile(id: id, resin: name, variant: variant, film: base?.film ?? "", layerHeight: layerHeight,
                               exposure: exposure, bottomExposure: bottomExposure, bottomLayers: bottomLayers,
                               temperature: base?.temperature ?? 25, sourceVersion: source ?? base?.sourceVersion ?? "",
                               sourceHash: base?.sourceHash ?? "", originalPreset: preset, printer: printer,
                               transitionLayers: transitionLayers, baseID: base.map { $0.baseID ?? $0.id })
    }
    public var isValid: Bool {
        !id.isEmpty && !resin.isEmpty && layerHeight.isFinite && layerHeight > 0 && layerHeight <= 1
            && exposure.isFinite && exposure > 0 && bottomExposure.isFinite && bottomExposure > 0
            && bottomLayers > 0 && temperature.isFinite && temperature >= -20 && temperature <= 100
    }
}

/// What a 1 kg bottle of each Photon P1 resin costs on Anycubic's US store, by the resin names the P1 profiles use.
/// The current price as listed (the store nearly always shows a sale price). Prices drift: update about twice a year.
public enum ResinPrices {
    public static let checked = "6 Nov 2026"
    public static let checkedElegoo = "10 Nov 2026"
    /// Anycubic lists 1.05 to 1.25 g/mL for its resins; 1.1 is typical.
    public static let density = 1.1
    public static let perKilogram: [String: Double] = [
        "Standard Resin": 21.99,
        "Standard Resin V2": 23.99,
        "Standard Resin+": 21.99,          // No longer sold; Standard Resin's price.
        "16K Standard Resin": 23.99,
        "ABS-Like Resin 2.0": 22.99,
        "Abs Like Resin V2": 22.99,        // ABS-Like Resin 2.0 under its older name.
        "ABS-Like Resin 3.0": 23.99,
        "ABS-Like Resin Pro 2": 28.99,
        "Water Wash Resin 2.0": 25.99,
        "Water Wash Resin+": 34.00,        // Only sold as 5 kg for $170.
        "Water Wash Abs-Like Resin 3.0": 29.99,
        "Plant Based Resin 2.0": 24.99,
        "Bio Resin": 24.29,
        "High Speed Resin 2.0": 28.99,
        "Tough Resin 2.0": 39.99,
        "Tough Resin Ultra": 31.99,
        "High Clear Resin": 39.99,
        "Texture Resin": 30.99,
        "Bjd Wear Resistant Resin": 40.99,
        "Dlp Craftsman Resin": 32.99,
        "Diy Color Mixing Resin": 28.18,   // Only listed at the EU price.
        // Elegoo's US store, 1 kg (10 Nov 2026), by the names Elegoo's resin settings use. Not sold there, so no price:
        // Thermochromic, ABS-Like Plant-based and the dental resins.
        "Elegoo Standard Resin 1.0": 18.99,
        "Elegoo Standard Resin 2.0": 19.99,
        "Elegoo ABS-Like Resin 1.0": 19.99,
        "Elegoo ABS-Like Resin 2.0": 26.99,
        "Elegoo ABS-Like Resin 3.0": 17.99,
        "Elegoo ABS-Like Resin 3.0 +": 18.99,
        "Elegoo ABS-Like Resin 3.0 Pro": 19.99,
        "Elegoo ABS-Like Ultra Resin": 21.99,
        "Elegoo Water Washable Resin": 24.99,
        "Elegoo Water Washable 2.0 Resin": 22.99,
        "Elegoo Water Washable ABS-Like Resin": 20.99,
        "Elegoo Standard Plant-based Photopolymer Resin": 20.00, // Only sold as 2 kg for $39.99.
        "Elegoo 8K Standard Photopolymer Resin": 21.99,
        "Elegoo 8K ABS-Like 3.0 Photopolymer Resin": 18.99,
        "Elegoo 8K Water Washable Photopolymer Resin": 25.99,
        "Elegoo 8K Water Washable 2.0 Photopolymer Resin": 25.99,
        "Elegoo 8K Water Washable ABS-Like Photopolymer Resin": 24.99,
        "Elegoo Tough Resin 1.0": 28.99,
    ]
}

public enum WorkshopProfiles {
    /// A Workshop resin library for one printer: `suffix` is its print file's extension, which the library names.
    public static func read(_ data: Data, version: String, printer: String, suffix: String) throws -> [MaterialProfile] {
        guard data.count <= 16*1024*1024 else { throw ModelError.invalid("Profile file exceeds 16 MB.") }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let machine = json["machine_type"] as? [String: Any], machine["key_suffix"] as? String == suffix,
              let info = json["machine_extern"] as? [String: Any],
              let presets = info["factory_resins"] as? [[String: Any]], !presets.isEmpty else {
            throw ModelError.invalid("This is not a Photon Workshop resin library for the \(printer).")
        }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let names = ["abs_like_resin_2.0": "ABS-Like Resin 2.0", "abs_like_resin_pro2": "ABS-Like Resin Pro 2",
                     "abs_like_resin_3.0": "ABS-Like Resin 3.0", "16K_standard_resin": "16K Standard Resin"]
        let variants = ["normal_print": "Normal", "high_quality_print": "High quality",
                        "normal_print_orange_red": "Orange-red · Normal", "high_quality_print_orange_red": "Orange-red · High quality"]
        var profiles: [MaterialProfile] = []
        for preset in presets {
            guard let p = preset["property"] as? [String: Any], let s = preset["slicepara"] as? [String: Any],
                  let id = p["name"] as? String,
                  let layer = s["zthick"] as? Double, let exposure = s["exposure_time"] as? Double,
                  let bottom = s["bott_time"] as? Double, let layers = s["bott_layers"] as? Int else {
                throw ModelError.invalid("A Workshop preset is missing required fields. No profiles were imported.")
            }
            // Older printers' libraries (the M5 family) start with a plain default, `standard_resin`, that names only
            // itself: its resin is its name, and it's the normal setting, on no particular film, at room temperature.
            let resin = p["resin_name"] as? String ?? id, variant = p["setting_name"] as? String ?? "normal_print"
            let film = p["film_name"] as? String ?? "", temperature = p["target_temperature"] as? Double ?? 25
            let profile = MaterialProfile(id: id, resin: names[resin] ?? resin.replacingOccurrences(of: "_", with: " ").capitalized,
                variant: variants[variant] ?? variant.replacingOccurrences(of: "_", with: " "), film: film,
                layerHeight: layer, exposure: exposure, bottomExposure: bottom, bottomLayers: layers, temperature: temperature,
                sourceVersion: version, sourceHash: hash, originalPreset: try JSONSerialization.data(withJSONObject: preset, options: .sortedKeys),
                printer: printer)
            guard profile.isValid else { throw ModelError.invalid("A Workshop preset has invalid values. No profiles were imported.") }
            profiles.append(profile)
        }
        guard Set(profiles.map(\.id)).count == profiles.count else { throw ModelError.invalid("Duplicate preset identifiers in the library.") }
        let priority = Set(names.values)
        return profiles.sorted {
            if priority.contains($0.resin) != priority.contains($1.resin) { return priority.contains($0.resin) }
            return $0.label.localizedStandardCompare($1.label) == .orderedAscending
        }
    }
}

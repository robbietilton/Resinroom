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
    public var label: String { "\(resin) · \(variant)" }
    public var isValid: Bool {
        !id.isEmpty && !resin.isEmpty && layerHeight.isFinite && layerHeight > 0 && layerHeight <= 1
            && exposure.isFinite && exposure > 0 && bottomExposure.isFinite && bottomExposure > 0
            && bottomLayers > 0 && temperature.isFinite && temperature >= -20 && temperature <= 100
    }
}

public enum WorkshopProfiles {
    public static func read(_ data: Data, version: String) throws -> [MaterialProfile] {
        guard data.count <= 16*1024*1024 else { throw ModelError.invalid("Profile file exceeds 16 MB.") }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let machine = json["machine_type"] as? [String: Any], machine["key_suffix"] as? String == "pp1",
              let info = json["machine_extern"] as? [String: Any],
              let presets = info["factory_resins"] as? [[String: Any]], !presets.isEmpty else {
            throw ModelError.invalid("This is not a Photon P1 Workshop profile library.")
        }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let names = ["abs_like_resin_2.0": "ABS-Like Resin 2.0", "abs_like_resin_pro2": "ABS-Like Resin Pro 2",
                     "abs_like_resin_3.0": "ABS-Like Resin 3.0", "16K_standard_resin": "16K Standard Resin"]
        let variants = ["normal_print": "Normal", "high_quality_print": "High quality",
                        "normal_print_orange_red": "Orange-red · Normal", "high_quality_print_orange_red": "Orange-red · High quality"]
        var profiles: [MaterialProfile] = []
        for preset in presets {
            guard let p = preset["property"] as? [String: Any], let s = preset["slicepara"] as? [String: Any],
                  let id = p["name"] as? String, let resin = p["resin_name"] as? String,
                  let variant = p["setting_name"] as? String, let film = p["film_name"] as? String,
                  let layer = s["zthick"] as? Double, let exposure = s["exposure_time"] as? Double,
                  let bottom = s["bott_time"] as? Double, let layers = s["bott_layers"] as? Int,
                  let temperature = p["target_temperature"] as? Double else {
                throw ModelError.invalid("A Workshop preset is missing required fields. No profiles were imported.")
            }
            let profile = MaterialProfile(id: id, resin: names[resin] ?? resin.replacingOccurrences(of: "_", with: " ").capitalized,
                variant: variants[variant] ?? variant.replacingOccurrences(of: "_", with: " "), film: film,
                layerHeight: layer, exposure: exposure, bottomExposure: bottom, bottomLayers: layers, temperature: temperature,
                sourceVersion: version, sourceHash: hash, originalPreset: try JSONSerialization.data(withJSONObject: preset, options: .sortedKeys))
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

import Foundation

/// Elegoo's recommended settings for its resins on the Saturn 4 Ultra 16K, from the ELEGOO Wiki's resin settings
/// table (wiki.elegoo.com/resin-settings, read 10 Nov 2026). Colours with the same settings share one entry.
/// Elegoo gives exposures as ranges; presets use the middle. It doesn't list bottom-layer or transition counts,
/// so those are CHITUBOX's defaults for this printer.
public enum ElegooResins {
    public static let source = "ELEGOO Wiki resin settings, 10 Nov 2026"
    // Resin, colours, bottom exposure range (s), normal exposure range (s), layer height (mm), rest after retract (s).
    static let saturn4Ultra16KTable: [(String, String, String, String, Double, Double)] = [
        ("Standard Resin 1.0", "Most colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("Standard Resin 1.0", "Black, Maroon", "32-37", "2.3-2.8", 0.05, 1.2),
        ("Standard Resin 2.0", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("ABS-Like Resin 1.0", "Most colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("ABS-Like Resin 1.0", "Clear", "35-40", "6-8", 0.05, 1.2),
        ("ABS-Like Resin 1.0", "Maroon", "32-37", "2.3-2.8", 0.05, 1.2),
        ("ABS-Like Resin 2.0", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("ABS-Like Resin 3.0", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("ABS-Like Resin 3.0 +", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("ABS-Like Resin 3.0 Pro", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("Water Washable Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("Water Washable 2.0 Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("Water Washable ABS-Like Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("Standard Plant-based Photopolymer Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("ABS-Like Plant-based Photopolymer Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("8K Water Washable Photopolymer Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("8K Standard Photopolymer Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("8K ABS-Like 3.0 Photopolymer Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("8K Water Washable 2.0 Photopolymer Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("8K Water Washable ABS-Like Photopolymer Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("ABS-Like Ultra Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("Tough Resin 1.0", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("Thermochromic Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("Dental Castable UV Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("Dental Orthodontic UV Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
        ("Dental Model UV Resin", "All colours", "27-32", "2.3-2.8", 0.05, 1.2),
    ]

    public static let saturn4Ultra16K: [MaterialProfile] = saturn4Ultra16KTable.map { resin, colours, bottom, normal, layer, _ in
        let defaults = GooWriter.Settings()
        let slug = (resin + " " + colours).lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        return MaterialProfile.custom(id: "elegoo:" + String(slug), name: resin, variant: colours,
                                      printer: MaterialProfile.saturn4Ultra16K, layerHeight: layer,
                                      exposure: middle(normal), bottomExposure: middle(bottom),
                                      bottomLayers: defaults.bottomLayers, transitionLayers: defaults.transitionLayers, base: nil,
                                      source: "Elegoo recommends \(bottom.replacingOccurrences(of: "-", with: "–")) s bottom, "
                                          + "\(normal.replacingOccurrences(of: "-", with: "–")) s normal; Resinroom uses the middle.")
    }

    /// The middle of a range like "27-32", or the number itself.
    static func middle(_ range: String) -> Double {
        let ends = range.split(separator: "-").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        return ends.isEmpty ? 0 : ends.reduce(0, +) / Double(ends.count)
    }
}

import Foundation

/// A printer maker's recommended resin settings as a table of ranges (a definition's `resins.json`, format
/// "range-table"). Presets use the middle of each range; bottom-layer and transition counts are the printer's defaults.
public enum ResinTable {
    struct Table: Decodable {
        struct Row: Decodable {
            let resin: String, colours: String
            /// Ranges in seconds, like "27-32", or one number.
            let bottomExposure: String, exposure: String
            let layerHeight: Double
            let restAfterRetract: Double
        }
        let source: String
        /// Who recommends these settings, for each preset's note.
        let maker: String
        let idPrefix: String
        let resins: [Row]
    }

    public static func read(_ data: Data, printer: String, bottomLayers: Int, transitionLayers: Int) throws -> [MaterialProfile] {
        let table = try JSONDecoder().decode(Table.self, from: data)
        return table.resins.map { row in
            let slug = (row.resin + " " + row.colours).lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
            return MaterialProfile.custom(id: table.idPrefix + String(slug), name: row.resin, variant: row.colours,
                                          printer: printer, layerHeight: row.layerHeight,
                                          exposure: middle(row.exposure), bottomExposure: middle(row.bottomExposure),
                                          bottomLayers: bottomLayers, transitionLayers: transitionLayers, base: nil,
                                          source: "\(table.maker) recommends \(dashed(row.bottomExposure)) s bottom, "
                                              + "\(dashed(row.exposure)) s normal"
                                              + (row.bottomExposure.contains("-") || row.exposure.contains("-") ? "; Resinroom uses the middle." : "."))
        }
    }
    private static func dashed(_ range: String) -> String { range.replacingOccurrences(of: "-", with: "–") }

    /// The middle of a range like "27-32", or the number itself.
    static func middle(_ range: String) -> Double {
        let ends = range.split(separator: "-").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        return ends.isEmpty ? 0 : ends.reduce(0, +) / Double(ends.count)
    }
}

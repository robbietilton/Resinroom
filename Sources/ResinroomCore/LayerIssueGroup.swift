import Foundation

/// Review navigation is by layer; precise findings remain available as detector-space locations.
public struct LayerIssueGroup: Sendable, Identifiable {
    public struct Finding: Sendable {
        public let layer: Int
        public let message: String
        public let isError: Bool
        public let location: SIMD2<Double>?
        public init(layer: Int, message: String, isError: Bool, location: SIMD2<Double>? = nil) {
            self.layer = layer; self.message = message; self.isError = isError; self.location = location
        }
    }
    public let layer: Int
    public var id: String { "layer-\(layer)" }
    public let isError: Bool
    public let summary: String
    public let locations: [SIMD2<Double>]
    public static func grouped(_ findings: [Finding]) -> [LayerIssueGroup] {
        Dictionary(grouping: findings, by: \.layer).sorted { $0.key < $1.key }.map { layer, items in
            var counts: [String: Int] = [:], order: [String] = [], seen = Set<SIMD2<Double>>()
            var locations: [SIMD2<Double>] = []
            for item in items {
                if counts[item.message] == nil { order.append(item.message) }
                counts[item.message, default: 0] += 1
                if let point = item.location, (0...1).contains(point.x), (0...1).contains(point.y), seen.insert(point).inserted {
                    locations.append(point)
                }
            }
            return LayerIssueGroup(layer: layer, isError: items.contains { $0.isError },
                summary: order.map { counts[$0, default: 0] > 1 ? "\($0) × \(counts[$0]!)" : $0 }.joined(separator: " · "),
                locations: locations)
        }
    }
}

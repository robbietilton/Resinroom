import Foundation
import simd

/// Bounded, sampled solid-volume neighborhood. Geometry columns are shared across nearby
/// candidates and heights, avoiding a fresh set of point-in-solid queries per sample.
/// This is original conservative calibration; it does not reproduce PreForm resin profiles.
struct SupportNeighborhood {
    let world: SupportGeometry
    let origin: SIMD2<Double>
    private var columns: [SIMD2<Int>: [(Double, Double)]] = [:]
    static let transitionHeight = 3.0
    private static let pitch = 0.75
    private var cachedIntervals = 0
    private static let kernel: [(SIMD2<Int>, Double)] = (-1...1).flatMap { x in
        (-1...1).map { y in (SIMD2(x,y),sqrt(2.25-Double(x*x+y*y)*pitch*pitch)) }
    }
    init(world: SupportGeometry, origin: SIMD2<Double>) { self.world=world; self.origin=origin }

    static func transitionReach(ordinary: Double, start: Double, rise: Double?) -> Double {
        guard let rise else { return ordinary }
        let t = min(1,max(0,rise/transitionHeight)), smooth = t*t*(3-2*t)
        return min(start,ordinary)+(ordinary-min(start,ordinary))*smooth
    }

    /// Precomputes all unique 9-column solid interval queries needed for `points` in parallel across all cores,
    /// keeping the exact same cache bounds and deterministic results as lazy population.
    mutating func prefetch(points: [SIMD3<Double>]) {
        guard !points.isEmpty else { return }
        var needed = Set<SIMD2<Int>>()
        needed.reserveCapacity(min(100_000, points.count))
        for point in points {
            let home = SIMD2(Int(((point.x - origin.x) / Self.pitch).rounded()), Int(((point.y - origin.y) / Self.pitch).rounded()))
            for (offset, _) in Self.kernel {
                let key = home &+ offset
                if columns[key] == nil { needed.insert(key) }
                if needed.count >= 100_000 { break }
            }
            if needed.count >= 100_000 { break }
        }
        guard !needed.isEmpty else { return }
        let keys = needed.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        let world = world, origin = origin, pitch = Self.pitch
        let chunks = Parallel.ranges(count: keys.count, size: 128)
        let computed = (try? Parallel.map(count: chunks.count) { c -> [[(Double, Double)]] in
            chunks[c].map { i in
                let key = keys[i]
                return world.solidIntervals(x: origin.x + Double(key.x) * pitch, y: origin.y + Double(key.y) * pitch)
            }
        }) ?? []
        var idx = 0
        for chunk in computed {
            for spans in chunk {
                let key = keys[idx]; idx += 1
                if columns.count < 100_000 && cachedIntervals + spans.count <= 200_000 {
                    columns[key] = spans; cachedIntervals += spans.count
                } else {
                    return
                }
            }
        }
    }

    mutating func multiplier(at point: SIMD3<Double>) -> Double {
        let home = SIMD2(Int(((point.x-origin.x)/Self.pitch).rounded()),Int(((point.y-origin.y)/Self.pitch).rounded()))
        var occupied = 0.0, volume = 0.0
        for (offset,half) in Self.kernel {
            let key = home &+ offset
            let spans: [(Double,Double)]
            if let known = columns[key] { spans=known }
            else {
                spans=world.solidIntervals(x:origin.x+Double(key.x)*Self.pitch,y:origin.y+Double(key.y)*Self.pitch)
                // Bound additional memory; uncached columns still produce the same answer.
                if columns.count < 100_000 && cachedIntervals+spans.count <= 200_000 {
                    columns[key]=spans; cachedIntervals += spans.count
                }
            }
            let lo=point.z-half,hi=point.z+half
            for (a,b) in spans where a < hi && b > lo { occupied += min(b,hi)-max(a,lo) }
            volume += 2*half
        }
        let curvature = 1-2*occupied/volume
        // Thin/convex neighborhoods get a modest tightening. Never loosen existing
        // coverage based on an approximate volume query (especially on imperfect meshes).
        return 1-0.10*min(1,max(0,curvature))
    }
}

import Foundation
import simd

/// Slices plate objects into hard-edged P1 layers. Each layer is cut at its mid-height; pixels whose
/// centres have non-zero winding are exposed, so overlapping parts merge and correctly wound holes stay open.
/// Optional antialiasing uses four sub-scanlines per row with exact horizontal coverage, mapped to 4-bit grey.
/// No supports or shrinkage compensation: parts must sit flat on the plate.
public struct MeshSlicer: Sendable {
    struct Triangle { var a, b, c: SIMD3<Double>; var zMin, zMax: Double }
    struct Segment { var p, q: SIMD2<Double> } // Oriented so the solid is on the left (CCW outer boundaries).

    private let triangles: [Triangle] // Sorted by zMin.
    public let height: Double

    public init(objects: [SceneObject]) throws {
        var triangles: [Triangle] = []
        for object in objects {
            let m = object.transform.matrix, mesh = object.mesh
            let world = mesh.positions.map { p -> SIMD3<Double> in let w = m * SIMD4(p, 1); return SIMD3(Double(w.x), Double(w.y), Double(w.z)) }
            for i in stride(from: 0, to: mesh.indices.count, by: 3) {
                let a = world[Int(mesh.indices[i])], b = world[Int(mesh.indices[i + 1])], c = world[Int(mesh.indices[i + 2])]
                triangles.append(Triangle(a: a, b: b, c: c, zMin: min(a.z, b.z, c.z), zMax: max(a.z, b.z, c.z)))
            }
        }
        guard !triangles.isEmpty else { throw ModelError.invalid("There is nothing on the plate to slice.") }
        guard triangles.allSatisfy({ $0.zMin >= -0.001 }) else { throw ModelError.invalid("A part extends below the plate. Drop it to the plate first.") }
        self.triangles = triangles.sorted { $0.zMin < $1.zMin }
        height = triangles.map(\.zMax).max() ?? 0
    }

    public func layerCount(thickness: Double) -> Int { max(Int((height / thickness).rounded(.up)), 1) }

    /// Cross-section segments at height `z`.
    func segments(at z: Double) -> [Segment] {
        var out: [Segment] = []
        // Binary search the first triangle that could start above z, then scan back over candidates.
        var lo = 0, hi = triangles.count
        while lo < hi { let mid = (lo + hi) / 2; if triangles[mid].zMin <= z { lo = mid + 1 } else { hi = mid } }
        for t in triangles[..<lo] where t.zMax > z {
            var points: [SIMD3<Double>] = []
            for (u, v) in [(t.a, t.b), (t.b, t.c), (t.c, t.a)] where (u.z <= z) != (v.z <= z) {
                points.append(u + (v - u) * ((z - u.z) / (v.z - u.z)))
            }
            guard points.count == 2 else { continue }
            let normal = simd_cross(t.b - t.a, t.c - t.a)
            var p = SIMD2(points[0].x, points[0].y), q = SIMD2(points[1].x, points[1].y)
            let d = q - p
            // Outward normal must point to the right of travel: (d.y, -d.x)·n > 0.
            if d.y * normal.x - d.x * normal.y < 0 { swap(&p, &q) }
            if simd_length_squared(q - p) > 1e-18 { out.append(Segment(p: p, q: q)) }
        }
        return out
    }

    public func layer(_ index: Int, thickness: Double, raster: PlateRaster, antialias: Bool = false) -> EncodedLayer {
        let segments = segments(at: (Double(index) + 0.5) * thickness)
        if antialias { return antialiased(segments, raster: raster) }
        // Bucket each segment's crossings by row (pixel centres, half-open in y).
        var crossings = [[(x: Double, winding: Int)]](repeating: [], count: raster.height)
        for s in segments where s.p.y != s.q.y {
            let (lowY, highY) = (min(s.p.y, s.q.y), max(s.p.y, s.q.y))
            let winding = s.q.y < s.p.y ? 1 : -1 // Downward edges are left boundaries of CCW outlines.
            for row in raster.rows(lowY, highY) {
                let y = raster.y(row: row) + raster.pitchY / 2
                crossings[row].append((s.p.x + (s.q.x - s.p.x) * (y - s.p.y) / (s.q.y - s.p.y), winding))
            }
        }
        var runs: [(level: UInt8, count: Int)] = []
        func emit(_ level: UInt8, _ count: Int) {
            guard count > 0 else { return }
            if let last = runs.last, last.level == level { runs[runs.count - 1].count += count } else { runs.append((level, count)) }
        }
        var lit = 0, minC = Int.max, maxC = -1, minR = Int.max, maxR = -1
        for row in 0..<raster.height {
            var cursor = 0, winding = 0, start = 0.0
            for crossing in crossings[row].sorted(by: { $0.x < $1.x }) {
                let before = winding; winding += crossing.winding
                if before == 0 && winding != 0 { start = crossing.x }
                else if before != 0 && winding == 0 {
                    let columns = raster.columns(start, crossing.x)
                    let from = max(columns.lowerBound, cursor)
                    guard columns.upperBound > from else { continue }
                    emit(0, from - cursor); emit(0xf, columns.upperBound - from); lit += columns.upperBound - from
                    minC = min(minC, from); maxC = max(maxC, columns.upperBound - 1); minR = min(minR, row); maxR = row
                    cursor = columns.upperBound
                }
            }
            emit(0, raster.width - cursor)
        }
        let bounds = maxC < 0 ? nil : PlateRect(x0: raster.x(column: minC), y0: raster.y(row: minR),
                                                x1: raster.x(column: maxC + 1), y1: raster.y(row: maxR + 1))
        return EncodedLayer(image: PW0.encode(runs: runs), litPixels: lit, bounds: bounds, contours: Self.loops(segments))
    }

    static let subrows = 4

    /// Filled x-intervals (non-zero winding) along a horizontal line at `y`.
    static func spans(_ crossings: [(x: Double, winding: Int)]) -> [(Double, Double)] {
        var out: [(Double, Double)] = [], winding = 0, start = 0.0
        for crossing in crossings.sorted(by: { $0.x < $1.x }) {
            let before = winding; winding += crossing.winding
            if before == 0 && winding != 0 { start = crossing.x } else if before != 0 && winding == 0 { out.append((start, crossing.x)) }
        }
        return out
    }

    private func antialiased(_ segments: [Segment], raster: PlateRaster) -> EncodedLayer {
        let n = Self.subrows, lines = raster.height * n, pitch = raster.pitchY / Double(n)
        let sub = PlateRaster(width: 1, height: lines, pitchX: 1, pitchY: pitch)
        var crossings = [[(x: Double, winding: Int)]](repeating: [], count: lines)
        for s in segments where s.p.y != s.q.y {
            let winding = s.q.y < s.p.y ? 1 : -1
            for line in sub.rows(min(s.p.y, s.q.y), max(s.p.y, s.q.y)) {
                let y = sub.y(row: line) + pitch / 2
                crossings[line].append((s.p.x + (s.q.x - s.p.x) * (y - s.p.y) / (s.q.y - s.p.y), winding))
            }
        }
        var coverage = [Double](repeating: 0, count: raster.width)
        var runs: [(level: UInt8, count: Int)] = []
        func emit(_ level: UInt8, _ count: Int) {
            guard count > 0 else { return }
            if let last = runs.last, last.level == level { runs[runs.count - 1].count += count } else { runs.append((level, count)) }
        }
        let half = Double(raster.width) / 2
        var lit = 0, minC = Int.max, maxC = -1, minR = Int.max, maxR = -1
        for row in 0..<raster.height {
            var low = Int.max, high = Int.min // Columns touched this row.
            for k in 0..<n {
                for (x0, x1) in Self.spans(crossings[row * n + k]) {
                    // Pixel-space coordinates; each sub-row contributes 1/n of a pixel's height.
                    let a = max(x0 / raster.pitchX + half, 0), b = min(x1 / raster.pitchX + half, Double(raster.width))
                    guard b > a else { continue }
                    let first = Int(a), last = min(Int(b.rounded(.up)) - 1, raster.width - 1)
                    for c in first...last { coverage[c] += (min(b, Double(c + 1)) - max(a, Double(c))) / Double(n) }
                    low = min(low, first); high = max(high, last + 1)
                }
            }
            guard low < high else { emit(0, raster.width); continue }
            emit(0, low)
            for c in low..<high {
                let level = UInt8(min(max((coverage[c] * 15).rounded(), 0), 15)); coverage[c] = 0
                emit(level, 1)
                if level > 0 { lit += 1; minC = min(minC, c); maxC = max(maxC, c); minR = min(minR, row); maxR = row }
            }
            emit(0, raster.width - high)
        }
        let bounds = maxC < 0 ? nil : PlateRect(x0: raster.x(column: minC), y0: raster.y(row: minR),
                                                x1: raster.x(column: maxC + 1), y1: raster.y(row: maxR + 1))
        return EncodedLayer(image: PW0.encode(runs: runs), litPixels: lit, bounds: bounds, contours: Self.loops(segments))
    }

    /// Number of closed outlines, found by chaining segment endpoints (quantized to 0.1 µm).
    static func loops(_ segments: [Segment]) -> Int {
        func key(_ p: SIMD2<Double>) -> SIMD2<Int64> { SIMD2(Int64((p.x * 10_000).rounded()), Int64((p.y * 10_000).rounded())) }
        var next: [SIMD2<Int64>: [Int]] = [:]
        for (i, s) in segments.enumerated() { next[key(s.p), default: []].append(i) }
        var used = [Bool](repeating: false, count: segments.count), count = 0
        for start in segments.indices where !used[start] {
            count += 1; var current = start
            while !used[current] {
                used[current] = true
                guard let candidates = next[key(segments[current].q)], let n = candidates.first(where: { !used[$0] }) else { break }
                current = n
            }
        }
        return count
    }
}

/// Slices the plate and packages it with a Workshop template's printer/resin settings.
public enum PlateExport {
    public static func export(_ objects: [SceneObject], template: PP1File, material: MaterialProfile? = nil, antialias: Bool = false,
                              progress: @escaping @Sendable (Double) -> Void = { _ in },
                              isCancelled: @escaping @Sendable () -> Bool = { false }) throws -> Data {
        guard !objects.isEmpty else { throw ModelError.invalid("There is nothing on the plate to export.") }
        for object in objects {
            let b = object.worldBounds
            guard BuildPlate.contains(b) else { throw ModelError.invalid("“\(object.name)” is outside the build volume.") }
            // Without supports, anything not resting on the plate would print into the vat.
            guard b.minimum.z <= 0.01 else {
                throw ModelError.invalid("“\(object.name)” is floating above the plate. Supports aren’t available yet; use Drop to plate.")
            }
        }
        let raster = PlateRaster(machine: template.machine)
        guard let templateThickness = template.layers.last?.thickness else { throw ModelError.invalid("The template has no layers.") }
        let thickness = try material.map { try PP1Writer.LayerSettings(preset: $0).thickness } ?? templateThickness
        let slicer = try MeshSlicer(objects: objects)
        let count = slicer.layerCount(thickness: thickness)
        let results = LayerResults(count: count)
        DispatchQueue.concurrentPerform(iterations: count) { i in
            guard !isCancelled() else { return }
            results.set(i, slicer.layer(i, thickness: thickness, raster: raster, antialias: antialias))
            progress(results.fraction)
        }
        guard !isCancelled() else { throw CancellationError() }
        let preview = objects.map(\.worldBounds).map { PlateRect(x0: Double($0.minimum.x), y0: Double($0.minimum.y), x1: Double($0.maximum.x), y1: Double($0.maximum.y)) }
        let name = objects.count == 1 ? objects[0].name : "\(objects.count) parts"
        return try PP1Writer.write(PP1Writer.Job(modelName: name, layers: results.layers.map { $0! }, preview: preview, material: material), template: template)
    }
}

final class LayerResults: @unchecked Sendable {
    private let lock = NSLock()
    private var done = 0
    private(set) var layers: [EncodedLayer?]
    init(count: Int) { layers = Array(repeating: nil, count: count) }
    func set(_ index: Int, _ layer: EncodedLayer) { lock.lock(); layers[index] = layer; done += 1; lock.unlock() }
    var fraction: Double { lock.lock(); defer { lock.unlock() }; return Double(done) / Double(max(layers.count, 1)) }
}

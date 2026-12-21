import Foundation
import simd

/// Slices plate objects into hard-edged P1 layers. Each layer is cut at its mid-height; pixels whose
/// centres have non-zero winding are exposed, so overlapping parts merge and correctly wound holes stay open.
/// Optional antialiasing uses four sub-scanlines per row with exact horizontal coverage, mapped to 4-bit grey.
/// No supports or shrinkage compensation: parts must sit flat on the plate.
public struct MeshSlicer: Sendable {
    // Keep transformed points once, including double-precision hole cutters. Sorting and
    // retaining three padded Double vectors per triangle dominated dense-plate memory.
    private struct Triangle { let a, b, c: Int32; var cuts = false; let zMin, zMax: Double }
    private let vertices: [SIMD3<Double>]
    struct Segment { // Oriented so the solid is on the left (CCW outer boundaries).
        var p, q: SIMD2<Double>
        var cuts = false
        /// A hole counts separately from the solid, so it removes material without adding any outside the part.
        var weight: Int { (q.y < p.y ? 1:-1)*(cuts ? MeshSlicer.cutWeight:1) }
    }
    static let cutWeight = 1 << 20

    private let triangles: [Triangle] // Sorted by zMin.
    public let height: Double
    /// Height slabs, each listing (in sorted order) the triangles that reach into it, so a cut at one height looks only
    /// at triangles near it instead of every triangle starting below it.
    private let slabLow: Double, slabHeight: Double
    private let slabStarts: [Int32], slabItems: [Int32]

    var indexBytes: Int {
        vertices.count * MemoryLayout<SIMD3<Double>>.stride + triangles.count * MemoryLayout<Triangle>.stride
            + (slabStarts.count + slabItems.count) * MemoryLayout<Int32>.stride
    }

    public init(objects: [SceneObject]) throws { try self.init(objects: objects, sourceLift: 0) }

    /// Internal offset for independently lifted objects; physical geometry must still be above the plate.
    /// `keeping`, given the full height, names the only heights that will be cut. Triangles nowhere near them are left
    /// out, so a pass that looks at a few layers doesn't set up all of them. Cuts at those heights come out the same.
    init(objects: [SceneObject], sourceLift: Double, keeping: ((Double) -> [ClosedRange<Double>])? = nil) throws {
        guard sourceLift.isFinite, sourceLift >= 0 else { throw ModelError.invalid("Invalid slicing origin.") }
        let objects = objects.filter(\.isVisible)
        var vertices: [SIMD3<Double>] = []
        var triangles: [Triangle] = [], cutters: [Triangle] = []
        let meshes = objects.flatMap { [$0.mesh, $0.innerShell].compactMap { $0 } }
        let sides = 24
        let cutterCount = objects.reduce(0) { $0 + $1.activeHoles.count * sides * 4 }
        let vertexCount = meshes.reduce(cutterCount * 3) { $0 + $1.positions.count }
        let triangleCount = meshes.reduce(cutterCount) { $0 + $1.triangleCount }
        guard max(vertexCount, triangleCount) < Int(Int32.max) else {
            throw ModelError.invalid("Too much geometry to slice. Split the plate.")
        }
        struct Part: Sendable { let mesh: Mesh, matrix: simd_float4x4, vertex: Int, triangle: Int }
        var list: [Part] = [], firstVertex = 0, firstTriangle = 0
        for object in objects {
            guard !object.hollowIsPending else { throw ModelError.invalid("“\(object.name)” is still being hollowed. Try again in a moment.") }
            let m = object.transform.matrix
            for mesh in [object.mesh,object.innerShell].compactMap({ $0 }) {
                list.append(Part(mesh: mesh, matrix: m, vertex: firstVertex, triangle: firstTriangle))
                firstVertex += mesh.positions.count; firstTriangle += mesh.triangleCount
            }
        }
        let parts = list, modelVertices = firstVertex, modelTriangles = firstTriangle
        vertices = [SIMD3<Double>](unsafeUninitializedCapacity: vertexCount) { buffer, initialized in
            if let base = buffer.baseAddress {
                let out = Parallel.Shared(base)
                for part in parts {
                    let pieces = Parallel.pieces(count: part.mesh.positions.count)
                    Parallel.each(pieces.count) { piece in
                        part.mesh.positions.withUnsafeBufferPointer { positions in
                            for i in pieces[piece] {
                                let w = part.matrix * SIMD4(positions[i], 1)
                                out.pointer[part.vertex + i] = SIMD3(Double(w.x), Double(w.y), Double(w.z))
                            }
                        }
                    }
                }
            }
            initialized = modelVertices
        }
        try Task.checkCancellation()
        let points = vertices
        /// Triangle `n` of all the parts' together.
        @Sendable func face(_ n: Int) -> Triangle {
            var k = parts.count - 1
            while parts[k].triangle > n { k -= 1 }
            let part = parts[k], i = 3 * (n - part.triangle)
            let a = part.vertex + Int(part.mesh.indices[i]), b = part.vertex + Int(part.mesh.indices[i+1]), c = part.vertex + Int(part.mesh.indices[i+2])
            let az = points[a].z, bz = points[b].z, cz = points[c].z
            return Triangle(a: Int32(a), b: Int32(b), c: Int32(c), zMin: min(az,bz,cz), zMax: max(az,bz,cz))
        }
        for object in objects {
            for cylinder in object.holeCylinders() {
                for (a,b,c) in cylinder.triangles(sides: sides) {
                    let i = Int32(vertices.count)
                    vertices.append(a); vertices.append(b); vertices.append(c)
                    cutters.append(Triangle(a: i, b: i+1, c: i+2, cuts: true, zMin: min(a.z,b.z,c.z), zMax: max(a.z,b.z,c.z)))
                }
            }
        }
        self.vertices = vertices
        try Task.checkCancellation()
        guard modelTriangles > 0 else { throw ModelError.invalid("There is nothing on the plate to slice.") }
        let reach = Self.extent(modelTriangles, face)
        guard reach.low + sourceLift >= -0.001 else { throw ModelError.invalid("A part extends below the plate. Drop it to the plate first.") }
        height = reach.high
        let sorted: [Triangle], extent: (low: Double, high: Double, spans: Double)
        if cutterCount == 0, keeping == nil, modelTriangles >= 100_000 {
            // Settle the order first and then write each triangle once, straight into its place.
            let order = try Self.orderByHeight(modelTriangles) { Float(face($0).zMin) }
            sorted = Parallel.array(count: modelTriangles) { range, out in for i in range { out[i] = face(Int(order[i])) } }
            extent = reach
        } else {
            triangles = Parallel.array(count: modelTriangles) { range, out in for i in range { out[i] = face(i) } }
            triangles += cutters; cutters = []
            if let keeping {
                var ranges: [ClosedRange<Double>] = []
                for r in keeping(height).sorted(by: { $0.lowerBound < $1.lowerBound }) {
                    if let last = ranges.last, r.lowerBound <= last.upperBound { ranges[ranges.count - 1] = last.lowerBound...max(last.upperBound, r.upperBound) }
                    else { ranges.append(r) }
                }
                triangles.removeAll { t in
                    var lo = 0, hi = ranges.count
                    while lo < hi { let mid = (lo + hi) / 2; if ranges[mid].upperBound < t.zMin { lo = mid + 1 } else { hi = mid } }
                    return lo == ranges.count || ranges[lo].lowerBound > t.zMax
                }
            }
            // Sorting small (height, index) pairs and moving each triangle once is much quicker than sorting the triangles
            // themselves. Ties keep their original order, as a stable sort of the triangles would.
            struct Key { var z: Double; var i: Int32 }
            var order = triangles.indices.map { Key(z: triangles[$0].zMin, i: Int32($0)) }
            order.sort { a,b in a.z < b.z || (a.z == b.z && a.i < b.i) }
            try Task.checkCancellation()
            sorted = order.map { triangles[Int($0.i)] }
            triangles = []
            let all = sorted
            extent = Self.extent(all.count) { all[$0] }
        }
        self.triangles = sorted
        let low = sorted.first?.zMin ?? 0, high = sorted.isEmpty ? 0 : extent.high
        // Long, thin vertical faces can otherwise end up in thousands of slabs
        // each. Bound total references by reducing slab count, never omitting a face.
        // A triangle touches at most two end slabs plus its span in whole slabs.
        let spans = extent.spans / max(high - low, 1e-9)
        let budget = min(Int(Int32.max), max(4_000_000, sorted.count * 12))
        let limit = Double(max(0, budget - 2 * sorted.count)) / max(1, spans)
        let slabs = max(1, min(4096, sorted.count / 64, Int(limit)))
        let slabHeight = max((high - low) / Double(slabs), 1e-9)
        @Sendable func slab(_ z: Double) -> Int { min(slabs - 1, max(0, Int((z - low) / slabHeight))) }
        // Each piece counts the slabs its triangles reach, then lists them after the pieces before it, so every slab
        // keeps the sorted order.
        let pieces = Parallel.pieces(count: sorted.count)
        let counts = try Parallel.map(count: pieces.count) { piece -> [Int32] in
            var n = [Int32](repeating: 0, count: slabs + 2)
            sorted.withUnsafeBufferPointer { t in
                for i in pieces[piece] { n[slab(t[i].zMin)] += 1; n[slab(t[i].zMax) + 1] -= 1 }
            }
            for k in 1...slabs { n[k] += n[k - 1] }
            return n
        }
        try Task.checkCancellation()
        var starts = [Int32](repeating: 0, count: slabs + 1), nexts = counts, total: Int32 = 0
        for k in 0..<slabs {
            for piece in pieces.indices { nexts[piece][k] = total; total += counts[piece][k] }
            starts[k + 1] = total
        }
        let begins = nexts
        let items = [Int32](unsafeUninitializedCapacity: Int(total)) { buffer, initialized in
            if let base = buffer.baseAddress {
                let out = Parallel.Shared(base)
                Parallel.each(pieces.count) { piece in
                    var next = begins[piece]
                    sorted.withUnsafeBufferPointer { t in
                        for i in pieces[piece] {
                            for k in slab(t[i].zMin)...slab(t[i].zMax) { out.pointer[Int(next[k])] = Int32(i); next[k] += 1 }
                        }
                    }
                }
            }
            initialized = Int(total)
        }
        slabLow = low; self.slabHeight = slabHeight; slabStarts = starts; slabItems = items
    }

    /// The lowest and highest triangle, and all their heights added up.
    private static func extent(_ count: Int, _ face: @Sendable (Int) -> Triangle) -> (low: Double, high: Double, spans: Double) {
        let pieces = Parallel.pieces(count: count)
        let found = (try? Parallel.map(count: pieces.count) { piece -> (low: Double, high: Double, spans: Double) in
            var low = Double.infinity, high = -Double.infinity, spans = 0.0
            for i in pieces[piece] { let t = face(i); low = min(low, t.zMin); high = max(high, t.zMax); spans += t.zMax - t.zMin }
            return (low, high, spans)
        }) ?? []
        var low = Double.infinity, high = -Double.infinity, spans = 0.0
        for piece in found { low = min(low, piece.low); high = max(high, piece.high); spans += piece.spans }
        return (low, high, spans)
    }

    /// Large model-only inputs have exact Float heights (widened at transform).
    /// Three stable radix passes preserve source order at ties. Hole cutters
    /// originate in Double precision and take the comparison sort instead.
    static func orderByHeight(_ count: Int, _ height: @Sendable (Int) -> Float) throws -> [UInt32] {
        struct Entry { let key, index: UInt32 }
        var order: [Entry] = Parallel.array(count: count) { range, out in
            for i in range {
                let height = height(i)
                // Both signed zeros compare equal. Flip negatives into increasing order.
                let bits = height == 0 ? 0 : height.bitPattern
                out[i] = Entry(key: height < 0 ? ~bits : bits ^ 0x8000_0000, index: UInt32(i))
            }
        }
        let pieces = Parallel.pieces(count: count)
        for shift in [UInt32(0), 11, 22] {
            try Task.checkCancellation()
            // Each piece places its entries after those of earlier pieces with the same digits, which keeps the pass stable.
            let source = order
            let counts = try Parallel.map(count: pieces.count) { piece -> [Int] in
                var n = [Int](repeating: 0, count: 2048)
                source.withUnsafeBufferPointer { s in for i in pieces[piece] { n[Int((s[i].key >> shift) & 2047)] += 1 } }
                return n
            }
            var offsets = counts, total = 0
            for digit in 0..<2048 { for piece in pieces.indices { offsets[piece][digit] = total; total += counts[piece][digit] } }
            let begins = offsets
            order = [Entry](unsafeUninitializedCapacity: count) { buffer, initialized in
                let out = Parallel.Shared(buffer.baseAddress!)
                Parallel.each(pieces.count) { piece in
                    var next = begins[piece]
                    source.withUnsafeBufferPointer { s in
                        for i in pieces[piece] {
                            let digit = Int((s[i].key >> shift) & 2047)
                            out.pointer[next[digit]] = s[i]; next[digit] += 1
                        }
                    }
                }
                initialized = count
            }
        }
        try Task.checkCancellation()
        return order.map(\.index)
    }

    public func layerCount(thickness: Double) -> Int { max(Int((height / thickness).rounded(.up)), 1) }

    /// Cross-section segments at height `z`.
    func segments(at z: Double) -> [Segment] {
        var out: [Segment] = []
        // Only the triangles in z's slab: the same ones (zMin <= z < zMax), in the same order, as scanning them all.
        let slabs = slabStarts.count - 1
        guard z >= slabLow, slabs > 0 else { return out }
        let k = min(slabs - 1, Int((z - slabLow) / slabHeight))
        let range = Int(slabStarts[k])..<Int(slabStarts[k+1])
        out.reserveCapacity(min(range.count, 16384))
        // Exactly two edges cross this half-open plane. Keep AB, BC, CA order
        // and interpolate low-to-high so shared edges agree down to the last bit.
        func intersection(_ u: SIMD3<Double>, _ v: SIMD3<Double>) -> SIMD2<Double> {
            let (low, high) = u.z < v.z ? (u, v) : (v, u)
            let hit = low + (high - low) * ((z - low.z) / (high.z - low.z))
            return SIMD2(hit.x, hit.y)
        }
        for i in slabItems[range] {
            let t = triangles[Int(i)]
            guard t.zMin <= z, t.zMax > z else { continue }
            let a = vertices[Int(t.a)], b = vertices[Int(t.b)], c = vertices[Int(t.c)]
            let ab = (a.z <= z) != (b.z <= z), bc = (b.z <= z) != (c.z <= z)
            var p = ab ? intersection(a,b) : intersection(b,c)
            var q = ab && bc ? intersection(b,c) : intersection(c,a)
            let normal = simd_cross(b - a, c - a)
            let d = q - p
            // Outward normal must point to the right of travel: (d.y, -d.x)·n > 0.
            if d.y * normal.x - d.x * normal.y < 0 { swap(&p, &q) }
            if simd_length_squared(q - p) > 1e-18 { out.append(Segment(p: p, q: q, cuts: t.cuts)) }
        }
        return out
    }

    /// A filled circle or hexagon drawn with the part (support pillars, tips and pad), in plate mm.
    /// When `cuts` is true, it punches a hole through the support layer (e.g. perforated base) without cutting the part.
    /// When `foot` is true, it is unioned back on top of `cuts` (localized solid pillar footing on a honeycomb base).
    public struct Disc: Sendable, Equatable {
        public var x, y, r: Double
        public var cuts: Bool
        public var hex: Bool
        public var foot: Bool
        public var rotation: Double
        public init(x: Double, y: Double, r: Double, cuts: Bool = false, hex: Bool = false, foot: Bool = false, rotation: Double = 0) {
            self.x = x; self.y = y; self.r = r; self.cuts = cuts; self.hex = hex; self.foot = foot; self.rotation = rotation
        }
        /// Horizontal span `(x0, x1)` of this disc (or regular 6-sided hex) at scanline `y`, or nil if `y` misses it.
        func span(at y: Double) -> (Double, Double)? {
            guard r > 0, abs(y - self.y) < r else { return nil }
            if !hex {
                let dy = y - self.y, half = (r * r - dy * dy).squareRoot()
                return half > 0 ? (x - half, x + half) : nil
            }
            var lo = Double.infinity, hi = -Double.infinity
            let start = rotation + .pi / 6
            var px = x + r * cos(start), py = self.y + r * sin(start)
            for k in 1...6 {
                let angle = start + Double(k) * (.pi / 3)
                let qx = x + r * cos(angle), qy = self.y + r * sin(angle)
                if (py <= y) != (qy <= y) {
                    let hit = px + (qx - px) * (y - py) / (qy - py)
                    if hit < lo { lo = hit }
                    if hit > hi { hi = hit }
                }
                px = qx; py = qy
            }
            return hi > lo ? (lo, hi) : nil
        }
    }

    /// The same antialiased pixels as `layer`, for the screen: nothing is compressed and no outlines are counted.
    func pixels(_ index: Int, thickness: Double, raster: PlateRaster, lift: Double, discs: [Disc], fillsBelow: Bool) -> LayerRaster {
        let segments = segments(at: cutHeight(index, thickness: thickness, lift: lift, fillsBelow: fillsBelow))
        let runs = Self.runs(segments, discs: discs, raster: raster, subrows: Self.subrows).runs
        let pixels = [UInt8](unsafeUninitializedCapacity: raster.width * raster.height) { buffer, initialized in
            for (level, count) in runs {
                buffer[initialized..<(initialized + count)].initialize(repeating: level * 17)
                initialized += count
            }
        }
        return LayerRaster(width: raster.width, height: raster.height, pixels: pixels)
    }
    private func cutHeight(_ index: Int, thickness: Double, lift: Double, fillsBelow: Bool) -> Double {
        let z = (Double(index) + 0.5) * thickness - lift
        return fillsBelow && z < 0.5 * thickness ? min(0.5 * thickness, height * 0.5) : z
    }

    /// Layer `index` of the print. The part is raised by `lift` mm (for supports); `discs` are unioned with it.
    /// `fillsBelow`: the part stands on the plate, raised by a bottom correction, and the layers under it print its
    /// first layer.
    /// `form`: how the printer takes its layers (see `LayerForm`). The image is the pixel layer, or the outline for
    /// printers that fill outlines themselves; pixel count and bounds come from the pixel layer either way.
    public func layer(_ index: Int, thickness: Double, raster: PlateRaster, antialias: Bool = false,
                      lift: Double = 0, discs: [Disc] = [], fillsBelow: Bool = false, form: LayerForm = .pixels) -> EncodedLayer {
        let z = cutHeight(index, thickness: thickness, lift: lift, fillsBelow: fillsBelow)
        var segments = segments(at: z), discs = discs
        if form == .outlines {
            // Half a turn: same handedness, so outlines keep their direction.
            segments = segments.map { Segment(p: -$0.p, q: -$0.q, cuts: $0.cuts) }
            discs = discs.map { Disc(x: -$0.x, y: -$0.y, r: $0.r, cuts: $0.cuts, hex: $0.hex, foot: $0.foot, rotation: $0.rotation + .pi) }
        }
        let pixels = Self.rasterize(segments, discs: discs, raster: raster, subrows: antialias ? Self.subrows : 1)
        guard form == .outlines else { return pixels }
        let outline = Self.outline(segments, discs: discs, raster: raster)
        return EncodedLayer(image: PWSZ.encode(outline.edges, loops: outline.loops), litPixels: pixels.litPixels,
                            bounds: pixels.bounds, contours: outline.loops)
    }

    /// How a printer takes its layers.
    public enum LayerForm: Sendable, Equatable {
        /// Pixel images on the plate as Resinroom draws it (the P1, P1 Max and Saturn).
        case pixels
        /// Outlines (`PWSZ`), in Workshop's frame: half a turn from the plate.
        case outlines
    }

    /// The layer's outline: the cross-section's own edges and a polygon for each support disc, which the printer's
    /// nonzero fill joins as the pixel layer does. A cut (a hole drilled through the part) only removes material by
    /// its weight, which an outline can't carry, so a layer with one is outlined from the fill itself instead: a
    /// rectangle per run of filled spans, a pixel row tall, exact to the row.
    static func outline(_ segments: [Segment], discs: [Disc], raster: PlateRaster) -> (edges: [PWSZ.Edge], loops: Int) {
        let round = discs.filter { $0.r > 0 && !$0.cuts && !$0.foot }
        let holeDiscs = discs.filter { $0.r > 0 && $0.cuts }
        let footDiscs = discs.filter { $0.r > 0 && $0.foot && !$0.cuts }
        if !segments.contains(where: \.cuts) && holeDiscs.isEmpty && footDiscs.isEmpty {
            return (segments.map { PWSZ.Edge($0.p, $0.q) } + round.flatMap(PWSZ.circle), loops(segments) + round.count)
        }
        var crossings = [[(x: Double, winding: Int)]](repeating: [], count: raster.height)
        for s in segments where s.p.y != s.q.y {
            for row in raster.rows(min(s.p.y, s.q.y), max(s.p.y, s.q.y)) {
                let y = raster.y(row: row) + raster.pitchY / 2
                crossings[row].append((s.p.x + (s.q.x - s.p.x) * (y - s.p.y) / (s.q.y - s.p.y), s.weight))
            }
        }
        var edges: [PWSZ.Edge] = [], loops = 0
        // Rectangles grow down the rows while the same span continues.
        var open: [Double: (x1: Double, y0: Double)] = [:]
        func close(_ x0: Double, _ rect: (x1: Double, y0: Double), _ y1: Double) {
            let a = SIMD2(x0, rect.y0), b = SIMD2(rect.x1, rect.y0), c = SIMD2(rect.x1, y1), d = SIMD2(x0, y1)
            edges += [PWSZ.Edge(a, b), PWSZ.Edge(b, c), PWSZ.Edge(c, d), PWSZ.Edge(d, a)]; loops += 1
        }
        for row in 0..<raster.height {
            let y0 = raster.y(row: row), y1 = y0 + raster.pitchY, mid = y0 + raster.pitchY / 2
            let modelSpans = spans(crossings[row])
            var discSpans: [(Double, Double)] = []
            for d in round {
                if let span = d.span(at: mid) { discSpans.append(span) }
            }
            if !holeDiscs.isEmpty && !discSpans.isEmpty {
                var cutSpans: [(Double, Double)] = []
                for d in holeDiscs {
                    if let span = d.span(at: mid) { cutSpans.append(span) }
                }
                if !cutSpans.isEmpty { discSpans = subtract(union(discSpans), removing: union(cutSpans)) }
            }
            if !footDiscs.isEmpty {
                for d in footDiscs {
                    if let span = d.span(at: mid) { discSpans.append(span) }
                }
            }
            let filled = union(modelSpans + discSpans)
            var next: [Double: (x1: Double, y0: Double)] = [:]
            for (x0, x1) in filled {
                if let rect = open[x0], rect.x1 == x1 { next[x0] = rect; open[x0] = nil } else { next[x0] = (x1, y0) }
            }
            for (x0, rect) in open { close(x0, rect, y0) }
            open = next
            if row == raster.height - 1 { for (x0, rect) in open { close(x0, rect, y1) } }
        }
        return (edges, loops)
    }

    static let subrows = 4

    /// Filled x-intervals (non-zero winding) along a horizontal line at `y`, minus anything inside a hole.
    static func spans(_ crossings: [(x: Double, winding: Int)]) -> [(Double, Double)] {
        var out: [(Double, Double)] = [], winding = 0, start = 0.0
        func filled(_ w: Int) -> Bool {
            let cut = (w+cutWeight/2) >> 20
            return cut == 0 && w != 0
        }
        for crossing in crossings.sorted(by: { $0.x < $1.x }) {
            let before = filled(winding); winding += crossing.winding
            let after = filled(winding)
            if !before && after { start = crossing.x } else if before && !after { out.append((start, crossing.x)) }
        }
        return out
    }

    /// Sorted, non-overlapping union of intervals.
    static func union(_ intervals: [(Double, Double)]) -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        for (a, b) in intervals.sorted(by: { $0.0 < $1.0 }) where b > a {
            if let last = out.last, a <= last.1 { out[out.count - 1].1 = max(last.1, b) } else { out.append((a, b)) }
        }
        return out
    }

    /// Subtracts sorted, non-overlapping `holes` from sorted, non-overlapping `intervals`.
    static func subtract(_ intervals: [(Double, Double)], removing holes: [(Double, Double)]) -> [(Double, Double)] {
        guard !intervals.isEmpty, !holes.isEmpty else { return intervals }
        var out: [(Double, Double)] = []
        var j = 0
        for (a, b) in intervals {
            var cursor = a
            while j < holes.count && holes[j].1 <= cursor { j += 1 }
            var k = j
            while k < holes.count && holes[k].0 < b {
                if holes[k].0 > cursor { out.append((cursor, holes[k].0)) }
                cursor = max(cursor, holes[k].1)
                if cursor >= b { break }
                k += 1
            }
            if cursor < b { out.append((cursor, b)) }
        }
        return out
    }

    /// One sample line per row (hard edges, pixel-centre rule) or `subrows` lines per row with exact horizontal
    /// coverage mapped to 4-bit grey.
    static func rasterize(_ segments: [Segment], discs: [Disc], raster: PlateRaster, subrows n: Int) -> EncodedLayer {
        let (runs, lit, bounds) = runs(segments, discs: discs, raster: raster, subrows: n)
        return EncodedLayer(image: PW0.encode(runs: runs), litPixels: lit, bounds: bounds, contours: loops(segments) + (discs.isEmpty ? 0 : 1))
    }
    private static func runs(_ segments: [Segment], discs: [Disc], raster: PlateRaster, subrows n: Int)
        -> (runs: [(level: UInt8, count: Int)], lit: Int, bounds: PlateRect?) {
        let lines = raster.height * n, pitch = raster.pitchY / Double(n)
        let sub = PlateRaster(width: 1, height: lines, pitchX: 1, pitchY: pitch, centerY: raster.centerY)
        var crossings = [[(x: Double, winding: Int)]](repeating: [], count: lines)
        for s in segments where s.p.y != s.q.y {
            let winding = s.weight // Downward edges are left boundaries of CCW outlines.
            for line in sub.rows(min(s.p.y, s.q.y), max(s.p.y, s.q.y)) {
                let y = sub.y(row: line) + pitch / 2
                crossings[line].append((s.p.x + (s.q.x - s.p.x) * (y - s.p.y) / (s.q.y - s.p.y), winding))
            }
        }
        let hasSolidDiscs = discs.contains { $0.r > 0 && !$0.cuts && !$0.foot }
        let hasCutDiscs = discs.contains { $0.r > 0 && $0.cuts }
        let hasFootDiscs = discs.contains { $0.r > 0 && $0.foot && !$0.cuts }
        var extra = [[(Double, Double)]](repeating: [], count: hasSolidDiscs ? lines : 0)
        var discCuts = [[(Double, Double)]](repeating: [], count: hasCutDiscs ? lines : 0)
        var feet = [[(Double, Double)]](repeating: [], count: hasFootDiscs ? lines : 0)
        for d in discs where d.r > 0 {
            for line in sub.rows(d.y - d.r, d.y + d.r) {
                if let span = d.span(at: sub.y(row: line) + pitch / 2) {
                    if d.cuts { discCuts[line].append(span) }
                    else if d.foot { feet[line].append(span) }
                    else { extra[line].append(span) }
                }
            }
        }
        func filled(_ line: Int) -> [(Double, Double)] {
            let model = spans(crossings[line])
            guard hasSolidDiscs || hasFootDiscs else { return model }
            var supportSpans = hasSolidDiscs && !extra[line].isEmpty ? union(extra[line]) : []
            if hasCutDiscs, !discCuts[line].isEmpty, !supportSpans.isEmpty {
                supportSpans = subtract(supportSpans, removing: union(discCuts[line]))
            }
            if hasFootDiscs, !feet[line].isEmpty {
                supportSpans = supportSpans.isEmpty ? union(feet[line]) : union(supportSpans + feet[line])
            }
            if supportSpans.isEmpty { return model }
            return model.isEmpty ? supportSpans : union(model + supportSpans)
        }
        var runs: [(level: UInt8, count: Int)] = []
        func emit(_ level: UInt8, _ count: Int) {
            guard count > 0 else { return }
            if let last = runs.last, last.level == level { runs[runs.count - 1].count += count } else { runs.append((level, count)) }
        }
        var lit = 0, minC = Int.max, maxC = -1, minR = Int.max, maxR = -1
        var coverage = [Double](repeating: 0, count: n > 1 ? raster.width : 0)
        let half = Double(raster.width) / 2
        for row in 0..<raster.height {
            if n == 1 {
                var cursor = 0
                for (x0, x1) in filled(row) {
                    let columns = raster.columns(x0, x1), from = max(columns.lowerBound, cursor)
                    guard columns.upperBound > from else { continue }
                    emit(0, from - cursor); emit(0xf, columns.upperBound - from); lit += columns.upperBound - from
                    minC = min(minC, from); maxC = max(maxC, columns.upperBound - 1); minR = min(minR, row); maxR = row
                    cursor = columns.upperBound
                }
                emit(0, raster.width - cursor)
                continue
            }
            var low = Int.max, high = Int.min // Columns touched this row.
            for k in 0..<n {
                for (x0, x1) in filled(row * n + k) {
                    // Pixel-space coordinates; each sub-row contributes 1/n of a pixel's height.
                    let a = max((x0 - raster.centerX) / raster.pitchX + half, 0)
                    let b = min((x1 - raster.centerX) / raster.pitchX + half, Double(raster.width))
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
        return (runs, lit, bounds)
    }

    /// Number of closed outlines, found by chaining segment endpoints (quantized to 0.1 µm).
    static func loops(_ segments: [Segment]) -> Int {
        func key(_ p: SIMD2<Double>) -> SIMD2<Int64> { SIMD2(Int64((p.x * 10_000).rounded()), Int64((p.y * 10_000).rounded())) }
        // A single head per endpoint instead of a heap allocation per edge.
        // Build backwards to preserve the original tie break at a split.
        var next = Dictionary<SIMD2<Int64>, Int>(minimumCapacity: segments.count)
        var sibling = [Int](repeating: -1, count: segments.count)
        for i in segments.indices.reversed() {
            sibling[i] = next.updateValue(i, forKey: key(segments[i].p)) ?? -1
        }
        var used = [Bool](repeating: false, count: segments.count), count = 0
        for start in segments.indices where !used[start] {
            count += 1; var current = start
            while !used[current] {
                used[current] = true
                var n = next[key(segments[current].q)] ?? -1
                while n >= 0 && used[n] { n = sibling[n] }
                guard n >= 0 else { break }
                current = n
            }
        }
        return count
    }
}

/// Slices the plate and packages it with a printer profile's resin settings.
public enum PlateExport {
    public static func export(_ objects: [SceneObject], printer: PrinterProfile, material: MaterialProfile? = nil, antialias: Bool = false,
                              picture: Data? = nil,
                              progress: @escaping @Sendable (Double) -> Void = { _ in },
                              isCancelled: @escaping @Sendable () -> Bool = { false }) throws -> Data {
        let objects = objects.filter(\.isVisible)
        guard !objects.isEmpty else { throw ModelError.invalid("There are no visible objects to export.") }
        for object in objects {
            let b = object.worldBounds
            guard BuildPlate.contains(b) else { throw ModelError.invalid("“\(object.name)” is outside the build volume.") }
            // Without supports, anything not resting on the plate would print into the vat.
            guard b.minimum.z <= 0.01 else {
                throw ModelError.invalid("“\(object.name)” is floating above the plate. Supports aren’t available yet; use Drop to plate.")
            }
        }
        let raster = PlateRaster(machine: printer.machine)
        guard let defaultThickness = printer.layers.last?.thickness else { throw ModelError.invalid("The printer profile has no layers.") }
        let thickness = try material.map { try PP1Writer.LayerSettings(preset: $0).thickness } ?? defaultThickness
        let slicer = try MeshSlicer(objects: objects)
        let count = slicer.layerCount(thickness: thickness)
        let results = LayerResults(count: count)
        DispatchQueue.concurrentPerform(iterations: count) { i in
            guard !isCancelled() else { return }
            results.set(i, slicer.layer(i, thickness: thickness, raster: raster, antialias: antialias, form: printer.layerForm))
            progress(results.fraction)
        }
        guard !isCancelled() else { throw CancellationError() }
        let preview = objects.map(\.worldBounds).map { PlateRect(x0: Double($0.minimum.x), y0: Double($0.minimum.y), x1: Double($0.maximum.x), y1: Double($0.maximum.y)) }
        let name = objects.count == 1 ? objects[0].name : "\(objects.count) parts"
        return try printer.write(PP1Writer.Job(modelName: name, layers: results.finished, preview: preview, material: material, picture: picture))
    }
}

final class LayerResults: @unchecked Sendable {
    private let lock = NSLock()
    private var done = 0
    private(set) var layers: [EncodedLayer?]
    init(count: Int) { layers = Array(repeating: nil, count: count) }
    func set(_ index: Int, _ layer: EncodedLayer) { lock.lock(); layers[index] = layer; done += 1; lock.unlock() }
    /// The layers without blank ones at the end. A layer samples at its middle, so when the part's top
    /// falls in a layer's lower half that layer is above the part and nothing should print there.
    var finished: [EncodedLayer] {
        var result = layers.map { $0! }
        while result.count > 1, result.last?.litPixels == 0 { result.removeLast() }
        return result
    }
    var fraction: Double { lock.lock(); defer { lock.unlock() }; return Double(done) / Double(max(layers.count, 1)) }
}

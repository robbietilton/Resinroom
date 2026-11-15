import Foundation
import simd

/// Anycubic's outline layers (`layer_images/layer_N.pwszImg`), used by the Photon Mono 4 Ultra (and the M7 and M7 Pro)
/// instead of pixel images. The printer fills each layer itself from its outline.
///
/// Worked out from Photon Workshop 4.2.1 exports (every layer of the same model for three printers, checked against the
/// same model's pixel layers from an M7 Max):
///
///     "{==\0"  f32 twiceArea  f32 minX minY maxX maxY  u32 0  u32 loops
///     "[--\0"  u32 0  u32 count  u32 1
///     count × (f32 x1 y1 x2 y2, u8 kept)     each edge stored rising (y1 <= y2), sorted by y1;
///                                             kept 1: drawn that way, 0: it ran the other way
///     "--]\0"  "==}\0"
///
/// Millimetres from the plate centre, in Workshop's frame: our plate turned half a turn (Workshop draws pixel layers
/// for 180° printers such as the P1 unturned, and those match Resinroom's plate, front confirmed on a P1 print).
/// Solid is on the left of each edge as drawn (counter-clockwise outlines) and the printer fills by nonzero winding:
/// Workshop's own outlines overlap where supports meet, which only prints solid under that rule. `twiceArea` is the
/// shoelace sum of the edges as drawn: twice the filled area, as Workshop writes it.
public enum PWSZ {
    /// One outline edge, solid on its left.
    public struct Edge: Sendable, Equatable {
        public var p, q: SIMD2<Double>
        public init(_ p: SIMD2<Double>, _ q: SIMD2<Double>) { self.p = p; self.q = q }
    }

    public static func encode(_ edges: [Edge], loops: Int) -> Data {
        // Each edge stored rising, with whether that's the way it was drawn; sorted bottom to top.
        struct Record { var a, b: SIMD2<Float>; var kept: UInt8 }
        var records = edges.map { e -> Record in
            let p = SIMD2<Float>(e.p), q = SIMD2<Float>(e.q)
            return p.y <= q.y ? Record(a: p, b: q, kept: 1) : Record(a: q, b: p, kept: 0)
        }
        records.sort { ($0.a.y, $0.a.x) < ($1.a.y, $1.a.x) }
        var twiceArea = 0.0
        for e in edges { twiceArea += e.p.x * e.q.y - e.q.x * e.p.y }
        let points = records.flatMap { [$0.a, $0.b] }
        let low = points.reduce(SIMD2<Float>(repeating: .infinity), simd_min), high = points.reduce(SIMD2<Float>(repeating: -.infinity), simd_max)
        let box: [Float] = points.isEmpty ? [0, 0, 0, 0] : [low.x, low.y, high.x, high.y]

        var out = Data(capacity: 52 + records.count * 17 + 8)
        out.append(contentsOf: [0x7B, 0x3D, 0x3D, 0]) // "{=="
        out.leFloat(Float(twiceArea)); box.forEach { out.leFloat($0) }
        out.le32(0); out.le32(UInt32(loops))
        out.append(contentsOf: [0x5B, 0x2D, 0x2D, 0]) // "[--"
        out.le32(0); out.le32(UInt32(records.count)); out.le32(1)
        for r in records {
            out.leFloat(r.a.x); out.leFloat(r.a.y); out.leFloat(r.b.x); out.leFloat(r.b.y); out.append(r.kept)
        }
        out.append(contentsOf: [0x2D, 0x2D, 0x5D, 0, 0x3D, 0x3D, 0x7D, 0]) // "--]" "==}"
        return out
    }

    public struct Layer: Sendable {
        public let twiceArea: Float
        public let box: (minX: Float, minY: Float, maxX: Float, maxY: Float)
        public let loops: Int
        /// As drawn (solid on the left), in Workshop's frame.
        public let edges: [Edge]
    }

    public static func decode(_ data: Data) throws -> Layer {
        let b = [UInt8](data)
        func u32(_ o: Int) -> UInt32 { UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24 }
        func f32(_ o: Int) -> Float { Float(bitPattern: u32(o)) }
        guard b.count >= 56, b[0...3] == [0x7B, 0x3D, 0x3D, 0], b[32...35] == [0x5B, 0x2D, 0x2D, 0] else {
            throw ModelError.invalid("A layer outline isn’t recognised.")
        }
        let count = Int(u32(40))
        guard count <= (b.count - 56) / 17, b.count == 48 + count * 17 + 8,
              b[(b.count - 8)...] == [0x2D, 0x2D, 0x5D, 0, 0x3D, 0x3D, 0x7D, 0] else {
            throw ModelError.invalid("A layer outline is cut short.")
        }
        var edges: [Edge] = []; edges.reserveCapacity(count)
        for i in 0..<count {
            let o = 48 + i * 17
            let a = SIMD2(Double(f32(o)), Double(f32(o + 4))), c = SIMD2(Double(f32(o + 8)), Double(f32(o + 12)))
            edges.append(b[o + 16] == 0 ? Edge(c, a) : Edge(a, c))
        }
        return Layer(twiceArea: f32(4), box: (f32(8), f32(12), f32(16), f32(20)), loops: Int(u32(28)), edges: edges)
    }

    /// The layer as a hard-edged image on `raster` (pixel-centre rule, nonzero fill), in Resinroom's plate frame.
    public static func rasterize(_ data: Data, on raster: PlateRaster) throws -> LayerRaster {
        let layer = try decode(data)
        var pixels = [UInt8](repeating: 0, count: raster.width * raster.height)
        var crossings = [[(x: Double, winding: Int)]](repeating: [], count: raster.height)
        for e in layer.edges where e.p.y != e.q.y {
            let p = -e.p, q = -e.q // Back to the plate frame.
            let winding = q.y < p.y ? 1 : -1
            for row in raster.rows(min(p.y, q.y), max(p.y, q.y)) {
                let y = raster.y(row: row) + raster.pitchY / 2
                crossings[row].append((p.x + (q.x - p.x) * (y - p.y) / (q.y - p.y), winding))
            }
        }
        for row in 0..<raster.height {
            for (x0, x1) in MeshSlicer.spans(crossings[row]) {
                for c in raster.columns(x0, x1) { pixels[row * raster.width + c] = 255 }
            }
        }
        return LayerRaster(width: raster.width, height: raster.height, pixels: pixels)
    }

    /// A support disc as a counter-clockwise polygon with the disc's area: sides about 0.12 mm long, 10 to 32 of them
    /// (a raft is thousands of discs, so more sides make a much bigger file for no visible gain).
    static func circle(_ d: MeshSlicer.Disc) -> [Edge] {
        guard d.r > 0 else { return [] }
        let n = max(10, min(32, Int((2 * .pi * d.r / 0.12).rounded(.up))))
        let r = d.r * (2 * .pi / (Double(n) * sin(2 * .pi / Double(n)))).squareRoot()
        let points = (0..<n).map { k -> SIMD2<Double> in
            let a = 2 * .pi * Double(k) / Double(n)
            return SIMD2(d.x + r * cos(a), d.y + r * sin(a))
        }
        return points.indices.map { Edge(points[$0], points[($0 + 1) % n]) }
    }
}

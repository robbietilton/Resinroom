import Foundation
import simd

/// Non-destructive steps applied to a part when it's printed. The imported mesh never changes:
/// turning a step off or deleting it brings the original straight back.
public struct PartAdjustments: Codable, Equatable, Sendable {
    public struct Hollow: Codable, Equatable, Sendable {
        public var enabled = true
        /// Shell thickness on the plate, in mm.
        public var wall: Float = 2.5
        public init() {}
    }
    public struct Hole: Codable, Equatable, Sendable {
        /// On the surface, in the part's own coordinates.
        public var point: SIMD3<Float>
        /// Unit vector pointing into the part, in its own coordinates.
        public var axis: SIMD3<Float>
        /// On the plate, in mm.
        public var diameter: Float
        public init(point: SIMD3<Float>, axis: SIMD3<Float>, diameter: Float) { self.point = point; self.axis = axis; self.diameter = diameter }
    }
    public struct Holes: Codable, Equatable, Sendable {
        public var enabled = true
        public var items: [Hole] = []
        public init() {}
    }
    public var hollow: Hollow?
    public var holes: Holes?
    public init() {}
}

/// A hole as a straight cylinder, in the same coordinates as the part it's measured from.
public struct HoleCylinder: Sendable, Equatable {
    public var start, end: SIMD3<Float>, radius: Float
    /// Where the hole comes out into open space. The cut runs a little past it so the opening is clean,
    /// but the hole's wall is drawn only this far, or the wall looks thicker than it is.
    public var opening: SIMD3<Float>
}

extension SceneObject {
    /// Hollowing computes in the part's own units, so it depends on scale but not on position or rotation.
    public var shellWall: Float? {
        guard let hollow = adjustments.hollow, hollow.enabled else { return nil }
        return hollow.wall/max(transform.scale,1e-4)
    }
    /// True until a wanted inner shell has been calculated. Printing a part that isn't ready would be wrong.
    public var hollowIsPending: Bool {
        guard let wall = shellWall else { return false }
        return resolvedShell?.wall != wall
    }
    var innerShell: Mesh? { shellWall == nil ? nil : resolvedShell?.mesh }
    var activeHoles: [PartAdjustments.Hole] { adjustments.holes?.enabled == true ? adjustments.holes!.items : [] }
    /// The cylinders holes cut, in world coordinates. Each runs from just outside the surface, through the wall,
    /// to the first open space it meets, plus a margin. In a solid part that means right through.
    public func holeCylinders() -> [HoleCylinder] {
        let holes = activeHoles
        guard !holes.isEmpty else { return [] }
        let m = transform.matrix, scale = max(transform.scale,1e-4)
        func world(_ p: SIMD3<Float>) -> SIMD3<Float> { let w = m*SIMD4(p,1); return SIMD3(w.x,w.y,w.z) }
        return holes.map { hole in
            var nearest: Float = .infinity
            // Only the triangles in boxes along the hole's axis (MeshRayIndex); the same depth as testing them all.
            for piece in [mesh,innerShell].compactMap({ $0 }) {
                MeshRayIndex.for(piece).walk(origin: hole.point, direction: hole.axis, limit: nearest) { triangle, limit in
                    let i = triangle*3
                    let a = piece.positions[Int(piece.indices[i])], b = piece.positions[Int(piece.indices[i+1])], c = piece.positions[Int(piece.indices[i+2])]
                    let e1 = b-a, e2 = c-a, h = simd_cross(hole.axis,e2), det = simd_dot(e1,h)
                    if abs(det) < 1e-10 { return limit }
                    let f = 1/det, s = hole.point-a, u = f*simd_dot(s,h)
                    if u < 0 || u > 1 { return limit }
                    let q = simd_cross(s,e1), v = f*simd_dot(hole.axis,q)
                    if v < 0 || u+v > 1 { return limit }
                    let t = f*simd_dot(e2,q)
                    if t > 1e-3, t < nearest { nearest = t }
                    return nearest
                }
            }
            // Nothing beyond the surface means an open mesh. Cut a modest depth rather than the whole plate.
            let depth = nearest.isFinite ? nearest+1/scale : 5/scale
            return HoleCylinder(start: world(hole.point),end: world(hole.point+hole.axis*depth),radius: hole.diameter/2,
                                opening: world(hole.point+hole.axis*(nearest.isFinite ? nearest : depth)))
        }
    }
}

extension HoleCylinder {
    /// A closed prism for the slicer. It starts slightly outside the surface so the opening is clean.
    func triangles(sides: Int = 24) -> [(SIMD3<Double>,SIMD3<Double>,SIMD3<Double>)] {
        let a = SIMD3<Double>(start), b = SIMD3<Double>(end), axis = simd_normalize(b-a), from = a-axis*0.5
        let side = simd_normalize(simd_cross(axis,abs(axis.z) < 0.9 ? SIMD3(0,0,1) : SIMD3(1,0,0))), other = simd_cross(axis,side)
        func rim(_ c: SIMD3<Double>, _ k: Int) -> SIMD3<Double> {
            let t = Double(k)/Double(sides)*2 * .pi
            return c+(side*cos(t)+other*sin(t))*Double(radius)
        }
        var out: [(SIMD3<Double>,SIMD3<Double>,SIMD3<Double>)] = []
        for k in 0..<sides {
            let p0 = rim(from,k), p1 = rim(from,k+1), q0 = rim(b,k), q1 = rim(b,k+1)
            out += [(p0,p1,q1),(p0,q1,q0),(from,p1,p0),(b,q0,q1)]
        }
        return out
    }
}

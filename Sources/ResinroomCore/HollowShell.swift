import Foundation
import simd

/// Builds the inner surface of a hollowed part: every point at least `wall` inside the mesh. Its triangles face
/// the cavity, so added to the part the winding inside comes to zero and everything downstream sees a void.
/// A distance field on a grid, contoured with surface nets. Sharp inner corners round off to about the grid size.
public enum HollowShell {
    public static let maximumCells = 16_000_000
    /// Pockets too small to matter are dropped, in mm³.
    static let smallestCavity: Float = 8

    /// Nil when the part is too thin to have any cavity at this wall.
    public static func build(_ mesh: Mesh, wall: Float, isCancelled: @Sendable () -> Bool = { false }) throws -> Mesh? {
        guard wall.isFinite, wall > 0, mesh.indices.count >= 3 else { throw ModelError.invalid("Invalid wall thickness.") }
        let lo = mesh.bounds.minimum, size = mesh.bounds.size
        let finest = max(wall/3,size.maxComponent/512)
        let volume = max(size.x,finest)*max(size.y,finest)*max(size.z,finest)
        let pitch = max(finest,cbrt(volume/Float(maximumCells/2)))
        // Two empty layers around the part keep the surface closed.
        let origin = lo-SIMD3(repeating: pitch*2)
        let nx = Int((size.x/pitch).rounded(.up))+5, ny = Int((size.y/pitch).rounded(.up))+5, nz = Int((size.z/pitch).rounded(.up))+5
        guard nx*ny*nz <= maximumCells else { throw ModelError.invalid("This part is too large to hollow at this wall thickness.") }
        func position(_ i: Int, _ j: Int, _ k: Int) -> SIMD3<Float> { origin+SIMD3(Float(i),Float(j),Float(k))*pitch }

        struct Face { let a, b, c: SIMD3<Float>; let lo, hi: SIMD3<Float> }
        var faces: [Face] = []; faces.reserveCapacity(mesh.indices.count/3)
        for i in stride(from: 0,to: mesh.indices.count,by: 3) {
            let a = mesh.positions[Int(mesh.indices[i])], b = mesh.positions[Int(mesh.indices[i+1])], c = mesh.positions[Int(mesh.indices[i+2])]
            faces.append(Face(a: a,b: b,c: c,lo: simd_min(simd_min(a,b),c),hi: simd_max(simd_max(a,b),c)))
        }
        // Inside or out: walk each vertical column through the surfaces, same rule as the slicer.
        var crossings = [[(z: Float,sign: Int32)]](repeating: [],count: nx*ny)
        for (index,f) in faces.enumerated() {
            if index.isMultiple(of: 16384), isCancelled() { throw CancellationError() }
            let n = simd_cross(f.b-f.a,f.c-f.a)
            guard abs(n.z) > 1e-12 else { continue }
            let i0 = max(0,Int(((f.lo.x-origin.x)/pitch).rounded(.up))), i1 = min(nx-1,Int(((f.hi.x-origin.x)/pitch).rounded(.down)))
            let j0 = max(0,Int(((f.lo.y-origin.y)/pitch).rounded(.up))), j1 = min(ny-1,Int(((f.hi.y-origin.y)/pitch).rounded(.down)))
            guard i0 <= i1, j0 <= j1 else { continue }
            for j in j0...j1 { for i in i0...i1 {
                // A tiny offset keeps a column off shared edges.
                let x = origin.x+Float(i)*pitch+1.3e-4*pitch, y = origin.y+Float(j)*pitch+2.1e-4*pitch
                let d = (f.b.y-f.c.y)*(f.a.x-f.c.x)+(f.c.x-f.b.x)*(f.a.y-f.c.y)
                guard abs(d) > 1e-12 else { continue }
                let u = ((f.b.y-f.c.y)*(x-f.c.x)+(f.c.x-f.b.x)*(y-f.c.y))/d, v = ((f.c.y-f.a.y)*(x-f.c.x)+(f.a.x-f.c.x)*(y-f.c.y))/d
                guard u >= 0, v >= 0, u+v <= 1 else { continue }
                crossings[j*nx+i].append((u*f.a.z+v*f.b.z+(1-u-v)*f.c.z,n.z > 0 ? 1:-1))
            } }
        }
        let band = wall+pitch*2, columns = crossings
        // Faces are sorted into height bands, so each plane only looks at what can reach it.
        var byPlane = [[Int]](repeating: [],count: nz)
        for (index,f) in faces.enumerated() {
            let k0 = max(0,Int(((f.lo.z-band-origin.z)/pitch).rounded(.up))), k1 = min(nz-1,Int(((f.hi.z+band-origin.z)/pitch).rounded(.down)))
            if k0 <= k1 { for k in k0...k1 { byPlane[k].append(index) } }
        }
        let allFaces = faces, near = byPlane
        // Each plane: signed "how far past the wall", positive inside the cavity.
        let planes = try Parallel.map(count: nz) { k -> [Float] in
            if isCancelled() { throw CancellationError() }
            let z = origin.z+Float(k)*pitch
            var inside = [Bool](repeating: false,count: nx*ny)
            for c in 0..<nx*ny where !columns[c].isEmpty {
                var w: Int32 = 0
                // Above-facing surfaces close the solid going up, below-facing open it.
                for hit in columns[c] where hit.z < z { w += hit.sign > 0 ? -1:1 }
                inside[c] = w != 0
            }
            var nearest = [Float](repeating: band*band,count: nx*ny)
            for index in near[k] {
                let f = allFaces[index]
                let i0 = max(0,Int(((f.lo.x-band-origin.x)/pitch).rounded(.up))), i1 = min(nx-1,Int(((f.hi.x+band-origin.x)/pitch).rounded(.down)))
                let j0 = max(0,Int(((f.lo.y-band-origin.y)/pitch).rounded(.up))), j1 = min(ny-1,Int(((f.hi.y+band-origin.y)/pitch).rounded(.down)))
                guard i0 <= i1, j0 <= j1 else { continue }
                for j in j0...j1 { for i in i0...i1 where inside[j*nx+i] {
                    let d = squaredDistance(SIMD3(origin.x+Float(i)*pitch,origin.y+Float(j)*pitch,z),f.a,f.b,f.c)
                    if d < nearest[j*nx+i] { nearest[j*nx+i] = d }
                } }
            }
            return (0..<nx*ny).map { inside[$0] ? nearest[$0].squareRoot()-wall : -band }
        }
        var field = planes.flatMap { $0 }
        func node(_ i: Int, _ j: Int, _ k: Int) -> Int { (k*ny+j)*nx+i }
        // Drop specks: a small pocket isn't worth a surface, or supports inside it.
        var seen = [Bool](repeating: false,count: field.count), cavities = 0
        let smallest = max(1,Int(smallestCavity/(pitch*pitch*pitch)))
        for start in field.indices where field[start] > 0 && !seen[start] {
            var stack = [start], members = [start]; seen[start] = true
            while let c = stack.popLast() {
                let k = c/(nx*ny), j = (c-k*nx*ny)/nx, i = c-(k*ny+j)*nx
                for (di,dj,dk) in [(1,0,0),(-1,0,0),(0,1,0),(0,-1,0),(0,0,1),(0,0,-1)] {
                    let a = i+di, b = j+dj, d = k+dk
                    guard a >= 0, b >= 0, d >= 0, a < nx, b < ny, d < nz else { continue }
                    let q = node(a,b,d)
                    if field[q] > 0 && !seen[q] { seen[q] = true; stack.append(q); members.append(q) }
                }
            }
            if members.count < smallest { for m in members { field[m] = -pitch } } else { cavities += 1 }
        }
        guard cavities > 0 else { return nil }
        if isCancelled() { throw CancellationError() }
        // Surface nets: one vertex in each cell the surface crosses, joined by a quad across each crossed edge.
        var vertexOf = [Int32: Int32](), positions: [SIMD3<Float>] = [], indices: [UInt32] = []
        func cell(_ i: Int, _ j: Int, _ k: Int) -> Int32 {
            let key = Int32(node(i,j,k))
            if let known = vertexOf[key] { return known }
            var sum = SIMD3<Float>.zero, count: Float = 0
            let corners = [(0,0,0),(1,0,0),(0,1,0),(1,1,0),(0,0,1),(1,0,1),(0,1,1),(1,1,1)]
            for (a,b) in [(0,1),(2,3),(4,5),(6,7),(0,2),(1,3),(4,6),(5,7),(0,4),(1,5),(2,6),(3,7)] {
                let p = corners[a], q = corners[b]
                let fp = field[node(i+p.0,j+p.1,k+p.2)], fq = field[node(i+q.0,j+q.1,k+q.2)]
                guard (fp > 0) != (fq > 0) else { continue }
                let t = fp/(fp-fq)
                sum += position(i+p.0,j+p.1,k+p.2)+(position(i+q.0,j+q.1,k+q.2)-position(i+p.0,j+p.1,k+p.2))*t
                count += 1
            }
            let index = Int32(positions.count)
            positions.append(sum/max(count,1)); vertexOf[key] = index
            return index
        }
        func quad(_ a: Int32, _ b: Int32, _ c: Int32, _ d: Int32, flip: Bool) {
            let q = (flip ? [a,d,c,c,b,a] : [a,b,c,c,d,a]).map { UInt32($0) }
            indices += q
        }
        for k in 1..<nz-1 { for j in 1..<ny-1 { for i in 1..<nx-1 {
            let f0 = field[node(i,j,k)] > 0
            // Each quad's front faces the cavity (positive), which is the solid's outside here.
            if f0 != (field[node(i+1,j,k)] > 0) {
                quad(cell(i,j-1,k-1),cell(i,j,k-1),cell(i,j,k),cell(i,j-1,k),flip: f0)
            }
            if f0 != (field[node(i,j+1,k)] > 0) {
                quad(cell(i-1,j,k-1),cell(i-1,j,k),cell(i,j,k),cell(i,j,k-1),flip: f0)
            }
            if f0 != (field[node(i,j,k+1)] > 0) {
                quad(cell(i-1,j-1,k),cell(i,j-1,k),cell(i,j,k),cell(i-1,j,k),flip: f0)
            }
        } } }
        guard !indices.isEmpty else { return nil }
        return try Mesh(positions: positions,indices: indices)
    }

    private static func squaredDistance(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> Float {
        let ab = b-a, ac = c-a, ap = p-a
        let d1 = simd_dot(ab,ap), d2 = simd_dot(ac,ap)
        if d1 <= 0 && d2 <= 0 { return simd_length_squared(ap) }
        let bp = p-b, d3 = simd_dot(ab,bp), d4 = simd_dot(ac,bp)
        if d3 >= 0 && d4 <= d3 { return simd_length_squared(bp) }
        let vc = d1*d4-d3*d2
        if vc <= 0 && d1 >= 0 && d3 <= 0 { return simd_length_squared(ap-ab*(d1/(d1-d3))) }
        let cp = p-c, d5 = simd_dot(ab,cp), d6 = simd_dot(ac,cp)
        if d6 >= 0 && d5 <= d6 { return simd_length_squared(cp) }
        let vb = d5*d2-d1*d6
        if vb <= 0 && d2 >= 0 && d6 <= 0 { return simd_length_squared(ap-ac*(d2/(d2-d6))) }
        let va = d3*d6-d5*d4
        if va <= 0 && d4-d3 >= 0 && d5-d6 >= 0 { return simd_length_squared(bp-(c-b)*((d4-d3)/((d4-d3)+(d5-d6)))) }
        let denominator = 1/(va+vb+vc)
        return simd_length_squared(ap-ab*(vb*denominator)-ac*(vc*denominator))
    }
}

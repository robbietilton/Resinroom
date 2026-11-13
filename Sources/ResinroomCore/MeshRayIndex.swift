import Foundation
import simd

/// A box tree over a mesh's triangles, in the mesh's own coordinates, so a ray tests only the triangles in boxes it
/// passes through, nearest first. The hit is the same one testing every triangle finds. Built once per mesh.
final class MeshRayIndex: @unchecked Sendable {
    private struct Node { var low, high: SIMD3<Float>; var first, count: Int32; var left, right: Int32 }
    private var nodes: [Node] = []
    private var triangles: [Int32] = [] // Triangle numbers, grouped by leaf.

    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [UUID: MeshRayIndex] = [:]
    static func `for`(_ mesh: Mesh) -> MeshRayIndex {
        lock.lock(); if let index = known[mesh.id] { lock.unlock(); return index }; lock.unlock()
        let index = MeshRayIndex(mesh)
        lock.lock(); if known.count > 64 { known.removeAll() }; known[mesh.id] = index; lock.unlock()
        return index
    }

    private init(_ mesh: Mesh) {
        let count = mesh.indices.count / 3
        guard count > 0 else { return }
        var low = [SIMD3<Float>](repeating: .zero, count: count), high = low, centre = low
        for t in 0..<count {
            let a = mesh.positions[Int(mesh.indices[t*3])], b = mesh.positions[Int(mesh.indices[t*3+1])], c = mesh.positions[Int(mesh.indices[t*3+2])]
            low[t] = simd_min(simd_min(a, b), c); high[t] = simd_max(simd_max(a, b), c); centre[t] = (low[t] + high[t]) / 2
        }
        triangles = (0..<Int32(count)).map { $0 }
        nodes.reserveCapacity(count / 2)
        func build(_ start: Int, _ end: Int) -> Int32 {
            var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
            var cLo = lo, cHi = hi
            for i in start..<end { let t = Int(triangles[i]); lo = simd_min(lo, low[t]); hi = simd_max(hi, high[t]); cLo = simd_min(cLo, centre[t]); cHi = simd_max(cHi, centre[t]) }
            let me = Int32(nodes.count)
            nodes.append(Node(low: lo, high: hi, first: Int32(start), count: Int32(end - start), left: -1, right: -1))
            guard end - start > 8 else { return me }
            let extent = cHi - cLo, axis = extent.x >= extent.y && extent.x >= extent.z ? 0 : (extent.y >= extent.z ? 1 : 2)
            guard extent[axis] > 0 else { return me }
            let split = (cLo[axis] + cHi[axis]) / 2
            var middle = start
            for i in start..<end where centre[Int(triangles[i])][axis] < split { triangles.swapAt(i, middle); middle += 1 }
            if middle == start || middle == end { middle = (start + end) / 2 }
            let left = build(start, middle), right = build(middle, end)
            nodes[Int(me)].left = left; nodes[Int(me)].right = right; nodes[Int(me)].count = 0
            return me
        }
        _ = build(0, count)
    }

    /// The triangles whose boxes the ray (origin `o`, direction `d`) enters before `limit`, nearest box first; `visit`
    /// tests one and returns the new limit (the nearest hit so far).
    func walk(origin o: SIMD3<Float>, direction d: SIMD3<Float>, limit: Float, visit: (Int, Float) throws -> Float) rethrows {
        guard !nodes.isEmpty else { return }
        let inverse = SIMD3<Float>(repeating: 1) / d
        var best = limit
        func entry(_ n: Node) -> Float? {
            let t1 = (n.low - o) * inverse, t2 = (n.high - o) * inverse
            let near = simd_reduce_max(simd_min(t1, t2)), far = simd_reduce_min(simd_max(t1, t2))
            // NaN (a zero direction component with the origin on a box face) can't prove a miss: keep the box.
            if near.isNaN || far.isNaN { return 0 }
            // A little slack so a hit exactly on a box edge isn't lost to rounding.
            let slack = 1e-4 * (abs(far) + 1)
            return far + slack >= max(near, 0) && near - slack <= best ? near : nil
        }
        var stack: [Int32] = [0]
        guard entry(nodes[0]) != nil else { return }
        while let index = stack.popLast() {
            let n = nodes[Int(index)]
            guard let near = entry(n), near - 1e-4 * (abs(near) + 1) <= best else { continue }
            if n.left < 0 {
                for i in Int(n.first)..<Int(n.first + n.count) { best = try visit(Int(triangles[i]), best) }
                continue
            }
            let a = entry(nodes[Int(n.left)]), b = entry(nodes[Int(n.right)])
            // Push the farther child first so the nearer is tested first.
            switch (a, b) {
            case let (a?, b?): if a <= b { stack += [n.right, n.left] } else { stack += [n.left, n.right] }
            case (.some, nil): stack.append(n.left)
            case (nil, .some): stack.append(n.right)
            default: break
            }
        }
    }
}

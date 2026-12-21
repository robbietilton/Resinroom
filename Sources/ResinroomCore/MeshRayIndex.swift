import Foundation
import simd

/// A box tree over a mesh's triangles, in the mesh's own coordinates, so a ray tests only the triangles in boxes it
/// passes through, nearest first. The hit is the same one testing every triangle finds. Built once per mesh.
final class MeshRayIndex: @unchecked Sendable {
    private struct Node { var low, high: SIMD3<Float>; var first, count: Int32; var left, right: Int32 }
    private var nodes: [Node] = []
    private var triangles: [Int32] = [] // Triangle numbers, grouped by leaf.

    static func `for`(_ mesh: Mesh) -> MeshRayIndex {
        mesh.rayIndex.get { MeshRayIndex(mesh) }
    }

    private init(_ mesh: Mesh) {
        let count = mesh.indices.count / 3
        guard count > 0 else { return }
        struct Box: Sendable { var low, high, centre: SIMD3<Float> }
        let boxes: [Box] = [Box](unsafeUninitializedCapacity: count) { buffer, initialized in
            let out = Parallel.Shared(buffer.baseAddress!), pieces = Parallel.pieces(count: count)
            Parallel.each(pieces.count) { piece in
                mesh.positions.withUnsafeBufferPointer { p in mesh.indices.withUnsafeBufferPointer { index in
                    for t in pieces[piece] {
                        let a = p[Int(index[t*3])], b = p[Int(index[t*3+1])], c = p[Int(index[t*3+2])]
                        let low = simd_min(simd_min(a, b), c), high = simd_max(simd_max(a, b), c)
                        (out.pointer + t).initialize(to: Box(low: low, high: high, centre: (low + high) / 2))
                    }
                } }
            }
            initialized = count
        }
        var order = (0..<Int32(count)).map { $0 }
        /// Box and centre extents of `order[start..<end]`.
        @Sendable func extent(_ order: UnsafePointer<Int32>, _ start: Int, _ end: Int) -> (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) {
            var lo = SIMD3<Float>(repeating: .infinity), hi = -lo, cLo = lo, cHi = hi
            boxes.withUnsafeBufferPointer { boxes in
                for i in start..<end {
                    let b = boxes[Int(order[i])]
                    lo = simd_min(lo, b.low); hi = simd_max(hi, b.high); cLo = simd_min(cLo, b.centre); cHi = simd_max(cHi, b.centre)
                }
            }
            return (lo, hi, cLo, cHi)
        }
        /// Orders one range's triangles in place and returns its nodes, numbered from its own root. Big halves are built side
        /// by side. Each works only on its own part of `order`, so the tree is the same as building them one after the other.
        @Sendable func build(_ shared: Parallel.Shared<Int32>, _ start: Int, _ end: Int) -> [Node] {
            var nodes: [Node] = []
            func grow(_ start: Int, _ end: Int) -> Int32 {
                let order = shared.pointer
                var (lo, hi, cLo, cHi) = (SIMD3<Float>(repeating: .infinity), SIMD3<Float>(repeating: -.infinity), SIMD3<Float>(repeating: .infinity), SIMD3<Float>(repeating: -.infinity))
                let large = end - start >= 65_536
                if large {
                    let pieces = Parallel.pieces(count: end - start)
                    let found = (try? Parallel.map(count: pieces.count) { extent(UnsafePointer(shared.pointer), start + pieces[$0].lowerBound, start + pieces[$0].upperBound) }) ?? []
                    for e in found { lo = simd_min(lo, e.0); hi = simd_max(hi, e.1); cLo = simd_min(cLo, e.2); cHi = simd_max(cHi, e.3) }
                } else { (lo, hi, cLo, cHi) = extent(UnsafePointer(order), start, end) }
                let me = Int32(nodes.count)
                nodes.append(Node(low: lo, high: hi, first: Int32(start), count: Int32(end - start), left: -1, right: -1))
                guard end - start > 8 else { return me }
                let extent = cHi - cLo, axis = extent.x >= extent.y && extent.x >= extent.z ? 0 : (extent.y >= extent.z ? 1 : 2)
                guard extent[axis] > 0 else { return me }
                let split = (cLo[axis] + cHi[axis]) / 2
                var middle = start
                boxes.withUnsafeBufferPointer { boxes in
                    for i in start..<end where boxes[Int(order[i])].centre[axis] < split {
                        (order[i], order[middle]) = (order[middle], order[i]); middle += 1
                    }
                }
                if middle == start || middle == end { middle = (start + end) / 2 }
                let left: Int32, right: Int32
                if large {
                    let at = middle
                    let halves = (try? Parallel.map(count: 2) { $0 == 0 ? build(shared, start, at) : build(shared, at, end) }) ?? []
                    func add(_ half: [Node]) -> Int32 {
                        let base = Int32(nodes.count)
                        nodes += half.map { n in
                            var n = n
                            if n.left >= 0 { n.left += base; n.right += base }
                            return n
                        }
                        return base
                    }
                    left = add(halves[0]); right = add(halves[1])
                } else { left = grow(start, middle); right = grow(middle, end) }
                nodes[Int(me)].left = left; nodes[Int(me)].right = right; nodes[Int(me)].count = 0
                return me
            }
            nodes.reserveCapacity((end - start) / 2)
            _ = grow(start, end)
            return nodes
        }
        nodes = order.withUnsafeMutableBufferPointer { build(Parallel.Shared($0.baseAddress!), 0, count) }
        triangles = order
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

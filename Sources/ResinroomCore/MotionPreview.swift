import simd

/// Optional index buffer for the shaded viewport during navigation. It can only
/// reference the original positions. It is never a Mesh or part of a project.
public enum MotionPreview {
    public static let minimumTriangles = 300_000
    public static let cells = 384

    public static func indices(for mesh: Mesh) throws -> [UInt32]? {
        guard mesh.triangleCount >= minimumTriangles else { return nil }
        return try clusteredIndices(for: mesh, resolution: cells)
    }

    static func clusteredIndices(for mesh: Mesh, resolution: Int) throws -> [UInt32]? {
        try Task.checkCancellation()
        let extent = mesh.bounds.size
        let longest = simd_reduce_max(extent)
        guard longest > 0, mesh.positions.count <= Int(UInt32.max) else { return nil }
        // Keep at least 16 cells across thin axes, even for a very flat part.
        let step = simd_min(SIMD3(repeating: longest / Float(resolution)), extent / 16)
        let scale = 1 / simd_max(step, SIMD3(repeating: 1e-12))
        let stride = resolution + 2
        struct Cell { var vertex: UInt32; var distance: Float }
        var lookup: [Int: UInt32] = [:], cells: [Cell] = [], remap: [UInt32] = []
        remap.reserveCapacity(mesh.positions.count)
        for (i, p) in mesh.positions.enumerated() {
            if i.isMultiple(of: 16384) { try Task.checkCancellation() }
            let local = (p - mesh.bounds.minimum) * scale
            let grid = local.rounded(.down)
            let key = (Int(grid.z) * stride + Int(grid.y)) * stride + Int(grid.x)
            let d = simd_length_squared(local - grid - 0.5)
            if let slot = lookup[key] {
                if d < cells[Int(slot)].distance { cells[Int(slot)] = Cell(vertex: UInt32(i), distance: d) }
                remap.append(slot)
            } else {
                guard cells.count < 600_000 else { return nil }
                let slot = UInt32(cells.count)
                lookup[key] = slot
                cells.append(Cell(vertex: UInt32(i), distance: d))
                remap.append(slot)
            }
        }

        // Keep only worthwhile reductions. Bound extra storage for a mesh that
        // resists simplification, and fall back to full detail if it collapses.
        let limit = min(3_000_000, mesh.indices.count * 3 / 4)
        var result: [UInt32] = []
        result.reserveCapacity(min(limit, cells.count * 6))
        func vertex(_ i: Int) -> UInt32 { cells[Int(remap[Int(mesh.indices[i])])].vertex }
        for i in Swift.stride(from: 0, to: mesh.indices.count, by: 3) {
            if i.isMultiple(of: 49152) { try Task.checkCancellation() }
            let a = vertex(i), b = vertex(i+1), c = vertex(i+2)
            guard a != b, b != c, c != a else { continue }
            guard result.count + 3 <= limit else { return nil }
            result.append(a); result.append(b); result.append(c)
        }
        return result.isEmpty ? nil : result
    }
}

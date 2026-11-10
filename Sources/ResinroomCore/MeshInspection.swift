import Foundation

public struct MeshInspection: Sendable {
    public let boundaryEdges: Int
    public let nonManifoldEdges: Int
    public let inconsistentEdges: Int
    public let shells: Int
    public var hasEdgeIssues: Bool { boundaryEdges + nonManifoldEdges + inconsistentEdges > 0 }

    private struct Edge: Hashable { let a: Int; let b: Int }
    private struct Use { var count: Int; var orientation: Int; let face: Int }

    /// Exact-coordinate welding handles STL's duplicated vertices without silently closing gaps.
    public static func inspect(_ mesh: Mesh) throws -> MeshInspection {
        guard mesh.triangleCount <= 1_000_000 else {
            throw ModelError.invalid("Edge checks currently support up to one million triangles. This mesh has not been checked.")
        }
        var canonical: [SIMD3<Float>: Int] = [:]
        var vertexIDs: [Int] = []; vertexIDs.reserveCapacity(mesh.positions.count)
        for (i, point) in mesh.positions.enumerated() {
            if i.isMultiple(of: 4096) { try Task.checkCancellation() }
            if let id = canonical[point] { vertexIDs.append(id) }
            else { let id = canonical.count; canonical[point] = id; vertexIDs.append(id) }
        }
        var parent = Array(0..<mesh.triangleCount)
        var rank = Array(repeating: 0, count: parent.count)
        func root(_ index: Int) -> Int {
            var i = index
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        func join(_ a: Int, _ b: Int) {
            let ra = root(a), rb = root(b)
            guard ra != rb else { return }
            if rank[ra] < rank[rb] { parent[ra] = rb }
            else { parent[rb] = ra; if rank[ra] == rank[rb] { rank[ra] += 1 } }
        }
        var edges: [Edge: Use] = [:]
        for face in 0..<mesh.triangleCount {
            if face.isMultiple(of: 4096) { try Task.checkCancellation() }
            let vertices = (0..<3).map { vertexIDs[Int(mesh.indices[face*3+$0])] }
            for i in 0..<3 {
                let a = vertices[i], b = vertices[(i+1)%3]
                let edge = Edge(a: min(a,b), b: max(a,b)), orientation = a < b ? 1 : -1
                if var use = edges[edge] {
                    join(face, use.face); use.count += 1; use.orientation += orientation; edges[edge] = use
                } else { edges[edge] = Use(count: 1, orientation: orientation, face: face) }
            }
        }
        // An edge shared by an even number of faces, half running each way, is where closed pieces touch
        // (welding joins their matching vertices). Each piece is still sealed there, so it isn't broken.
        return MeshInspection(boundaryEdges: edges.values.filter { $0.count == 1 }.count,
                              nonManifoldEdges: edges.values.filter { $0.count > 2 && !($0.count.isMultiple(of: 2) && $0.orientation == 0) }.count,
                              inconsistentEdges: edges.values.filter { $0.count == 2 && $0.orientation != 0 }.count,
                              shells: Set(parent.indices.map { root($0) }).count)
    }
}

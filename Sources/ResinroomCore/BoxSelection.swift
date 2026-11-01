import Foundation
import simd

/// Through-selection against actual projected triangles, including triangles crossing the near plane.
/// Screen coordinates use a bottom-left origin, like the macOS viewport.
public enum BoxSelection {
    public static func select(objects: [SceneObject], viewProjection: simd_float4x4,
                              viewport: SIMD2<Float>, from start: SIMD2<Float>, to end: SIMD2<Float>,
                              isCancelled: @Sendable () -> Bool = { false }) throws -> Set<UUID> {
        guard viewport.x > 0, viewport.y > 0 else { return [] }
        let low = simd_max(.zero, simd_min(start, end)), high = simd_min(viewport, simd_max(start, end))
        guard high.x > low.x, high.y > low.y else { return [] }
        let lo = low / viewport * 2 - 1, hi = high / viewport * 2 - 1
        // Clip to the selection rectangle and Metal's 0...w depth range before dividing by w.
        let planes: [SIMD4<Float>] = [SIMD4(1,0,0,-lo.x), SIMD4(-1,0,0,hi.x),
                                      SIMD4(0,1,0,-lo.y), SIMD4(0,-1,0,hi.y),
                                      SIMD4(0,0,1,0), SIMD4(0,0,-1,1)]
        var selected = Set<UUID>()
        for object in objects {
            if isCancelled() { throw CancellationError() }
            let matrix = viewProjection * object.transform.matrix
            let bounds = object.mesh.bounds
            let corners = [bounds.minimum.x,bounds.maximum.x].flatMap { x in
                [bounds.minimum.y,bounds.maximum.y].flatMap { y in
                    [bounds.minimum.z,bounds.maximum.z].map { z in matrix * SIMD4(x,y,z,1) }
                }
            }
            if planes.contains(where: { plane in corners.allSatisfy { simd_dot($0,plane) < 0 } }) { continue }
            let mesh = object.mesh
            for i in stride(from: 0, to: mesh.indices.count, by: 3) {
                if i.isMultiple(of: 12288), isCancelled() { throw CancellationError() }
                var polygon = (0..<3).map { matrix * SIMD4(mesh.positions[Int(mesh.indices[i+$0])],1) }
                for plane in planes {
                    guard !polygon.isEmpty else { break }
                    var clipped: [SIMD4<Float>] = []
                    var previous = polygon.last!, before = simd_dot(previous,plane)
                    for current in polygon {
                        let after = simd_dot(current,plane)
                        if (before >= 0) != (after >= 0) { clipped.append(previous+(current-previous)*(before/(before-after))) }
                        if after >= 0 { clipped.append(current) }
                        previous = current; before = after
                    }
                    polygon = clipped
                }
                if !polygon.isEmpty { selected.insert(object.id); break }
            }
        }
        return selected
    }
}

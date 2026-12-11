import simd

/// The gizmo's handles, along a frame's axes: the plate's (identity, Global) or a part's own (Local). Plane handles are
/// colored by their excluded (normal) axis.
public enum GizmoConstraint: Int, CaseIterable, Sendable {
    case x, y, z, yz, zx, xy, view
    public var axisIndex: Int? { rawValue < 3 ? rawValue : nil }
    public var normalIndex: Int? { (3..<6).contains(rawValue) ? rawValue-3 : nil }
    public static func axis(_ i: Int) -> SIMD3<Float> {
        [SIMD3<Float>(1,0,0),SIMD3(0,1,0),SIMD3(0,0,1)][i]
    }
    /// A frame's axis: column `i` (the plate's own axis for the identity).
    public static func axis(_ i: Int, in frame: simd_float3x3) -> SIMD3<Float> { frame[i] }
    /// Local axes for a selection: its parts' shared orientation, or nil when they're turned differently (no one
    /// "local" to follow) or nothing is selected.
    public static func localFrame(of objects: [SceneObject]) -> simd_float3x3? {
        guard let first = objects.first?.transform.orientation.normalized else { return nil }
        for object in objects.dropFirst() where abs(simd_dot(object.transform.orientation.normalized.vector, first.vector)) < 0.99999 {
            return nil
        }
        return simd_float3x3(first)
    }
    /// `v` with only the handle's free directions kept, measured along the frame's axes.
    public func constrain(_ v: SIMD3<Float>, in frame: simd_float3x3 = matrix_identity_float3x3) -> SIMD3<Float> {
        frame * (mask * (frame.transpose * v))
    }
    public var mask: SIMD3<Float> {
        if let axisIndex { return Self.axis(axisIndex) }
        if let normalIndex { return SIMD3(repeating: 1)-Self.axis(normalIndex) }
        return SIMD3(repeating: 1)
    }
    /// Closest point on an axis, or ray/plane intersection. Edge-on constraints return
    /// nil instead of generating large jumps or silently switching the drag plane.
    public func point(origin: SIMD3<Float>, direction: SIMD3<Float>, pivot: SIMD3<Float>, viewNormal: SIMD3<Float>,
                      frame: simd_float3x3 = matrix_identity_float3x3) -> SIMD3<Float>? {
        if let i = axisIndex {
            let a = frame[i], w = pivot-origin, b = simd_dot(a,direction), denominator = 1-b*b
            guard denominator > 1e-5 else { return nil }
            return pivot+a*((b*simd_dot(direction,w)-simd_dot(a,w))/denominator)
        }
        let normal = normalIndex.map { frame[$0] } ?? viewNormal
        let denominator = simd_dot(direction,normal)
        guard abs(denominator) > 1e-4 else { return nil }
        return origin+direction*(simd_dot(pivot-origin,normal)/denominator)
    }
    public static func signedAngle(from a: SIMD3<Float>, to b: SIMD3<Float>, normal: SIMD3<Float>) -> Float {
        atan2(simd_dot(normal,simd_cross(a,b)),simd_dot(a,b))
    }
}

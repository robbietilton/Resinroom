import simd

/// World-axis handles. Plane handles are colored by their excluded (normal) axis.
public enum GizmoConstraint: Int, CaseIterable, Sendable {
    case x, y, z, yz, zx, xy, view
    public var axisIndex: Int? { rawValue < 3 ? rawValue : nil }
    public var normalIndex: Int? { (3..<6).contains(rawValue) ? rawValue-3 : nil }
    public static func axis(_ i: Int) -> SIMD3<Float> {
        [SIMD3<Float>(1,0,0),SIMD3(0,1,0),SIMD3(0,0,1)][i]
    }
    public var mask: SIMD3<Float> {
        if let axisIndex { return Self.axis(axisIndex) }
        if let normalIndex { return SIMD3(repeating: 1)-Self.axis(normalIndex) }
        return SIMD3(repeating: 1)
    }
    /// Closest point on an axis, or ray/plane intersection. Edge-on constraints return
    /// nil instead of generating large jumps or silently switching the drag plane.
    public func point(origin: SIMD3<Float>, direction: SIMD3<Float>, pivot: SIMD3<Float>, viewNormal: SIMD3<Float>) -> SIMD3<Float>? {
        if let i = axisIndex {
            let a = Self.axis(i), w = pivot-origin, b = simd_dot(a,direction), denominator = 1-b*b
            guard denominator > 1e-5 else { return nil }
            return pivot+a*((b*simd_dot(direction,w)-simd_dot(a,w))/denominator)
        }
        let normal = normalIndex.map(Self.axis) ?? viewNormal
        let denominator = simd_dot(direction,normal)
        guard abs(denominator) > 1e-4 else { return nil }
        return origin+direction*(simd_dot(pivot-origin,normal)/denominator)
    }
    public static func signedAngle(from a: SIMD3<Float>, to b: SIMD3<Float>, normal: SIMD3<Float>) -> Float {
        atan2(simd_dot(normal,simd_cross(a,b)),simd_dot(a,b))
    }
}

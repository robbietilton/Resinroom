import simd

/// Camera-only orientation geometry. Screen coordinates use a bottom-left origin.
public enum ViewCube {
    public enum Face: String, CaseIterable, Sendable {
        case front, back, left, right, top, bottom
        public var angles: SIMD2<Float> {
            switch self {
            case .front: SIMD2(0, 0)
            case .back: SIMD2(.pi, 0)
            case .left: SIMD2(-.pi/2, 0)
            case .right: SIMD2(.pi/2, 0)
            case .top: SIMD2(0, .pi/2-0.001)
            case .bottom: SIMD2(0, -.pi/2+0.001)
            }
        }
        var normal: SIMD3<Float> {
            switch self {
            case .front: SIMD3(0,-1,0)
            case .back: SIMD3(0,1,0)
            case .left: SIMD3(-1,0,0)
            case .right: SIMD3(1,0,0)
            case .top: SIMD3(0,0,1)
            case .bottom: SIMD3(0,0,-1)
            }
        }
    }
    /// Choose the axis view reached by a directional orbit from the current camera.
    /// Event deltas match Camera.orbit: right drag moves toward camera-left; down drag toward top.
    public static func snapFace(yaw:Float,pitch:Float,drag:SIMD2<Float>) -> Face? {
        guard drag.x.isFinite,drag.y.isFinite,simd_length(drag)>=12 else { return nil }
        let back = SIMD3(sin(yaw)*cos(pitch),-cos(yaw)*cos(pitch),sin(pitch))
        let right = SIMD3(cos(yaw),sin(yaw),0)
        let up = simd_cross(back,right)
        let direction = back+1.5*simd_normalize(-right*drag.x+up*drag.y)
        return Face.allCases.max { simd_dot($0.normal,direction)<simd_dot($1.normal,direction) }
    }
    public struct Projection: Sendable {
        public let face: Face
        public let points: [SIMD2<Float>]
        public let depth: Float
        public func contains(_ point: SIMD2<Float>) -> Bool {
            let crosses = points.indices.map { i -> Float in
                let a = points[i], b = points[(i+1)%points.count], d = b-a, p = point-a
                return d.x*p.y-d.y*p.x
            }
            return crosses.allSatisfy { $0 >= -0.001 } || crosses.allSatisfy { $0 <= 0.001 }
        }
    }
    public static func project(yaw: Float, pitch: Float) -> [Projection] {
        let back = SIMD3(sin(yaw)*cos(pitch), -cos(yaw)*cos(pitch), sin(pitch))
        let right = SIMD3(cos(yaw), sin(yaw), 0)
        let up = simd_cross(back, right)
        return Face.allCases.compactMap { face -> Projection? in
            let n = face.normal
            guard simd_dot(n, back) > 0.002 else { return nil }
            let axis = abs(n.z) > 0 ? SIMD3<Float>(1,0,0) : SIMD3(0,0,1)
            let tangent = simd_cross(n, axis)
            let corners = [n+axis+tangent, n-axis+tangent, n-axis-tangent, n+axis-tangent]
            return Projection(face: face, points: corners.map { SIMD2(simd_dot($0,right),simd_dot($0,up)) }, depth: simd_dot(n, back))
        }.sorted { $0.depth < $1.depth }
    }
}

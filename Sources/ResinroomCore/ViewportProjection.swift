import simd

/// Extends a viewport behind docked UI without changing the image inside its content rectangle.
public enum ViewportProjection {
    public static func extending(_ projection: simd_float4x4,canvas: SIMD2<Float>,
                                 contentOrigin: SIMD2<Float>,contentSize: SIMD2<Float>) -> simd_float4x4 {
        let canvas = simd_max(canvas,SIMD2(repeating: 1))
        let scale = contentSize/canvas
        let offset = (contentOrigin*2+contentSize)/canvas-SIMD2(repeating: 1)
        var mapping = matrix_identity_float4x4
        mapping.columns.0.x = scale.x; mapping.columns.1.y = scale.y
        mapping.columns.3.x = offset.x; mapping.columns.3.y = offset.y
        return mapping*projection
    }
}

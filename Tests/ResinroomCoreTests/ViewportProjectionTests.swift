import XCTest
import simd
@testable import ResinroomCore

final class ViewportProjectionTests: XCTestCase {
    private func pixel(_ matrix: simd_float4x4,_ point: SIMD4<Float>,_ size: SIMD2<Float>) -> SIMD2<Float> {
        let p = matrix*point
        return (SIMD2(p.x,p.y)/p.w+SIMD2(repeating: 1))*size/2
    }
    func testFullCanvasLeavesProjectionUnchanged() {
        let matrix = simd_float4x4(diagonal: [0.5,0.8,-0.2,1])
        let result = ViewportProjection.extending(matrix,canvas: [1400,900],contentOrigin: .zero,contentSize: [1400,900])
        for i in 0..<4 { XCTAssertEqual(result[i],matrix[i]) }
    }
    func testFramingMatchesOriginalViewportForOrthographicAndPerspective() {
        let canvas = SIMD2<Float>(1600,1000), origin = SIMD2<Float>(281,0), content = SIMD2<Float>(1098,959)
        let ortho = simd_float4x4(diagonal: [0.7,0.9,-0.1,1])
        let perspective = simd_float4x4(columns: (SIMD4(0.7,0,0,0),SIMD4(0,0.9,0,0),SIMD4(0,0,-1,-1),SIMD4(0,0,-0.1,0)))
        for matrix in [ortho,perspective] {
            let extended = ViewportProjection.extending(matrix,canvas: canvas,contentOrigin: origin,contentSize: content)
            for point: SIMD4<Float> in [[0,0,-3,1],[0.5,0.8,-4,1],[-1,0.4,-5,1]] {
                XCTAssertLessThan(simd_distance(pixel(extended,point,canvas),origin+pixel(matrix,point,content)),0.001)
            }
        }
    }
    func testSceneReallyExtendsUnderSidebarAndInversePickingAgrees() {
        let canvas = SIMD2<Float>(1600,1000), origin = SIMD2<Float>(281,0), content = SIMD2<Float>(1098,959)
        let extended = ViewportProjection.extending(matrix_identity_float4x4,canvas: canvas,contentOrigin: origin,contentSize: content)
        let point = SIMD4<Float>(-1.2,0,0.5,1), clip = extended*point
        XCTAssertLessThan(point.x,-1) // Outside the old central viewport.
        XCTAssertGreaterThan(clip.x,-1) // Still rendered by the full-bleed canvas.
        XCTAssertLessThan(pixel(extended,point,canvas).x,origin.x)
        let position = pixel(extended,point,canvas), ndc = position/canvas*2-SIMD2(repeating: 1)
        let recovered = extended.inverse*SIMD4(ndc.x,ndc.y,0.5,1)
        XCTAssertLessThan(simd_distance(recovered/recovered.w,point),1e-5)
    }
    func testRetinaScalingDoesNotChangeProjection() {
        let matrix = simd_float4x4(diagonal: [0.7,0.9,-0.1,1])
        let one = ViewportProjection.extending(matrix,canvas: [1600,1000],contentOrigin: [281,0],contentSize: [1098,959])
        let two = ViewportProjection.extending(matrix,canvas: [3200,2000],contentOrigin: [562,0],contentSize: [2196,1918])
        for i in 0..<4 { XCTAssertEqual(one[i],two[i]) }
    }
    func testMarqueeCoordinatesPreserveObjectSelection() throws {
        let object = SceneObject(name: "Triangle",mesh: try Mesh(positions: [[-0.2,-0.2,0.5],[0.2,-0.2,0.5],[0,0.2,0.5]],indices: [0,1,2]))
        let canvas = SIMD2<Float>(1600,1000), origin = SIMD2<Float>(281,0), content = SIMD2<Float>(1098,959)
        let extended = ViewportProjection.extending(matrix_identity_float4x4,canvas: canvas,contentOrigin: origin,contentSize: content)
        let old = try BoxSelection.select(objects: [object],viewProjection: matrix_identity_float4x4,viewport: content,from: content*0.35,to: content*0.65)
        let new = try BoxSelection.select(objects: [object],viewProjection: extended,viewport: canvas,from: origin+content*0.35,to: origin+content*0.65)
        XCTAssertEqual(old,[object.id]); XCTAssertEqual(new,old)
    }
}

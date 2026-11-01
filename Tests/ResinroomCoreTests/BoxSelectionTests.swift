import XCTest
import simd
@testable import ResinroomCore

final class BoxSelectionTests: XCTestCase {
    private func triangle(_ points: [SIMD3<Float>] = [[-0.2,-0.2,0.5],[0.2,-0.2,0.5],[0,0.2,0.5]]) throws -> SceneObject {
        SceneObject(name: "Triangle",mesh: try Mesh(positions: points,indices: [0,1,2]))
    }
    private func select(_ objects: [SceneObject], from: SIMD2<Float> = [10,10], to: SIMD2<Float> = [90,90],
                        matrix: simd_float4x4 = matrix_identity_float4x4) throws -> Set<UUID> {
        try BoxSelection.select(objects: objects,viewProjection: matrix,viewport: [100,100],from: from,to: to)
    }
    func testMultiplePartsAcrossDepthAndObjectTransforms() throws {
        var a = try triangle(), b = try triangle(), c = try triangle()
        a.transform.position.x = -0.5
        b.transform.position = [-0.45,0,0.2]
        c.transform.position.x = 0.6
        XCTAssertEqual(try select([a,b,c],from: [10,10],to: [50,90]), [a.id,b.id])
    }
    func testAllFourDragDirectionsSelectTheSameGeometry() throws {
        let object = try triangle()
        for (a,b): (SIMD2<Float>,SIMD2<Float>) in [([30,30],[70,70]),([70,70],[30,30]),([30,70],[70,30]),([70,30],[30,70])] {
            XCTAssertEqual(try select([object],from: a,to: b), [object.id])
        }
    }
    func testTriangleCrossingOrEnclosingBoxDoesNotNeedAVertexInside() throws {
        let object = try triangle([[-0.8,-0.8,0.5],[0.8,-0.8,0.5],[0,0.8,0.5]])
        XCTAssertEqual(try select([object],from: [47,45],to: [53,55]), [object.id])
    }
    func testEmptyAreaInsideProjectedBoundsDoesNotSelectMesh() throws {
        let object = try triangle([[-0.8,-0.8,0.5],[0.8,-0.8,0.5],[-0.8,0.8,0.5]])
        XCTAssertTrue(try select([object],from: [70,70],to: [80,80]).isEmpty)
    }
    func testNearFarAndBehindCameraClipping() throws {
        let crossing = try triangle([[-0.5,-0.5,-0.5],[0.5,-0.5,0.5],[0,0.5,0.5]])
        let behindNear = try triangle([[-0.2,-0.2,-1],[0.2,-0.2,-1],[0,0.2,-1]])
        let beyondFar = try triangle([[-0.2,-0.2,2],[0.2,-0.2,2],[0,0.2,2]])
        XCTAssertEqual(try select([crossing,behindNear,beyondFar]), [crossing.id])
        let perspective = simd_float4x4(columns: (SIMD4(1,0,0,0),SIMD4(0,1,0,0),SIMD4(0,0,-1.1,-1),SIMD4(0,0,-0.1,0)))
        let rear = try triangle(), front = try triangle([[-0.2,-0.2,-0.5],[0.2,-0.2,-0.5],[0,0.2,-0.5]])
        XCTAssertEqual(try select([rear,front],matrix: perspective), [front.id])
    }
    func testCancellationAndEmptyOrOffscreenRectangles() throws {
        let object = try triangle()
        XCTAssertThrowsError(try BoxSelection.select(objects: [object],viewProjection: matrix_identity_float4x4,
                                                    viewport: [100,100],from: [10,10],to: [90,90],isCancelled: { true }))
        XCTAssertTrue(try select([object],from: [50,50],to: [50,50]).isEmpty)
        XCTAssertTrue(try select([object],from: [-20,-20],to: [-10,-10]).isEmpty)
        XCTAssertEqual(try select([object],from: [-50,-50],to: [150,150]), [object.id])
    }
}

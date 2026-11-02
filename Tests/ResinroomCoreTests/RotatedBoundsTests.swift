import XCTest
import simd
@testable import ResinroomCore

final class RotatedBoundsTests:XCTestCase {
    private func diamond() throws -> SceneObject {
        let p:[SIMD3<Float>] = [[-80,0,0],[0,-80,0],[80,0,0],[0,80,0],
                               [-80,0,8],[0,-80,8],[80,0,8],[0,80,8]]
        let mesh = try Mesh(positions:p,indices:[0,2,1,0,3,2,4,5,6,4,6,7,
            0,1,5,0,5,4,1,2,6,1,6,5,2,3,7,2,7,6,3,0,4,3,4,7])
        var o = SceneObject(name:"Rounded footprint regression",mesh:mesh)
        o.transform.rotation.z = 45
        return o
    }
    func testRotatedMeshFitsEvenWhenTransformedLocalBoxDoesNot() throws {
        let o = try diamond()
        XCTAssertTrue(BuildPlate.contains(o.worldBounds))
        XCTAssertEqual(o.worldBounds.maximum.y,80/sqrt(2),accuracy:0.001)
        XCTAssertNoThrow(try PlateSlice(objects:[o],thickness:0.05,supports:nil,width:64,height:32))
        XCTAssertNoThrow(try PlateSlice(objects:[o],thickness:0.05,supports:.init(),width:64,height:32))
    }
    func testBoundsCacheFollowsValueCopiesAndAllTransformChanges() throws {
        let original = try diamond()
        let expected = original.worldBounds
        var edited = original
        edited.transform.position = [30,20,10]
        edited.transform.rotation = [17,22,31]
        edited.transform = edited.transform.scaled(by:SIMD3(1.1,0.9,1.2),about:.zero)
        let m = edited.transform.matrix
        let exact = Bounds(points:edited.mesh.positions.map {
            let p = m*SIMD4($0,1); return SIMD3(p.x,p.y,p.z)
        })
        XCTAssertEqual(edited.worldBounds.minimum,exact.minimum)
        XCTAssertEqual(edited.worldBounds.maximum,exact.maximum)
        XCTAssertEqual(original.worldBounds.minimum,expected.minimum)
        XCTAssertEqual(edited.worldBounds.maximum,exact.maximum)
    }
    func testActualOverflowAndSupportedHeightStillFail() throws {
        var o = try diamond()
        o.transform.position.y = 20
        XCTAssertFalse(BuildPlate.contains(o.worldBounds))
        XCTAssertThrowsError(try PlateSlice(objects:[o],thickness:0.05,supports:nil,width:64,height:32))
        o = try diamond(); o.transform.position.z = 220
        XCTAssertTrue(BuildPlate.contains(o.worldBounds))
        XCTAssertThrowsError(try PlateSlice(objects:[o],thickness:0.05,supports:.init(),width:64,height:32))
    }
}

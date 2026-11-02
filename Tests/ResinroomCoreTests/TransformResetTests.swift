import XCTest
import simd
@testable import ResinroomCore

final class TransformResetTests: XCTestCase {
    func testMoveCentersGroupAndDropsWithoutStacking() {
        var a = SceneObject(name:"A",mesh:.calibrationBlock()),b = a
        b.id = UUID(); a.transform.position = [40,10,5]; b.transform.position = [80,20,15]
        let result = TransformReset.applying(to:[a,b],selection:[a.id,b.id],component:.move)
        let bounds = Bounds(points:result.flatMap { [$0.worldBounds.minimum,$0.worldBounds.maximum] })
        XCTAssertEqual(bounds.center.x,0,accuracy:0.001); XCTAssertEqual(bounds.center.y,0,accuracy:0.001)
        XCTAssertEqual(bounds.minimum.z,0,accuracy:0.001)
        XCTAssertEqual(result[1].transform.position-result[0].transform.position,b.transform.position-a.transform.position)
        XCTAssertEqual(result[0].transform.scale,a.transform.scale)
    }
    func testRotateResetsAnglesPreservingScaleAndCenter() {
        var object = SceneObject(name:"A",mesh:.calibrationBlock())
        object.transform.position.z = 100; object.transform.rotation = [20,35,80]; object.transform.scale = 0.5
        let result = TransformReset.applying(to:[object],selection:[object.id],component:.rotate)[0]
        XCTAssertEqual(result.transform.rotation,.zero); XCTAssertEqual(result.transform.scale,0.5)
        XCTAssertLessThan(simd_length(result.worldBounds.center-object.worldBounds.center),0.001)
    }
    func testScaleRemovesUniformAndNonuniformStretchPreservingRotation() {
        var object = SceneObject(name:"A",mesh:.calibrationBlock())
        object.transform.position.z = 100; object.transform.rotation = [20,35,80]; object.transform.scale = 2
        object.transform = object.transform.scaled(by:[1.5,0.6,2.1],about:object.worldBounds.center)
        let result = TransformReset.applying(to:[object],selection:[object.id],component:.scale)[0]
        XCTAssertEqual(result.transform.rotation,object.transform.rotation)
        XCTAssertEqual(result.transform.scale,1)
        XCTAssertLessThan(simd_length(result.transform.worldAxisScale-SIMD3<Float>(repeating:1)),0.001)
        XCTAssertLessThan(simd_length(result.worldBounds.center-object.worldBounds.center),0.001)
    }
    func testResetSkipsHiddenAndUnselectedAndKeepsPartsAbovePlate() {
        var a = SceneObject(name:"A",mesh:.calibrationBlock()),hidden = a,b = a
        hidden.id = UUID(); hidden.isVisible = false; b.id = UUID(); a.transform.rotation = [30,40,50]
        hidden.transform.rotation = a.transform.rotation; b.transform.rotation = a.transform.rotation
        let result = TransformReset.applying(to:[a,hidden,b],selection:[a.id,hidden.id],component:.rotate)
        XCTAssertEqual(result[1].transform,hidden.transform); XCTAssertEqual(result[2].transform,b.transform)
        XCTAssertGreaterThanOrEqual(result[0].worldBounds.minimum.z,-0.001)
    }
}

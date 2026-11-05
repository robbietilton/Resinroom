import XCTest
import simd
@testable import ResinroomCore

final class TransformResetTests: XCTestCase {
    func testCenteredOffOriginModelDoesNotOfferMoveResetWithSupports() throws {
        let source = Mesh.calibrationBlock()
        let offset = SIMD3<Float>(235.49, 0, -13.26)
        let mesh = try Mesh(positions: source.positions.map { $0 + offset }, indices: source.indices)
        var object = SceneObject(name: "Imported case", mesh: mesh)
        object.transform.position = -offset
        XCTAssertNotEqual(object.transform.position, .zero)
        for enabled in [true, false] {
            for elevation in [5.0, 10.0] {
                var settings = SLASupports.Settings(); settings.elevation = elevation
                object.supports = .init(enabled: enabled, settings: settings)
                XCTAssertFalse(TransformReset.canApply(to: [object], selection: [object.id], component: .move))
            }
        }
        object.transform.position.x += 1
        XCTAssertTrue(TransformReset.canApply(to: [object], selection: [object.id], component: .move))
    }
    func testCenteredTiltedModelAndGroupDoNotOfferNoOpMoveReset() {
        var a = SceneObject(name: "A", mesh: .calibrationBlock()), b = a
        a.transform.rotation = [25, 35, 0]; a.centerOnPlate()
        XCTAssertGreaterThan(a.transform.position.z, 0)
        XCTAssertFalse(TransformReset.canApply(to: [a], selection: [a.id], component: .move))
        b.id = UUID(); b.transform.position.x = 60
        let centered = TransformReset.applying(to: [a,b], selection: [a.id,b.id], component: .move)
        XCTAssertFalse(TransformReset.canApply(to: centered, selection: [a.id,b.id], component: .move))
        var moved = centered; moved[0].transform.position.y += 0.1
        XCTAssertTrue(TransformReset.canApply(to: moved, selection: [a.id,b.id], component: .move))
    }
    func testMoveResetIgnoresTinyResidueAndUnselectedOrHiddenObjects() {
        var a = SceneObject(name: "A", mesh: .calibrationBlock()), b = a
        a.transform.position = [0.00001,0,0.00001]
        b.id = UUID(); b.transform.position.x = 20
        XCTAssertFalse(TransformReset.canApply(to: [a,b], selection: [a.id], component: .move))
        b.isVisible = false
        XCTAssertFalse(TransformReset.canApply(to: [a,b], selection: [a.id,b.id], component: .move))
    }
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
    func testPlacementDescribesThePartNotItsMeshOrigin() {
        // The block's origin is at the centre of its bottom face, so turning it moves its centre away from the origin.
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.rotation = SIMD3(90,0,0)
        object.centerOnPlate()
        XCTAssertNotEqual(object.transform.position.y,0,accuracy: 1,"The stored position isn't the part's centre")
        XCTAssertEqual(object.placement.x,0,accuracy: 0.001)
        XCTAssertEqual(object.placement.y,0,accuracy: 0.001)
        XCTAssertEqual(object.placement.z,0,accuracy: 0.001)
    }
    func testPlacingMovesThePartToThoseValues() {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.rotation = SIMD3(35,20,0)
        object.transform = object.transform(placedAt: SIMD3(12,-7,3))
        XCTAssertEqual(object.placement.x,12,accuracy: 0.001)
        XCTAssertEqual(object.placement.y,-7,accuracy: 0.001)
        XCTAssertEqual(object.placement.z,3,accuracy: 0.001)
    }
    func testTypedRotationTurnsAboutThePartCentre() {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.position = SIMD3(30,10,5)
        let center = object.worldBounds.center
        object.transform = object.transform(rotatedTo: SIMD3(40,0,25))
        XCTAssertEqual(simd_distance(object.worldBounds.center,center),0,accuracy: 0.001)
        XCTAssertEqual(object.transform.rotation.x,40)
    }
}

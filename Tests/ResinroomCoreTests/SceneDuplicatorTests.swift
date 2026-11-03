import XCTest
import simd
@testable import ResinroomCore

final class SceneDuplicatorTests: XCTestCase {
    private func separated(_ a: Bounds,_ b: Bounds,gap: Float) -> Bool {
        a.maximum.x+gap <= b.minimum.x+0.0001 || b.maximum.x+gap <= a.minimum.x+0.0001 ||
        a.maximum.y+gap <= b.minimum.y+0.0001 || b.maximum.y+gap <= a.minimum.y+0.0001
    }
    func testNearbyCopySharesMeshButHasNewIdentityAndPreservesTransform() throws {
        var original = SceneObject(name: "Part",mesh: .calibrationBlock())
        original.transform.rotation = [15,20,35]
        original.transform = original.transform.scaled(by: SIMD3<Float>(1.1,0.9,1.2),about: .zero)
        original.dropToPlate()
        let before = original.transform
        let copy = try SceneDuplicator.copies(of: [original.id],in: [original])[0]
        XCTAssertNotEqual(copy.id,original.id)
        XCTAssertEqual(copy.mesh.id,original.mesh.id)
        XCTAssertEqual(copy.mesh.positions,original.mesh.positions)
        XCTAssertEqual(copy.transform.rotation,original.transform.rotation)
        XCTAssertEqual(copy.transform.scale,original.transform.scale)
        XCTAssertEqual(copy.transform.position.z,original.transform.position.z)
        var restored = copy.transform; restored.position = original.transform.position
        XCTAssertEqual(restored,original.transform)
        XCTAssertTrue(BuildPlate.contains(copy.worldBounds))
        XCTAssertTrue(separated(copy.worldBounds,original.worldBounds,gap: 5))
        XCTAssertEqual(original.transform,before)
    }
    func testFindsNearestGapAndAvoidsAnOccupiedNeighbor() throws {
        let original = SceneObject(name: "Part",mesh: .calibrationBlock())
        var blocker = original; blocker.id = UUID(); blocker.transform.position.y = 25
        let copy = try SceneDuplicator.copies(of: [original.id],in: [original,blocker])[0]
        // Top is blocked; bottom is closer than either horizontal neighbor.
        XCTAssertEqual(copy.transform.position.x,0,accuracy: 0.001)
        XCTAssertEqual(copy.transform.position.y,-25.001,accuracy: 0.001)
        for other in [original,blocker] { XCTAssertTrue(separated(copy.worldBounds,other.worldBounds,gap: 5)) }
    }
    func testRepeatedDuplicationStaysInsidePlateWithoutMovingOtherParts() throws {
        var objects = [SceneObject(name: "Part",mesh: .calibrationBlock())]
        for _ in 0..<14 {
            let before = objects.map(\.transform)
            let copy = try SceneDuplicator.copies(of: [objects.last!.id],in: objects)[0]
            XCTAssertEqual(objects.map(\.transform),before)
            XCTAssertTrue(BuildPlate.contains(copy.worldBounds))
            for other in objects { XCTAssertTrue(separated(copy.worldBounds,other.worldBounds,gap: 5)) }
            objects.append(copy)
        }
        XCTAssertEqual(Set(objects.map(\.id)).count,15)
    }
    func testGroupKeepsRelativePositionsAndSupportEnvelopeClearance() throws {
        var a = SceneObject(name: "A",mesh: .calibrationBlock()), b = SceneObject(name: "B",mesh: .calibrationBlock())
        a.transform.position.x = -20; b.transform.position = [20,0,10]
        let copies = try SceneDuplicator.copies(of: [a.id,b.id],in: [a,b],padding: 3,lift: 6)
        XCTAssertEqual(copies.count,2)
        XCTAssertLessThan(simd_distance(copies[1].transform.position-copies[0].transform.position,b.transform.position-a.transform.position),0.001)
        for copy in copies {
            for original in [a,b] { XCTAssertTrue(separated(copy.worldBounds,original.worldBounds,gap: 11)) }
            let box = copy.worldBounds
            XCTAssertGreaterThanOrEqual(box.minimum.x-3,-BuildPlate.size.x/2+3-0.001)
            XCTAssertLessThanOrEqual(box.maximum.y+3,BuildPlate.size.y/2-3+0.001)
        }
    }
    func testEdgePlacementFindsSpaceOnOtherSide() throws {
        var part = SceneObject(name: "Edge",mesh: .calibrationBlock()); part.transform.position = [90,49,0]
        let copy = try SceneDuplicator.copies(of: [part.id],in: [part])[0]
        XCTAssertTrue(BuildPlate.contains(copy.worldBounds))
        XCTAssertEqual(copy.transform.position.x,90,accuracy: 0.001)
        XCTAssertLessThanOrEqual(copy.transform.position.y,part.transform.position.y)
    }
    func testFullPlateFallsBackToOverlapAndInvalidSettingsFailWithoutChangingInput() throws {
        var part = SceneObject(name: "Full plate",mesh: .calibrationBlock())
        part.transform = part.transform.scaled(by: SIMD3<Float>(217/30,120/20,1),about: .zero)
        let before = part.transform
        let copy = try XCTUnwrap(SceneDuplicator.copies(of:[part.id],in:[part]).first)
        XCTAssertNotEqual(copy.transform.position,before.position)
        XCTAssertEqual(copy.transform.rotation,before.rotation)
        XCTAssertEqual(copy.transform.position.z,before.position.z)
        XCTAssertTrue(BuildPlate.contains(copy.worldBounds))
        XCTAssertNotEqual(copy.id,part.id)
        XCTAssertEqual(copy.mesh.id,part.mesh.id)
        XCTAssertEqual(part.transform,before)
        XCTAssertThrowsError(try SceneDuplicator.copies(of: [part.id],in: [part],spacing: .nan))
        var tall = SceneObject(name: "Tall",mesh: .calibrationBlock())
        tall.transform = tall.transform.scaled(by: SIMD3<Float>(1,1,230/40),about: .zero)
        let tallCopy = try XCTUnwrap(SceneDuplicator.copies(of:[tall.id],in:[tall],lift:6).first)
        XCTAssertNotEqual(tallCopy.transform.position,tall.transform.position)
        XCTAssertEqual(tallCopy.transform.position.z,tall.transform.position.z)
        XCTAssertTrue(try SceneDuplicator.copies(of: [],in: [part]).isEmpty)
    }
    func testOversizedGroupDuplicatesWithSharedVisibleOffset() throws {
        var a = SceneObject(name:"A",mesh:.calibrationBlock())
        var b = SceneObject(name:"B",mesh:.calibrationBlock())
        a.transform.position.x = -100; b.transform.position = [100,0,10]
        let copies = try SceneDuplicator.copies(of:[a.id,b.id],in:[a,b],padding:8)
        XCTAssertEqual(copies.count,2)
        let delta = copies[0].transform.position-a.transform.position
        XCTAssertGreaterThan(simd_length(delta),0)
        XCTAssertEqual(copies[1].transform.position-b.transform.position,delta)
        XCTAssertEqual(delta.x,0) // Oversized X must not be pushed farther outside.
        XCTAssertEqual(delta.z,0)
        XCTAssertTrue(Set(copies.map(\.id)).isDisjoint(with:[a.id,b.id]))
        XCTAssertEqual(copies.map(\.mesh.id),[a.mesh.id,b.mesh.id])
    }

    func testOverlappingFallbackMovesInwardAtPlateCorner() throws {
        var part = SceneObject(name:"Large corner part",mesh:.calibrationBlock())
        part.transform = part.transform.scaled(by:SIMD3<Float>(210/30,115/20,1),about:.zero)
        part.transform.position = [6.5,5.5,0]
        let copy = try XCTUnwrap(SceneDuplicator.copies(of:[part.id],in:[part],padding:5).first)
        XCTAssertLessThanOrEqual(copy.transform.position.x,part.transform.position.x)
        XCTAssertLessThanOrEqual(copy.transform.position.y,part.transform.position.y)
        XCTAssertTrue(BuildPlate.contains(copy.worldBounds))
        XCTAssertEqual(copy.transform.position.z,part.transform.position.z)
    }

    func testTenOverlappingDuplicatesUseOtherDirectionsWithoutCoincidentCopies() throws {
        var original = SceneObject(name:"Case",mesh:.calibrationBlock())
        original.transform = original.transform.scaled(by:SIMD3<Float>(150/30,74/20,1),about:.zero)
        var objects = [original]
        for _ in 0..<10 {
            let before = objects.map(\.transform)
            let copy = try XCTUnwrap(SceneDuplicator.copies(of:[objects.last!.id],in:objects,padding:3).first)
            XCTAssertTrue(BuildPlate.contains(copy.worldBounds))
            for existing in objects {
                XCTAssertGreaterThan(simd_distance(copy.worldBounds.center,existing.worldBounds.center),0.05)
            }
            XCTAssertEqual(objects.map(\.transform),before)
            objects.append(copy)
        }
        XCTAssertGreaterThan(Set(objects.map {Int(($0.transform.position.x*100).rounded())}).count,1)
        XCTAssertGreaterThan(Set(objects.map {Int(($0.transform.position.y*100).rounded())}).count,1)
    }
    func testRepeatedCopiesUseTightClearanceInsteadOfReturningToSameSpot() throws {
        var original = SceneObject(name:"Nearly full",mesh:.calibrationBlock())
        original.transform = original.transform.scaled(by:SIMD3<Float>(217/30,120/20,1),about:.zero)
        var objects = [original]
        for _ in 0..<10 {
            let copy = try XCTUnwrap(SceneDuplicator.copies(of:[objects.last!.id],in:objects).first)
            XCTAssertTrue(BuildPlate.contains(copy.worldBounds))
            XCTAssertTrue(objects.allSatisfy {simd_distance($0.worldBounds.center,copy.worldBounds.center)>0.05})
            objects.append(copy)
        }
    }

}

import XCTest
@testable import ResinroomCore

final class PlateArrangerTests: XCTestCase {
    func testArrangementPreservesIdentityAndKeepsSpacingAcrossRows() throws {
        let mesh = Mesh.calibrationBlock()
        let original = (0..<20).map { SceneObject(name: "Part \($0)", mesh: mesh) }
        let result = try PlateArranger.arrange(original)
        XCTAssertEqual(result.map(\.id), original.map(\.id))
        XCTAssertEqual(result.map { $0.mesh.id }, original.map { $0.mesh.id })
        for i in result.indices {
            let a = result[i].worldBounds
            XCTAssertTrue(BuildPlate.contains(a))
            XCTAssertEqual(a.minimum.z, 0, accuracy: 0.001)
            XCTAssertGreaterThanOrEqual(a.minimum.x, -BuildPlate.size.x/2 + 3 - 0.001)
            XCTAssertLessThanOrEqual(a.maximum.x, BuildPlate.size.x/2 - 3 + 0.001)
            XCTAssertGreaterThanOrEqual(a.minimum.y, -BuildPlate.size.y/2 + 3 - 0.001)
            XCTAssertLessThanOrEqual(a.maximum.y, BuildPlate.size.y/2 - 3 + 0.001)
            for j in result.indices where j > i {
                let b = result[j].worldBounds
                XCTAssertTrue(a.maximum.x + 4.999 <= b.minimum.x || b.maximum.x + 4.999 <= a.minimum.x ||
                              a.maximum.y + 4.999 <= b.minimum.y || b.maximum.y + 4.999 <= a.minimum.y)
            }
        }
        XCTAssertEqual(try PlateArranger.arrange(original).map(\.transform), result.map(\.transform))
    }
    func testRotatedScaledPartIsPlacedWithoutReorienting() throws {
        var part = SceneObject(name: "Tilted", mesh: .calibrationBlock())
        part.transform.rotation = SIMD3(20, 35, 17); part.transform.scale = 1.5
        part.transform.position = SIMD3(500, -200, 80)
        let result = try PlateArranger.arrange([part])[0]
        XCTAssertEqual(result.transform.rotation, part.transform.rotation)
        XCTAssertEqual(result.transform.scale, part.transform.scale)
        XCTAssertEqual(result.worldBounds.minimum.z, 0, accuracy: 0.001)
        XCTAssertTrue(BuildPlate.contains(result.worldBounds))
    }
    func testFailureDoesNotAlterInput() {
        let parts = (0..<100).map { SceneObject(name: "Part \($0)", mesh: .calibrationBlock()) }
        let transforms = parts.map(\.transform)
        XCTAssertThrowsError(try PlateArranger.arrange(parts))
        XCTAssertEqual(parts.map(\.transform), transforms)
        var tall = parts[0]; tall.transform.scale = 6
        XCTAssertThrowsError(try PlateArranger.arrange([tall]))
    }
    func testEmptyAndInvalidSettings() throws {
        XCTAssertTrue(try PlateArranger.arrange([]).isEmpty)
        for spacing: Float in [-1, .nan, .infinity] {
            XCTAssertThrowsError(try PlateArranger.arrange([], spacing: spacing))
        }
        XCTAssertThrowsError(try PlateArranger.arrange([], margin: 64))
    }
    func testInPlaneRotationFitsWithoutChangingPrintHeight() throws {
        let block = Mesh.calibrationBlock()
        let mesh = try Mesh(positions:block.positions.map { SIMD3($0.x*(110.0/30),$0.y*3.5,$0.z*0.5) },indices:block.indices)
        let original = [SceneObject(name:"A",mesh:mesh),SceneObject(name:"B",mesh:mesh)]
        XCTAssertThrowsError(try PlateArranger.arrange(original))
        let result = try PlateArranger.arrangeWithRotations(original,spacing:10.4,margin:5.7,lift:6)
        XCTAssertEqual(result.map(\.id),original.map(\.id))
        for o in result {
            XCTAssertTrue(BuildPlate.contains(o.worldBounds))
            XCTAssertLessThanOrEqual(o.worldBounds.maximum.z+6,BuildPlate.size.z)
            XCTAssertEqual(o.transform.scale,1)
            XCTAssertEqual(o.worldBounds.size.z, original[0].worldBounds.size.z, accuracy: 0.001)
        }
        let a=result[0].worldBounds,b=result[1].worldBounds
        XCTAssertTrue(a.maximum.x+10.399 <= b.minimum.x || b.maximum.x+10.399 <= a.minimum.x ||
                      a.maximum.y+10.399 <= b.minimum.y || b.maximum.y+10.399 <= a.minimum.y)
        XCTAssertEqual(try PlateArranger.arrangeWithRotations(original,spacing:10.4,margin:5.7,lift:6).map(\.transform),result.map(\.transform))
    }
    func testRotationFallbackKeepsAlreadyFittingTilt() throws {
        var a=SceneObject(name:"A",mesh:.calibrationBlock());a.transform.rotation=[15,20,30]
        XCTAssertEqual(try PlateArranger.arrangeWithRotations([a])[0].transform.rotation,a.transform.rotation)
    }

    func testArrangeRefusesToTiltPartsToMakeThemFit() throws {
        let block = Mesh.calibrationBlock()
        let mesh = try Mesh(positions: block.positions.map {
            SIMD3($0.x * 5, $0.y * 3.7, $0.z * 0.5)
        }, indices: block.indices)
        let parts = [SceneObject(name: "A", mesh: mesh), SceneObject(name: "B", mesh: mesh)]
        XCTAssertThrowsError(try PlateArranger.arrangeWithRotations(parts))
        XCTAssertTrue(parts.allSatisfy { $0.transform.rotation == .zero })
    }

}

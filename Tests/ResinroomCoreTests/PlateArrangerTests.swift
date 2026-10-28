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
}

import XCTest
@testable import ResinroomCore

final class PlateSliceTests: XCTestCase {
    func testPlateSlicesWithoutTemplateAndKeepsLayerHeight() throws {
        let object = SceneObject(name: "Block", mesh: .calibrationBlock())
        let slice = try PlateSlice(objects: [object], thickness: 0.05, supports: nil, width: 2230, height: 1260)
        XCTAssertEqual(slice.count, 800)
        XCTAssertEqual(slice.thickness, 0.05)
        let layer = try slice.layer(300)
        XCTAssertEqual(layer.litPixels, 60_000)
        XCTAssertTrue(layer.basicIssues.isEmpty)
        XCTAssertThrowsError(try slice.layer(800))
        XCTAssertThrowsError(try slice.layer(-1))
    }
    func testSupportsAndMaterialLayerHeightAffectStack() throws {
        let object = SceneObject(name: "Block", mesh: .calibrationBlock())
        let slice = try PlateSlice(objects: [object], thickness: 0.1, supports: .init(), width: 223, height: 126)
        XCTAssertNotNil(slice.supports)
        XCTAssertEqual(slice.lift, 5.0)
        XCTAssertEqual(slice.count, 450)
    }
    func testInvalidInputsAndOutOfBoundsRejected() throws {
        let object = SceneObject(name: "Block", mesh: .calibrationBlock())
        XCTAssertThrowsError(try PlateSlice(objects: [], thickness: 0.05, supports: nil))
        for thickness in [0, -1, Double.nan, Double.infinity] {
            XCTAssertThrowsError(try PlateSlice(objects: [object], thickness: thickness, supports: nil))
        }
        var outside = object; outside.transform.position.x = 500
        XCTAssertThrowsError(try PlateSlice(objects: [outside], thickness: 0.05, supports: nil))
        XCTAssertThrowsError(try PlateSlice(objects: [object], thickness: 0.05, supports: nil, width: 0))
    }
}

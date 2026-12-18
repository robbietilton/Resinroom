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
    func testPlateAfterPlanningUsesCurrentPose() throws {
        var part = SceneObject(name: "Box", mesh: .calibrationBlock())
        let settings = SLASupports.Settings()
        let plan = try SLASupports.plan([part], settings: settings, thickness: 0.1)
        let original = try PlateSlice(objects: [part], thickness: 0.1, supports: settings, planned: plan)
        part.transform.position.x += 25
        let moved = try PlateSlice(objects: [part], thickness: 0.1, supports: nil)
        let raster = moved.raster
        let a = try XCTUnwrap(original.slicer.layer(1, thickness: 0.1, raster: raster).bounds)
        let b = try XCTUnwrap(moved.slicer.layer(1, thickness: 0.1, raster: raster).bounds)
        XCTAssertEqual(b.x0 - a.x0, 25, accuracy: 0.2)
    }

    func testReloadedGeometryCannotInheritOldIndicesOrPlan() throws {
        let part = SceneObject(name: "Box", mesh: .calibrationBlock())
        _ = try SLASupports.plan([part], settings: .init(), thickness: 0.1)
        let smaller = try Mesh(positions: part.mesh.positions.map { $0 / 2 },
                               indices: part.mesh.indices, id: part.mesh.id)
        var loaded = SceneObject(name: part.name, mesh: smaller)
        loaded.id = part.id
        let slice = try PlateSlice(objects: [loaded], thickness: 0.1, supports: nil)
        XCTAssertEqual(slice.count, 200)
        XCTAssertEqual(loaded.worldBounds.size, part.worldBounds.size / 2)
        XCTAssertEqual(try PrintEstimate.modelMillilitres([part,loaded]), 27, accuracy: 0.001)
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

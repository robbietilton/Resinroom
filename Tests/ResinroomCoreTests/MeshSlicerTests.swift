import XCTest
@testable import ResinroomCore

final class MeshSlicerTests: XCTestCase {
    // 0.1 mm pixels, 40 × 30 mm screen; block edges land exactly on pixel boundaries.
    private let raster = PlateRaster(width: 400, height: 300, pitchX: 0.1, pitchY: 0.1)

    private func box(_ size: SIMD3<Float>, at offset: SIMD3<Float> = .zero, inward: Bool = false) throws -> Mesh {
        let unit = Mesh.calibrationBlock() // 30 × 20 × 40, centred in XY, z from 0.
        let positions = unit.positions.map { p in SIMD3(p.x / 30 * size.x, p.y / 20 * size.y, p.z / 40 * size.z) + offset }
        var indices = unit.indices
        if inward { for i in stride(from: 0, to: indices.count, by: 3) { indices.swapAt(i + 1, i + 2) } }
        return try Mesh(positions: positions, indices: indices)
    }

    func testBlockSlicesToExactArea() throws {
        let slicer = try MeshSlicer(objects: [SceneObject(name: "block", mesh: .calibrationBlock())])
        XCTAssertEqual(slicer.layerCount(thickness: 0.05), 800)
        let layer = slicer.layer(10, thickness: 0.05, raster: raster)
        XCTAssertEqual(layer.litPixels, 300 * 200)
        XCTAssertEqual(layer.contours, 1)
        let b = try XCTUnwrap(layer.bounds)
        XCTAssertEqual(b.x0, -15, accuracy: 1e-9); XCTAssertEqual(b.x1, 15, accuracy: 1e-9)
        XCTAssertEqual(b.y0, -10, accuracy: 1e-9); XCTAssertEqual(b.y1, 10, accuracy: 1e-9)
        XCTAssertEqual(try PW0.decode(layer.image, width: 400, height: 300).litPixels, 60_000)
        XCTAssertEqual(slicer.layer(800, thickness: 0.05, raster: raster).litPixels, 0) // Above the part.
    }

    func testHoleStaysOpenAndOverlapsMerge() throws {
        // Frame: 20 × 20 outer, 10 × 10 inward-wound inner (a correctly oriented through-hole).
        let outer = SceneObject(name: "outer", mesh: try box([20, 20, 5]))
        let inner = SceneObject(name: "hole", mesh: try box([10, 10, 5], inward: true))
        let frame = try MeshSlicer(objects: [outer, inner]).layer(3, thickness: 0.5, raster: raster)
        XCTAssertEqual(frame.litPixels, (400 - 100) * 100)
        XCTAssertEqual(frame.contours, 2)

        // Two overlapping blocks (x −15…15 and −5…25): union, not XOR. The 40 mm screen clips x at +20.
        var shifted = SceneObject(name: "b", mesh: .calibrationBlock()); shifted.transform.position.x = 10
        let pair = try MeshSlicer(objects: [SceneObject(name: "a", mesh: .calibrationBlock()), shifted])
        XCTAssertEqual(pair.layer(0, thickness: 0.05, raster: raster).litPixels, 350 * 200)
    }

    func testRejectsPartsBelowThePlate() {
        var sunk = SceneObject(name: "sunk", mesh: .calibrationBlock()); sunk.transform.position.z = -1
        XCTAssertThrowsError(try MeshSlicer(objects: [sunk]))
        XCTAssertThrowsError(try MeshSlicer(objects: []))
    }

    func testExportRefusesUnsupportedPlacements() throws {
        let template = try PP1File(archive: ZipArchive(data: PP1WriterTests.template()))
        var floating = SceneObject(name: "float", mesh: .calibrationBlock()); floating.transform.position.z = 2
        XCTAssertThrowsError(try PlateExport.export([floating], template: template))
        var outside = SceneObject(name: "far", mesh: .calibrationBlock()); outside.transform.position.x = 500
        XCTAssertThrowsError(try PlateExport.export([outside], template: template))
        // A resting part exports and reads back with one layer per 0.5 mm of the 40 mm block.
        let file = try PP1File(archive: ZipArchive(data: PlateExport.export([SceneObject(name: "ok", mesh: .calibrationBlock())], template: template)))
        XCTAssertEqual(file.layers.count, 80)
        XCTAssertEqual(try file.layer(40).litPixels, 30 * 20) // 1 mm pixels in the test template.
    }
}

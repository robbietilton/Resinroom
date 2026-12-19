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

    func testAllEdgeOrdersAtVertexAndInteriorHeights() throws {
        let points: [SIMD3<Float>] = [[0,0,0], [4,0,2], [0,4,4]]
        for order: [UInt32] in [[0,1,2],[1,2,0],[2,0,1],[0,2,1],[2,1,0],[1,0,2]] {
            let mesh = try Mesh(positions: points, indices: order)
            let slicer = try MeshSlicer(objects: [SceneObject(name: "face", mesh: mesh)])
            XCTAssertTrue(slicer.segments(at: 0).isEmpty)
            XCTAssertTrue(slicer.segments(at: 4).isEmpty)
            for z in [1.0, 2.0, 3.0] {
                let cut = slicer.segments(at: z)
                XCTAssertEqual(cut.count, 1)
                let segment = try XCTUnwrap(cut.first)
                let edge = z <= 2 ? SIMD2(2*z,0) : SIMD2(8-2*z,2*z-4)
                XCTAssertEqual(Set([segment.p, segment.q]), Set([edge, SIMD2(0,z)]))
            }
        }
    }

    func testTallThinFacesKeepEveryLayerWithBoundedIndex() throws {
        let mesh = Mesh.calibrationBlock()
        let stack = try Mesh(positions: mesh.positions, indices: Array(repeating: mesh.indices, count: 6000).flatMap { $0 })
        let slicer = try MeshSlicer(objects: [SceneObject(name: "tall", mesh: stack)])
        XCTAssertLessThan(slicer.indexBytes, 24 * 1024 * 1024)
        // At the base, the diagonal on each side contributes only a point.
        XCTAssertEqual(slicer.segments(at: 0).count, 4 * 6000)
        for z in [0.01, 19.0, 39.99] { XCTAssertEqual(slicer.segments(at: z).count, 8 * 6000) }
        XCTAssertTrue(slicer.segments(at: 40).isEmpty)
    }

    func testDenseSlicePreservesHeightOrderAndSourceTies() throws {
        // Each vertical triangle crosses the plane at its own X. Include
        // repeated, adjacent and slightly negative heights near the plate.
        let heights: [Float] = [0.25, 0, 0.5, -0.0002, Float(0.25).nextUp, -0.0, Float(0.25).nextDown]
        var points = [SIMD3<Float>]()
        let count = 100_003
        for i in 0..<count {
            let x = Float(i), z = heights[i % heights.count]
            points += [[x,0,z], [x,1,2], [x,2,z]]
        }
        let mesh = try Mesh(positions: points, indices: points.indices.map { UInt32($0) })
        let slicer = try MeshSlicer(objects: [SceneObject(name: "Dense", mesh: mesh)])
        let expected = (0..<count).sorted { i, j in
            let a = heights[i % heights.count], b = heights[j % heights.count]
            return a == b ? i < j : a < b
        }
        let segments = slicer.segments(at: 1)
        XCTAssertEqual(segments.count, expected.count)
        XCTAssertTrue(zip(segments, expected).allSatisfy { $0.p.x == Double($1) })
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

    func testOffCentreRasterShowsTheRightPartOfThePlate() throws {
        // The block spans x -15...15 and y -10...10. A 20 mm wide raster centred on x 10 sees x 0...20.
        let slicer = try MeshSlicer(objects: [SceneObject(name: "block", mesh: .calibrationBlock())])
        let shifted = PlateRaster(width: 200, height: 300, pitchX: 0.1, pitchY: 0.1, centerX: 10, centerY: 0)
        let layer = slicer.layer(10, thickness: 0.05, raster: shifted)
        let b = try XCTUnwrap(layer.bounds)
        XCTAssertEqual(b.x0, 0, accuracy: 1e-9, "Clipped at this view's left edge")
        XCTAssertEqual(b.x1, 15, accuracy: 1e-9)
        XCTAssertEqual(b.y0, -10, accuracy: 1e-9); XCTAssertEqual(b.y1, 10, accuracy: 1e-9)
        XCTAssertEqual(layer.litPixels, 150 * 200)
        let smooth = slicer.layer(10, thickness: 0.05, raster: shifted, antialias: true)
        XCTAssertEqual(smooth.litPixels, 150 * 200, "Antialiased rows and columns use the same centre")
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
        let template = try PrinterProfile(template: PP1File(archive: ZipArchive(data: PP1WriterTests.template())))
        var floating = SceneObject(name: "float", mesh: .calibrationBlock()); floating.transform.position.z = 2
        XCTAssertThrowsError(try PlateExport.export([floating], printer: template))
        var outside = SceneObject(name: "far", mesh: .calibrationBlock()); outside.transform.position.x = 500
        XCTAssertThrowsError(try PlateExport.export([outside], printer: template))
        // A resting part exports and reads back with one layer per 0.5 mm of the 40 mm block.
        let file = try PP1File(archive: ZipArchive(data: PlateExport.export([SceneObject(name: "ok", mesh: .calibrationBlock())], printer: template)))
        XCTAssertEqual(file.layers.count, 80)
        XCTAssertEqual(try file.layer(40).litPixels, 30 * 20) // 1 mm pixels in the test template.
    }
}

final class AntialiasTests: XCTestCase {
    private let raster = PlateRaster(width: 400, height: 300, pitchX: 0.1, pitchY: 0.1)

    func testPixelAlignedEdgesMatchHardEdges() throws {
        let slicer = try MeshSlicer(objects: [SceneObject(name: "block", mesh: .calibrationBlock())])
        let hard = slicer.layer(5, thickness: 0.05, raster: raster), soft = slicer.layer(5, thickness: 0.05, raster: raster, antialias: true)
        XCTAssertEqual(try PW0.decode(soft.image, width: 400, height: 300).pixels, try PW0.decode(hard.image, width: 400, height: 300).pixels)
        XCTAssertEqual(soft.litPixels, hard.litPixels)
    }

    func testPartialPixelsGetProportionalGreyAndAreaIsPreserved() throws {
        var shifted = SceneObject(name: "block", mesh: .calibrationBlock())
        shifted.transform.position = SIMD3(0.04, 0.025, 0) // 0.4 pixel in X (clear of rounding ties), a quarter in Y.
        let layer = try MeshSlicer(objects: [shifted]).layer(5, thickness: 0.05, raster: raster, antialias: true)
        let pixels = try PW0.decode(layer.image, width: 400, height: 300).pixels
        let midRow = 150 * 400
        XCTAssertEqual(pixels[midRow + 50], 153)  // Left edge column 60% covered → level 9 × 17.
        XCTAssertEqual(pixels[midRow + 350], 102) // Right edge column 40% covered → level 6 × 17.
        XCTAssertEqual(pixels[midRow + 200], 255)
        // Rotated block: summed grey coverage matches the exact 600 mm² cross-section within 0.2%.
        var rotated = SceneObject(name: "rot", mesh: .calibrationBlock()); rotated.transform.rotation.z = 17
        let r = try MeshSlicer(objects: [rotated]).layer(5, thickness: 0.05, raster: raster, antialias: true)
        let covered = try PW0.decode(r.image, width: 400, height: 300).pixels.reduce(0.0) { $0 + Double($1) / 255 } * 0.01
        XCTAssertEqual(covered, 600, accuracy: 1.2)
    }
}

import XCTest
@testable import ResinroomCore

final class MotionPreviewTests: XCTestCase {
    func testDenseGridUsesSourceVerticesAndKeepsBothThinSides() throws {
        var points: [SIMD3<Float>] = [], faces: [UInt32] = []
        let side = 80
        for z: Float in [0, 0.001] {
            for y in 0..<side {
                for x in 0..<side {
                    let i = UInt32(points.count), n = UInt32(side)
                    points.append([Float(x), Float(y), z])
                    if x+1 < side && y+1 < side {
                        faces += [i, i+1, i+n, i+1, i+n+1, i+n]
                    }
                }
            }
        }
        let mesh = try Mesh(positions: points, indices: faces)
        let indices = try XCTUnwrap(MotionPreview.clusteredIndices(for: mesh, resolution: 16))
        XCTAssertLessThan(indices.count, faces.count / 4)
        XCTAssertEqual(indices, try MotionPreview.clusteredIndices(for: mesh, resolution: 16))
        XCTAssertEqual(indices.count % 3, 0)
        XCTAssertEqual(Set(indices.map { points[Int($0)].z }), [0, 0.001])
        for i in stride(from: 0, to: indices.count, by: 3) {
            XCTAssertEqual(Set(indices[i...i+2]).count, 3)
        }
        XCTAssertEqual(mesh.indices, faces)
        XCTAssertEqual(mesh.positions, points)
    }

    func testNoExtraBufferForSmallOrUnreducedGeometry() throws {
        let mesh = Mesh.calibrationBlock()
        XCTAssertNil(try MotionPreview.indices(for: mesh))
        XCTAssertNil(try MotionPreview.clusteredIndices(for: mesh, resolution: 64))
    }
}

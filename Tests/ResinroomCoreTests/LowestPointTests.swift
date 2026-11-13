import XCTest
import simd
@testable import ResinroomCore

final class LowestPointTests: XCTestCase {
    /// The clustered search gives exactly the lowest vertex, for any turn and size, on a mesh big enough to cluster.
    func testMatchesEveryVertex() throws {
        let n = 200
        var points: [SIMD3<Float>] = [], indices: [UInt32] = []
        for y in 0..<n { for x in 0..<n { points.append(SIMD3(Float(x) * 0.1, Float(y) * 0.1, sin(Float(x) * 0.3) * cos(Float(y) * 0.2) * 3)) } }
        for y in 0..<(n - 1) { for x in 0..<(n - 1) {
            let a = UInt32(y * n + x); indices += [a, a + 1, a + UInt32(n), a + 1, a + UInt32(n) + 1, a + UInt32(n)]
        } }
        let mesh = try Mesh(positions: points, indices: indices)
        var object = SceneObject(name: "Wavy", mesh: mesh); object.centerOnPlate()
        for i in 0..<60 {
            object.transform.rotation = SIMD3(Float(i) * 9, Float(i) * 4, Float(i) * 7); object.transform.scale = 0.5 + Float(i) * 0.05
            let m = object.transform.matrix
            XCTAssertEqual(BuildPlate.lowestPoint(object), mesh.positions.map { (m * SIMD4($0, 1)).z }.min()!)
        }
    }
}

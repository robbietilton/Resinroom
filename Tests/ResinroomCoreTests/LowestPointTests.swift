import XCTest
import simd
@testable import ResinroomCore

/// The fast searches (LowestPointIndex, MeshRayIndex) give exactly what checking every vertex or triangle gives.
final class LowestPointTests: XCTestCase {
    private func wavy() throws -> SceneObject {
        let n = 200
        var points: [SIMD3<Float>] = [], indices: [UInt32] = []
        for y in 0..<n { for x in 0..<n { points.append(SIMD3(Float(x) * 0.1, Float(y) * 0.1, sin(Float(x) * 0.3) * cos(Float(y) * 0.2) * 3)) } }
        for y in 0..<(n - 1) { for x in 0..<(n - 1) {
            let a = UInt32(y * n + x); indices += [a, a + 1, a + UInt32(n), a + 1, a + UInt32(n) + 1, a + UInt32(n)]
        } }
        var object = SceneObject(name: "Wavy", mesh: try Mesh(positions: points, indices: indices)); object.centerOnPlate()
        return object
    }
    func testWorldBoundsMatchEveryVertex() throws {
        var object = try wavy()
        for i in 0..<40 {
            object.transform.rotation = SIMD3(Float(i) * 11, Float(i) * 5, Float(i) * 3); object.transform.scale = 0.4 + Float(i) * 0.07
            object.transform.position = SIMD3(Float(i), -Float(i) * 0.5, Float(i) * 0.2)
            let m = object.transform.matrix
            let world = object.mesh.positions.map { m * SIMD4($0, 1) }
            let low = world.reduce(SIMD4<Float>(repeating: .infinity)) { simd_min($0, $1) }, high = world.reduce(SIMD4<Float>(repeating: -.infinity)) { simd_max($0, $1) }
            XCTAssertEqual(object.worldBounds.minimum, SIMD3(low.x, low.y, low.z))
            XCTAssertEqual(object.worldBounds.maximum, SIMD3(high.x, high.y, high.z))
        }
    }
    func testRayHitsMatchEveryTriangle() throws {
        var object = try wavy()
        object.transform.rotation = SIMD3(20, -15, 33)
        let m = object.transform.matrix, inverse = m.inverse, mesh = object.mesh
        func everyTriangle(_ origin: SIMD3<Float>, _ direction: SIMD3<Float>) -> Float? {
            let o4 = inverse * SIMD4(origin, 1), d4 = inverse * SIMD4(direction, 0)
            let o = SIMD3(o4.x, o4.y, o4.z), d = SIMD3(d4.x, d4.y, d4.z)
            var best: Float?
            for i in stride(from: 0, to: mesh.indices.count, by: 3) {
                let a = mesh.positions[Int(mesh.indices[i])], b = mesh.positions[Int(mesh.indices[i+1])], c = mesh.positions[Int(mesh.indices[i+2])]
                let e1 = b-a, e2 = c-a, h = simd_cross(d, e2), det = simd_dot(e1, h)
                if abs(det) < 1e-10 { continue }
                let f = 1/det, s = o-a, u = f*simd_dot(s, h)
                if u < 0 || u > 1 { continue }
                let q = simd_cross(s, e1), v = f*simd_dot(d, q)
                if v < 0 || u+v > 1 { continue }
                let t = f*simd_dot(e2, q)
                if t > 0, t < (best ?? .infinity) { best = t }
            }
            return best
        }
        let centre = object.worldBounds.center
        var hits = 0
        for i in 0..<300 {
            let a = Float(i) * 0.37, b = Float(i) * 0.11
            let origin = centre + SIMD3(cos(a) * 30, sin(a) * 30, 25 + sin(b) * 10)
            let target = centre + SIMD3(sin(b) * 8, cos(a * 1.3) * 5, 0)
            let direction = simd_normalize(target - origin)
            let fast = try SupportEditing.surface(objects: [object], origin: origin, direction: direction)?.distance
            XCTAssertEqual(fast, everyTriangle(origin, direction), "ray \(i)")
            if fast != nil { hits += 1 }
        }
        XCTAssertGreaterThan(hits, 100, "Most rays hit, so the comparison means something")
    }
    func testUnrotatedSizeIgnoresTurnsButFollowsScale() throws {
        var object = SceneObject(name: "Block", mesh: .calibrationBlock()); object.centerOnPlate()
        let size = object.unrotatedSize
        object.transform.rotation = SIMD3(30, 45, 60)
        XCTAssertEqual(object.unrotatedSize, size)
        XCTAssertNotEqual(object.worldBounds.size, size, "The fit on the plate does turn with it")
        object.transform.scale = 2
        XCTAssertEqual(simd_distance(object.unrotatedSize, size * 2), 0, accuracy: 1e-3)
    }
    /// The clustered search gives exactly the lowest vertex, for any turn and size, on a mesh big enough to cluster.
    func testMatchesEveryVertex() throws {
        var object = try wavy(); let mesh = object.mesh
        for i in 0..<60 {
            object.transform.rotation = SIMD3(Float(i) * 9, Float(i) * 4, Float(i) * 7); object.transform.scale = 0.5 + Float(i) * 0.05
            let m = object.transform.matrix
            XCTAssertEqual(BuildPlate.lowestPoint(object), mesh.positions.map { (m * SIMD4($0, 1)).z }.min()!)
        }
    }
    /// Turning about the parts' own centre leaves that centre where it was, however often it's done.
    func testPivotStaysPutWhenTurnedAboutIt() throws {
        var long = SceneObject(name: "Long", mesh: try Mesh(positions: [SIMD3(0,0,0),SIMD3(40,0,0),SIMD3(0,6,0),SIMD3(0,0,3)], indices: [0,1,2, 0,1,3, 0,2,3, 1,2,3]))
        long.transform.position = SIMD3(10, -4, 2)
        var other = long; other.id = UUID(); other.transform.position = SIMD3(-20, 15, 2)
        let pivot = try XCTUnwrap(SceneObject.pivot(of: [long, other]))
        for step in 1...6 {
            let turn = simd_quatf(angle: Float(step) * 0.4, axis: simd_normalize(SIMD3(0.3, 0.2, 1)))
            var a = long, b = other
            a.transform = long.transform.rotated(by: turn, about: pivot); b.transform = other.transform.rotated(by: turn, about: pivot)
            let now = try XCTUnwrap(SceneObject.pivot(of: [a, b]))
            XCTAssertLessThan(simd_distance(now, pivot), 0.001)
        }
    }
}

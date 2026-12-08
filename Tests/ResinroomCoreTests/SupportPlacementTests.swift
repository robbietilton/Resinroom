import XCTest
import simd
@testable import ResinroomCore

final class SupportPlacementTests: XCTestCase {
    private func plan() throws -> SLASupports.Plan {
        var object = SceneObject(name: "Part", mesh: .calibrationBlock())
        object.centerOnPlate(); object.transform.position.z += 6
        return try XCTUnwrap(SLASupports.plan([object], settings: .init(preset: .medium), thickness: 0.05))
    }
    /// Every expected disc has one at the same place and size (order can differ where positions tie).
    private func assertSame(_ got: [MeshSlicer.Disc], _ expected: [MeshSlicer.Disc], accuracy: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(got.count, expected.count, file: file, line: line)
        for e in expected {
            let nearest = got.filter { $0.cuts == e.cuts }.map { simd_distance(SIMD3($0.x, $0.y, $0.r), SIMD3(e.x, e.y, e.r)) }.min() ?? .infinity
            XCTAssertEqual(nearest, 0, accuracy: accuracy, file: file, line: line)
        }
    }
    func testSlidSupportsSliceTheSameShifted() throws {
        let plan = try plan()
        let moved = plan.placed(by: SupportPlacement(translation: SIMD3(12, -7, 0)))
        for z in [0.4, 3.0, plan.lift - 0.5] {
            assertSame(moved.discs(at: z), plan.discs(at: z).map { MeshSlicer.Disc(x: $0.x + 12, y: $0.y - 7, r: $0.r, cuts: $0.cuts) }, accuracy: 1e-6)
        }
    }
    func testTurnedSupportsSliceTheSameTurned() throws {
        let plan = try plan()
        let pivot = SIMD3<Float>(5, 3, 0)
        let moved = plan.placed(by: SupportPlacement(angle: .pi / 2, pivot: pivot))
        for z in [0.4, 3.0] {
            // A quarter turn: (x, y) about the pivot goes to (-y, x).
            assertSame(moved.discs(at: z), plan.discs(at: z).map { d in MeshSlicer.Disc(x: -(d.y - 3) + 5, y: (d.x - 5) + 3, r: d.r, cuts: d.cuts) }, accuracy: 1e-5)
        }
        XCTAssertEqual(moved.pillars.count, plan.pillars.count)
    }
}

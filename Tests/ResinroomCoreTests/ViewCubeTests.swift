import XCTest
@testable import ResinroomCore

final class ViewCubeTests: XCTestCase {
    func testAllSixSnapsExposeAndHitTheExpectedFace() throws {
        for face in ViewCube.Face.allCases {
            let views = ViewCube.project(yaw: face.angles.x, pitch: face.angles.y)
            XCTAssertEqual(views.count, 1, "\(face)")
            let view = try XCTUnwrap(views.first)
            XCTAssertEqual(view.face, face)
            XCTAssertTrue(view.contains(.zero))
            XCTAssertFalse(view.contains(SIMD2(3,3)))
            XCTAssertTrue(view.points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        }
    }
    func testObliqueViewProjectsVisibleFacesAndHitsTheirCenters() {
        let views = ViewCube.project(yaw: 0.65, pitch: 0.65)
        XCTAssertEqual(Set(views.map(\.face)), Set([.front,.right,.top]))
        for view in views {
            XCTAssertTrue(view.contains(view.points.reduce(.zero,+)/4))
            XCTAssertEqual(view.points.count, 4)
        }
    }
    func testOrbitProjectionWorksAroundFullAzimuthAndBothPoles() {
        for yaw in stride(from: Float(-6), through: 6, by: 0.4) {
            for pitch: Float in [-1.569,-0.6,0,0.6,1.569] {
                let views = ViewCube.project(yaw: yaw, pitch: pitch)
                XCTAssertTrue((1...3).contains(views.count))
                XCTAssertTrue(views.contains { $0.contains(.zero) })
                XCTAssertTrue(views.allSatisfy { $0.depth > 0 })
            }
        }
    }
}

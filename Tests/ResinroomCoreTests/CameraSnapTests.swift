import XCTest
import simd
@testable import ResinroomCore
final class CameraSnapTests:XCTestCase {
    func testFrontRelativeDirections() {
        XCTAssertEqual(ViewCube.snapFace(yaw:0,pitch:0,drag:[20,0]),.left)
        XCTAssertEqual(ViewCube.snapFace(yaw:0,pitch:0,drag:[-20,0]),.right)
        XCTAssertEqual(ViewCube.snapFace(yaw:0,pitch:0,drag:[0,20]),.top)
        XCTAssertEqual(ViewCube.snapFace(yaw:0,pitch:0,drag:[0,-20]),.bottom)
    }
    func testDirectionsFollowCurrentCameraRatherThanFixedWorldMapping() {
        XCTAssertEqual(ViewCube.snapFace(yaw:.pi/2,pitch:0,drag:[20,0]),.front)
        XCTAssertEqual(ViewCube.snapFace(yaw:.pi,pitch:0,drag:[20,0]),.right)
        XCTAssertEqual(ViewCube.snapFace(yaw:0,pitch:.pi/2-0.001,drag:[0,20]),.back)
        XCTAssertNil(ViewCube.snapFace(yaw:0,pitch:0,drag:[2,1]))
        XCTAssertNil(ViewCube.snapFace(yaw:0,pitch:0,drag:[.nan,0]))
    }
}

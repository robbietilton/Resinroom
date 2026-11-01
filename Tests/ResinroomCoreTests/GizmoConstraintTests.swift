import XCTest
import simd
@testable import ResinroomCore

final class GizmoConstraintTests: XCTestCase {
    func testWorldAxisScaleIncludesRotationDeformationAndUniformScale() {
        var t = Transform(); t.rotation = [23,41,-17]; t.scale = 2
        XCTAssertLessThan(simd_distance(t.worldAxisScale,SIMD3(repeating:2)),0.0001)
        t = t.scaled(by:SIMD3(1.5,0.75,2),about:[4,5,6])
        XCTAssertLessThan(simd_distance(t.worldAxisScale,SIMD3(3,1.5,4)),0.0001)
        let before = t.worldAxisScale
        let adjusted = t.scaled(by:SIMD3(1,2.5/before.y,1),about:[4,5,6])
        XCTAssertLessThan(simd_distance(adjusted.worldAxisScale,SIMD3(3,2.5,4)),0.0001)
        XCTAssertTrue(adjusted.isValid)
    }

    func testAxisAndPlaneMovementPreserveExcludedCoordinates() {
        let pivot = SIMD3<Float>(5,7,9)
        let axis = GizmoConstraint.x.point(origin: [15,10,30],direction: [0,0,-1],pivot: pivot,viewNormal: [0,0,1])!
        XCTAssertEqual(axis,[15,7,9])
        let plane = GizmoConstraint.xy.point(origin: [15,10,30],direction: simd_normalize(SIMD3(1,2,-3)),pivot: pivot,viewNormal: [0,0,1])!
        XCTAssertEqual(plane.z,pivot.z,accuracy: 1e-5)
        XCTAssertEqual(GizmoConstraint.xy.mask,[1,1,0])
        XCTAssertEqual(GizmoConstraint.yz.mask,[0,1,1])
        XCTAssertEqual(GizmoConstraint.zx.mask,[1,0,1])
    }
    func testEdgeOnAndEndOnConstraintsDoNotJump() {
        XCTAssertNil(GizmoConstraint.x.point(origin: [0,0,10],direction: [1,0,0],pivot: .zero,viewNormal: [0,0,1]))
        XCTAssertNil(GizmoConstraint.xy.point(origin: [0,0,10],direction: [1,0,0],pivot: .zero,viewNormal: [0,0,1]))
    }
    func testSignedRotationInAxisPlaneAcrossAngleWrap() {
        let a = Float(179)*Float.pi/180, b = Float(-179)*Float.pi/180
        let delta = GizmoConstraint.signedAngle(from: [cos(a),sin(a),0],to: [cos(b),sin(b),0],normal: [0,0,1])
        XCTAssertEqual(delta,2*Float.pi/180,accuracy: 1e-5)
        XCTAssertEqual(GizmoConstraint.signedAngle(from: [0,1,0],to: [0,0,1],normal: [1,0,0]),Float.pi/2,accuracy: 1e-5)
    }
    func testWorldAxisScaleOfRotatedPartIsExactAndSurvivesRoundTrip() throws {
        var t = Transform(); t.rotation = [25,40,70]; t.position = [12,5,9]; t.scale = 1.4
        let pivot = SIMD3<Float>(2,4,6), factors = SIMD3<Float>(2,1,0.5)
        let changed = t.scaled(by: factors,about: pivot)
        XCTAssertTrue(changed.isValid)
        let decoded = try JSONDecoder().decode(Transform.self,from: JSONEncoder().encode(changed))
        XCTAssertEqual(changed,decoded)
        for p: SIMD3<Float> in [[0,0,0],[1,2,3],[-4,7,11]] {
            let original = t.matrix*SIMD4(p,1)
            let expected = pivot+(SIMD3(original.x,original.y,original.z)-pivot)*factors
            let actual = decoded.matrix*SIMD4(p,1)
            XCTAssertLessThan(simd_distance(SIMD3(actual.x,actual.y,actual.z),expected),1e-4)
        }
        let restored = changed.scaled(by: SIMD3(repeating: 1)/factors,about: pivot)
        for i in 0..<4 { XCTAssertLessThan(simd_length(restored.matrix[i]-t.matrix[i]),1e-4) }
    }
    func testLegacyTransformDecodingAndSubsequentRotationUniformScale() throws {
        let old = try JSONDecoder().decode(Transform.self,from: Data("{\"position\":[0,0,0],\"rotation\":[0,0,0],\"scale\":1}".utf8))
        XCTAssertEqual(old,Transform())
        let stretched = old.scaled(by: SIMD3<Float>(2,1,3),about: .zero)
        let q = simd_quatf(angle: .pi/2,axis: SIMD3<Float>(0,0,1))
        let result = stretched.rotated(by: q,about: .zero).scaled(by: 2,about: .zero)
        let actual = result.matrix*SIMD4<Float>(1,2,3,1)
        XCTAssertLessThan(simd_distance(SIMD3(actual.x,actual.y,actual.z),q.act(SIMD3(2,2,9))*2),1e-4)
        XCTAssertFalse(old.scaled(by: SIMD3<Float>(0,1,1),about: .zero).isValid)
        XCTAssertFalse(old.scaled(by: SIMD3<Float>(-1,1,1),about: .zero).isValid)
    }
}

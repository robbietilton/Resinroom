import XCTest
import simd
@testable import ResinroomCore

final class KeyboardTransformTests: XCTestCase {
    private func input(_ operation: KeyboardTransform.Operation,start: SIMD2<Float> = [100,0],right: SIMD3<Float> = [1,0,0],up: SIMD3<Float> = [0,1,0]) -> KeyboardTransform {
        KeyboardTransform(operation: operation,pivot: .zero,right: right,up: up,worldPerPoint: 1,start: start,center: .zero)
    }
    private func apply(_ input: KeyboardTransform,to transform: Transform = Transform(),snap: Bool = false) -> Transform? {
        let id = UUID(); return input.applying(to: [id:transform],snapping: snap)?[id]
    }
    func testReadoutMatchesSnappedGeometryAndPreservesFullTurns() throws {
        var move = input(.move,start:.zero)
        move.movePointer(to:[12.4,-3.8],precision:false)
        guard case .move(let delta) = move.value(snapping:true) else { return XCTFail("Missing move readout") }
        XCTAssertEqual(delta,[12,-4,0])
        XCTAssertEqual(try XCTUnwrap(apply(move,snap:true)).position,delta)
        var rotate = input(.rotate)
        rotate.lock(axis:2,excluding:false); rotate.numericText = "450"
        guard case .rotate(let radians) = rotate.value(snapping:false) else { return XCTFail("Missing angle readout") }
        XCTAssertEqual(radians*180 / .pi,450,accuracy:0.001)
        var scale = input(.scale); scale.numericText = "1.234"
        guard case .scale(let factor) = scale.value(snapping:true) else { return XCTFail("Missing scale readout") }
        XCTAssertEqual(factor,1.25,accuracy:0.0001)
        XCTAssertEqual(try XCTUnwrap(apply(scale,snap:true)).scale,factor,accuracy:0.0001)
        scale.numericText = "-"
        XCTAssertNil(scale.value(snapping:false))
    }
    func testFreeMoveAndGroupOffsets() throws {
        var input = input(.move,start: .zero)
        input.movePointer(to: [10,5],precision: false)
        var a = Transform(), b = Transform(); a.position = [2,3,4]; b.position = [20,-4,9]
        let aid = UUID(), bid = UUID(), result = try XCTUnwrap(input.applying(to: [aid:a,bid:b],snapping: false))
        XCTAssertEqual(result[aid]!.position,[12,8,4])
        XCTAssertEqual(result[bid]!.position-result[aid]!.position,b.position-a.position)
    }
    func testAxisAndPlaneLocksIncludingTiltedView() throws {
        var input = input(.move,start: .zero)
        input.movePointer(to: [10,5],precision: false); input.lock(axis: 0,excluding: false)
        XCTAssertEqual(try XCTUnwrap(apply(input)).position,[10,0,0])
        input.lock(axis: 2,excluding: true)
        XCTAssertEqual(try XCTUnwrap(apply(input)).position,[10,5,0])
        let c: Float = 1/sqrt(2)
        var tilted = self.input(.move,start: .zero,up: [0,c,c])
        tilted.lock(axis: 2,excluding: true); tilted.movePointer(to: [10,5],precision: false)
        let result = try XCTUnwrap(apply(tilted)).position
        XCTAssertEqual(result.x,10,accuracy: 1e-4)
        XCTAssertEqual(result.y,5/c,accuracy: 1e-4); XCTAssertEqual(result.z,0,accuracy: 1e-4)
    }
    func testPrecisionIsIncrementalAndSnappingIsIndependent() throws {
        var input = input(.move,start: .zero)
        input.movePointer(to: [10,0],precision: false)
        input.movePointer(to: [17,0],precision: true)
        XCTAssertEqual(try XCTUnwrap(apply(input)).position.x,10.7,accuracy: 1e-5)
        XCTAssertEqual(try XCTUnwrap(apply(input,snap: true)).position.x,11,accuracy: 1e-5)
        input.movePointer(to: [27,0],precision: false)
        XCTAssertEqual(try XCTUnwrap(apply(input)).position.x,20.7,accuracy: 1e-5)
    }
    func testTypedNegativeAxisMoveAndInvalidEntries() throws {
        var input = input(.move); input.lock(axis: 0,excluding: false); input.numericText = "-10.25"
        XCTAssertEqual(try XCTUnwrap(apply(input)).position,[-10.25,0,0])
        for text in ["-",".","nan","inf","1e99"] { input.numericText = text; XCTAssertNil(apply(input)) }
    }
    func testNumericRotationAboutGroupPivotAndPointerAngleWrapping() throws {
        var input = input(.rotate); input.lock(axis: 0,excluding: false); input.numericText = "90"
        var original = Transform(); original.position = [0,10,0]
        XCTAssertLessThan(simd_distance(try XCTUnwrap(apply(input,to: original)).position,[0,0,10]),1e-4)
        var pointer = self.input(.rotate); original.position = [10,0,0]
        for point: SIMD2<Float> in [[0,100],[-100,0],[0,-100]] { pointer.movePointer(to: point,precision: false) }
        XCTAssertLessThan(simd_distance(try XCTUnwrap(apply(pointer,to: original)).position,[0,-10,0]),1e-4)
        pointer.movePointer(to: [100,0],precision: false)
        XCTAssertLessThan(simd_distance(try XCTUnwrap(apply(pointer,to: original)).position,[10,0,0]),1e-4)
    }
    func testUniformAxisAndPlaneScalePreserveExcludedDimensions() throws {
        var input = input(.scale); input.movePointer(to: [150,0],precision: false)
        XCTAssertEqual(try XCTUnwrap(apply(input)).scale,1.5,accuracy: 1e-5)
        input.numericText = "2"; input.lock(axis: 0,excluding: false)
        let axis = try XCTUnwrap(apply(input)).matrix*SIMD4<Float>(1,2,3,1)
        XCTAssertLessThan(simd_distance(axis,[2,2,3,1]),1e-4)
        input.lock(axis: 0,excluding: true)
        let plane = try XCTUnwrap(apply(input)).matrix*SIMD4<Float>(1,2,3,1)
        XCTAssertLessThan(simd_distance(plane,[1,4,6,1]),1e-4)
        for text in ["0","-1","100000"] { input.numericText = text; XCTAssertNil(apply(input)) }
    }
    func testCenteredScaleAndEndOnAxisStayFinite() throws {
        var scale = input(.scale,start: .zero); scale.movePointer(to: [-20,0],precision: false)
        XCTAssertLessThan(try XCTUnwrap(apply(scale)).scale,1)
        var move = input(.move,start: .zero); move.lock(axis: 2,excluding: false)
        move.movePointer(to: [10,20],precision: false)
        XCTAssertEqual(try XCTUnwrap(apply(move)).position,[0,0,10])
    }

    func testRotationStartLiesInTheTurnsPlaneAndPointsAtTheStart() throws {
        // A tilted view: looking down at the plate from the front.
        let up = simd_normalize(SIMD3<Float>(0, 1, 1)), right = SIMD3<Float>(1, 0, 0)
        var turn = input(.rotate, start: [30, 40], right: right, up: up)
        turn.lock(axis: 2, excluding: false)
        let start = try XCTUnwrap(turn.rotationStart)
        XCTAssertEqual(simd_dot(start, [0, 0, 1]), 0, accuracy: 1e-4)
        // Seen along the view, it still lands where the pointer started.
        XCTAssertEqual(simd_dot(start, right), 30, accuracy: 1e-3)
        XCTAssertEqual(simd_dot(start, up), 40, accuracy: 1e-3)
        // Seen edge-on (Z turn from the front), there's no wedge to draw.
        var edgeOn = input(.rotate, right: [1, 0, 0], up: [0, 0, 1]); edgeOn.lock(axis: 2, excluding: false)
        XCTAssertNil(edgeOn.rotationStart)
    }

    func testLockedTurnFollowsThePointerOnTheAxisPlane() throws {
        // Seen from above at a tilt, like the home view: a Z turn's plane is foreshortened on screen.
        let up = simd_normalize(SIMD3<Float>(0, 1, 1)), right = SIMD3<Float>(1, 0, 0)
        var turn = input(.rotate, start: [60, 0], right: right, up: up)
        turn.lock(axis: 2, excluding: false)
        let start = try XCTUnwrap(turn.rotationStart)
        for pointer: SIMD2<Float> in [[50, 30], [0, 40], [-50, 20], [-40, -30]] {
            turn.movePointer(to: pointer, precision: false)
            guard case .rotate(let radians) = turn.value(snapping: false) else { return XCTFail("Missing angle") }
            // The wedge's far edge, seen on screen, points straight at the pointer.
            let edge = simd_quatf(angle: radians, axis: [0, 0, 1]).act(start)
            let onScreen = simd_normalize(SIMD2(simd_dot(edge, right), simd_dot(edge, up)))
            XCTAssertEqual(simd_dot(onScreen, simd_normalize(pointer)), 1, accuracy: 1e-4)
        }
        // Round once more to where it began: a whole turn, not back to zero.
        turn.movePointer(to: [60, -1], precision: false); turn.movePointer(to: [60, 0], precision: false)
        guard case .rotate(let full) = turn.value(snapping: false) else { return XCTFail("Missing angle") }
        XCTAssertEqual(abs(full), 2 * .pi, accuracy: 1e-3)
    }
}

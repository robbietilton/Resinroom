import XCTest
import simd
@testable import ResinroomCore

final class GeometryTests: XCTestCase {
    private let triangle = """
    solid triangle
      facet normal 0 0 1
        outer loop
          vertex 0 0 0
          vertex 1 0 0
          vertex 0 1 0
        endloop
      endfacet
    endsolid triangle
    """
    func testASCIISTLUnits() throws {
        let mesh = try MeshImporter.load(data: Data(triangle.utf8),fileExtension: "STL",unit: .inches)
        XCTAssertEqual(mesh.triangleCount,1)
        XCTAssertEqual(mesh.bounds.size.x,25.4,accuracy: 0.0001)
        XCTAssertEqual(mesh.bounds.size.y,25.4,accuracy: 0.0001)
    }
    func testBinarySTLWithSolidHeader() throws {
        var data = Data(repeating: 0,count: 80)
        data.replaceSubrange(0..<5,with: Data("solid".utf8))
        var count: UInt32 = 1
        withUnsafeBytes(of: &count) { data.append(contentsOf: $0) }
        for value: Float in [0,0,1, 0,0,0, 2,0,0, 0,3,0] {
            var bits = value.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: [0,0])
        let mesh = try MeshImporter.load(data: data,fileExtension: "stl")
        XCTAssertEqual(mesh.bounds.size,SIMD3(2,3,0))
        XCTAssertThrowsError(try MeshImporter.load(data: data.dropLast(),fileExtension: "stl"))
    }
    func testSTLSharedCornersKeepExactFacetOrderAndTinyGaps() throws {
        let a = SIMD3<Float>(0,0,0), b = SIMD3<Float>(1,0,0), c = SIMD3<Float>(0,1,0)
        let near = SIMD3<Float>(Float(1).nextUp,0,0)
        let corners = [a,b,c, c,near,a]
        var data = Data(repeating: 0, count: 84)
        data[80] = 2
        for face in 0..<2 {
            data.append(Data(repeating: 0, count: 12))
            for p in corners[face*3..<(face+1)*3] {
                for value in [p.x, p.y, p.z] {
                    withUnsafeBytes(of: value.bitPattern.littleEndian) { data.append(contentsOf: $0) }
                }
            }
            data.append(contentsOf: [0,0])
        }
        let mesh = try MeshImporter.load(data: data, fileExtension: "stl")
        XCTAssertEqual(mesh.indices.map { mesh.positions[Int($0)] }, corners)
        XCTAssertLessThan(mesh.positions.count, corners.count)
        XCTAssertEqual(try MeshInspection.inspect(mesh).boundaryEdges, 4)
    }

    func testMalformedAndNonFiniteSTLRejected() {
        XCTAssertThrowsError(try MeshImporter.load(data: Data(triangle.replacingOccurrences(of: "endfacet",with: "").utf8),fileExtension: "stl"))
        XCTAssertThrowsError(try MeshImporter.load(data: Data(triangle.replacingOccurrences(of: "vertex 1",with: "vertex nan").utf8),fileExtension: "stl"))
    }
    func testOBJNegativeIndicesAndConcavePolygon() throws {
        let obj = """
        v 0 0 0
        v 3 0 0
        v 3 1 0
        v 1 1 0
        v 1 3 0
        v 0 3 0
        f -6 -5 -4 -3 -2 -1
        """
        let mesh = try MeshImporter.load(data: Data(obj.utf8),fileExtension: "obj")
        XCTAssertEqual(mesh.triangleCount,4)
        var area: Float = 0
        for i in stride(from: 0,to: mesh.indices.count,by: 3) {
            let p = (0..<3).map { mesh.positions[Int(mesh.indices[i+$0])] }
            area += simd_length(simd_cross(p[1]-p[0],p[2]-p[0]))/2
        }
        XCTAssertEqual(area,5,accuracy: 0.0001)
    }
    /// Bent quads (as modelling apps export them) split along their shorter diagonal instead of being refused.
    func testOBJBentQuadSplitsAlongShorterDiagonal() throws {
        let obj = "v 0 0 0\nv 2 0 0\nv 2 1 0.5\nv 0 1 0\nf 1 2 3 4"
        let mesh = try MeshImporter.load(data: Data(obj.utf8), fileExtension: "obj")
        XCTAssertEqual(mesh.triangleCount, 2)
        // 1–3 is longer than 2–4 here, so the split runs 2–4: both triangles use vertices 2 and 4 (indices 1 and 3).
        let tris = stride(from: 0, to: mesh.indices.count, by: 3).map { Set(mesh.indices[$0..<$0+3]) }
        XCTAssertTrue(tris.allSatisfy { $0.isSuperset(of: [1, 3]) })
    }
    func testOBJInvalidReferencesAndDegenerateFacesRejected() {
        for face in ["f 0 2 3","f 1 2 9","f 1 1 2"] {
            let obj = "v 0 0 0\nv 1 0 0\nv 0 1 0\n"+face
            XCTAssertThrowsError(try MeshImporter.load(data: Data(obj.utf8),fileExtension: "obj"))
        }
    }
    func testTransformAndDropUseRotatedBounds() {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.rotation.y = 90
        object.transform.scale = 2
        object.transform.position = SIMD3(80,10,15)
        object.centerOnPlate()
        XCTAssertEqual(object.worldBounds.center.x,0,accuracy: 0.001)
        XCTAssertEqual(object.worldBounds.center.y,0,accuracy: 0.001)
        XCTAssertEqual(object.worldBounds.minimum.z,0,accuracy: 0.001)
        XCTAssertEqual(object.worldBounds.size.x,80,accuracy: 0.001)
        XCTAssertTrue(BuildPlate.contains(object.worldBounds))
        object.transform.position.x = 500
        XCTAssertFalse(BuildPlate.contains(object.worldBounds))
    }
    func testProjectRoundTripPreservesGeometryAndTransforms() throws {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.rotation = SIMD3(15,30,45); object.transform.position = SIMD3(4,5,6)
        let decoded = try Project.read(Project(objects: [object]).data())
        XCTAssertEqual(decoded.objects[0].transform,object.transform)
        XCTAssertEqual(decoded.objects[0].mesh.positions,object.mesh.positions)
        XCTAssertEqual(decoded.objects[0].mesh.indices,object.mesh.indices)
        XCTAssertEqual(decoded.objects[0].id,object.id)
    }
    func testVersionOneProjectsStillOpen() throws {
        // Format 1 stored geometry as JSON number arrays.
        let id = UUID(), objectID = UUID()
        let json = #"{"formatVersion":1,"objects":[{"id":"\#(objectID)","name":"Tri","transform":{"position":[1,2,3],"rotation":[0,0,0],"scale":1},"mesh":{"id":"\#(id)","positions":[[0,0,0],[1,0,0],[0,1,0]],"indices":[0,1,2]}}]}"#
        let project = try Project.read(Data(json.utf8))
        XCTAssertEqual(project.objects[0].mesh.positions, [SIMD3(0,0,0), SIMD3(1,0,0), SIMD3(0,1,0)])
        XCTAssertEqual(project.objects[0].transform.position, SIMD3(1,2,3))
        XCTAssertEqual(try Project.read(project.data()).objects[0].mesh.indices, [0,1,2]) // Re-saved as format 2.
        XCTAssertTrue(String(decoding: try project.data(), as: UTF8.self).contains("\"formatVersion\":4"))
    }
    func testTruncatedBinaryMeshRejected() throws {
        let json = #"{"formatVersion":2,"objects":[{"id":"\#(UUID())","name":"T","transform":{"position":[0,0,0],"rotation":[0,0,0],"scale":1},"mesh":{"id":"\#(UUID())","positionData":"AAAA","indexData":""}}]}"#
        XCTAssertThrowsError(try Project.read(Data(json.utf8)))
    }
    func testFutureVersionAndDuplicateIDsRejected() throws {
        XCTAssertThrowsError(try Project.read(Data("{\"formatVersion\":999}".utf8)))
        let object = SceneObject(name: "Block",mesh: .calibrationBlock())
        XCTAssertThrowsError(try Project.read(Project(objects: [object,object]).data()))
    }
    func testInvalidScaleRejectedOnLoad() throws {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock()); object.transform.scale = -1
        XCTAssertThrowsError(try Project.read(Project(objects: [object]).data()))
    }
    func testGizmoRotationKeepsPivotAndMatchesWorldRotation() {
        var t = Transform(); t.position = SIMD3(10,-4,3); t.rotation = SIMD3(20,-35,70); t.scale = 1.5
        let pivot = SIMD3<Float>(4,2,8), local = SIMD4<Float>(3,-1,2,1)
        for axis in [SIMD3<Float>(1,0,0), SIMD3(0,1,0), SIMD3(0,0,1)] {
            let delta = simd_quatf(angle: 0.6, axis: axis)
            let rotated = t.rotated(by: delta, about: pivot)
            let expected = pivot + delta.act(SIMD3((t.matrix*local).x,(t.matrix*local).y,(t.matrix*local).z) - pivot)
            let actual = rotated.matrix*local
            XCTAssertEqual(simd_distance(SIMD3(actual.x,actual.y,actual.z),expected),0,accuracy: 0.001)
        }
        // Gimbal-lock orientation still reproduces the same matrix.
        let locked = Transform.eulerDegrees(simd_quatf(angle: .pi/2, axis: SIMD3(0,1,0)) * simd_quatf(angle: 0.3, axis: SIMD3(0,0,1)))
        var check = Transform(); check.rotation = locked
        let q = simd_float3x3(simd_quatf(angle: .pi/2, axis: SIMD3(0,1,0)) * simd_quatf(angle: 0.3, axis: SIMD3(0,0,1)))
        for c in 0..<3 { XCTAssertEqual(simd_distance(SIMD3(check.matrix[c].x,check.matrix[c].y,check.matrix[c].z),q[c]),0,accuracy: 0.001) }
    }
    func testGizmoScaleKeepsPivot() {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock()); object.transform.position = SIMD3(12,5,0)
        let before = object.worldBounds
        object.transform = object.transform.scaled(by: 2,about: before.center)
        XCTAssertEqual(simd_distance(object.worldBounds.center,before.center),0,accuracy: 0.001)
        XCTAssertEqual(object.worldBounds.size.x,before.size.x*2,accuracy: 0.001)
    }

    func testRaiseToPlateCorrectsRotatedScaledModelWithoutChangingOrientationOrXY() {
        var object = SceneObject(name: "Block", mesh: .calibrationBlock())
        object.transform.rotation = [35, 48, 12]
        object.transform.scale = 1.8
        object.transform.position = [11, -8, -3]
        let original = object.transform
        var objects = [object]
        XCTAssertGreaterThan(BuildPlate.raiseToPlate(&objects, ids: [object.id]), 0)
        XCTAssertEqual(objects[0].worldBounds.minimum.z, 0, accuracy: 0.0001)
        XCTAssertEqual(objects[0].transform.rotation, original.rotation)
        XCTAssertEqual(objects[0].transform.scale, original.scale)
        XCTAssertEqual(objects[0].transform.position.x, original.position.x)
        XCTAssertEqual(objects[0].transform.position.y, original.position.y)
    }

    func testRaiseToPlatePreservesGroupOffsetsAndUnselectedModels() {
        var a = SceneObject(name: "A", mesh: .calibrationBlock())
        a.transform.position = [-20, 0, -7]
        var b = SceneObject(name: "B", mesh: .calibrationBlock())
        b.transform.position = [20, 0, 4]
        var untouched = SceneObject(name: "Other", mesh: .calibrationBlock())
        untouched.transform.position.z = -20
        var objects = [a, b, untouched]
        XCTAssertEqual(BuildPlate.raiseToPlate(&objects, ids: [a.id, b.id]), 7)
        XCTAssertEqual(objects[0].worldBounds.minimum.z, 0)
        XCTAssertEqual(objects[1].transform.position-objects[0].transform.position, b.transform.position-a.transform.position)
        XCTAssertEqual(objects[2].transform, untouched.transform)
        let after = objects.map(\.transform)
        XCTAssertEqual(BuildPlate.raiseToPlate(&objects, ids: [a.id, b.id]), 0)
        XCTAssertEqual(objects.map(\.transform), after)
        XCTAssertEqual(BuildPlate.raiseToPlate(&objects, ids: [b.id]), 0) // Intentionally elevated model.
        XCTAssertEqual(objects.map(\.transform), after)
    }

    func testRotateAndScaleSettleRestingPartsButMovesAndLiftedPartsStay() throws {
        func lowest(_ object: SceneObject) -> Float {
            object.mesh.positions.map { (object.transform.matrix * SIMD4($0, 1)).z }.min()!
        }
        var resting = SceneObject(name: "Resting", mesh: .calibrationBlock())
        resting.transform.rotation = [45, 0, 0]
        resting.transform.position.z -= lowest(resting)
        // Turning back upright about its old origin leaves it hovering; it comes back down.
        var turned = [resting]; turned[0].transform.rotation = .zero; turned[0].transform.position.z += 9
        BuildPlate.settleOnPlate(&turned, before: [resting], ids: [resting.id])
        XCTAssertEqual(lowest(turned[0]), 0, accuracy: 0.001)
        // Scaling down too.
        var scaled = [resting]; scaled[0].transform.scale = 0.5; scaled[0].transform.position.z += 5
        BuildPlate.settleOnPlate(&scaled, before: [resting], ids: [resting.id])
        XCTAssertEqual(lowest(scaled[0]), 0, accuracy: 0.001)
        // Moving up with the Move tool is left alone.
        var moved = [resting]; moved[0].transform.position.z += 12
        BuildPlate.settleOnPlate(&moved, before: [resting], ids: [resting.id])
        XCTAssertEqual(moved[0].transform, { var t = resting.transform; t.position.z += 12; return t }())
        // A part already lifted stays lifted when turned.
        var lifted = resting; lifted.transform.position.z += 20
        var liftedTurned = [lifted]; liftedTurned[0].transform.rotation = .zero
        let expected = liftedTurned[0].transform
        BuildPlate.settleOnPlate(&liftedTurned, before: [lifted], ids: [lifted.id])
        XCTAssertEqual(liftedTurned[0].transform, expected)
    }

    func testRaiseToPlateUsesActualLowestVertexRatherThanEmptyBoundingBoxCorner() throws {
        let mesh = try Mesh(positions: [[1,1,0], [0,0,1], [0,1,1]], indices: [0,1,2])
        var object = SceneObject(name: "Triangle", mesh: mesh)
        object.transform.rotation = [45, 45, 0]
        object.transform.position.z = -0.5
        var objects = [object]
        BuildPlate.raiseToPlate(&objects, ids: [object.id])
        let matrix = objects[0].transform.matrix
        let lowest = mesh.positions.map { (matrix * SIMD4($0, 1)).z }.min()!
        XCTAssertEqual(lowest, 0, accuracy: 0.0001)
        XCTAssertEqual(objects[0].worldBounds.minimum.z, lowest, accuracy:0.0001, "Bounds must follow the real surface, not empty rotated box corners")
    }
}

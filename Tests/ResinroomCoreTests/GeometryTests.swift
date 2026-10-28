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
        XCTAssertTrue(String(decoding: try project.data(), as: UTF8.self).contains("\"formatVersion\":2"))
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
}

import XCTest
@testable import ResinroomCore

final class NativeImportTests: XCTestCase {
    private func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Imports/").appendingPathComponent(name)
    }
    func testASCIIAndBinaryFBXPreserveUnitsTransformsAndQuadTriangulation() throws {
        for name in ["quad.fbx","quad-binary.fbx"] {
            let mesh = try MeshImporter.load(url: fixture(name),unit: .millimeters)
            XCTAssertEqual(mesh.triangleCount,2)
            XCTAssertEqual(mesh.bounds.minimum,SIMD3(10,20,30))
            XCTAssertEqual(mesh.bounds.maximum,SIMD3(30,50,30))
        }
    }
    func testMirroredFBXKeepsOutwardWinding() throws {
        let source = try String(contentsOf: fixture("quad.fbx"),encoding: .utf8)
        let mirrored = source.replacingOccurrences(of: "Properties70: { P: \"Lcl Translation\"", with: "Properties70: { P: \"Lcl Scaling\", \"Lcl Scaling\", \"\", \"A\",-1,1,1\n P: \"Lcl Translation\"")
        let original = try MeshImporter.load(data: Data(source.utf8),fileExtension: "fbx")
        let mesh = try MeshImporter.load(data: Data(mirrored.utf8),fileExtension: "FBX")
        XCTAssertEqual(mesh.bounds.minimum.x,-10,accuracy: 0.001)
        XCTAssertEqual(mesh.bounds.maximum.x,10,accuracy: 0.001)
        XCTAssertEqual(mesh.normals.first?.z ?? 0,original.normals.first?.z ?? 0,accuracy: 0.001)
    }
    /// Plasticity (HOOPS Exchange) STEP: degree angle units, empty appearance lists, and the solid reached only through a
    /// shape representation relationship.
    func testPlasticitySTEPCubeImports() throws {
        let mesh = try MeshImporter.load(url: fixture("plasticity-cube.step"),unit: .millimeters)
        XCTAssertEqual(mesh.triangleCount,12)
        XCTAssertEqual(mesh.bounds.minimum.x,0,accuracy: 0.001); XCTAssertEqual(mesh.bounds.maximum.x,30,accuracy: 0.001)
        XCTAssertEqual(mesh.bounds.minimum.y,-30,accuracy: 0.001); XCTAssertEqual(mesh.bounds.maximum.y,0,accuracy: 0.001)
        XCTAssertEqual(mesh.bounds.minimum.z,0,accuracy: 0.001); XCTAssertEqual(mesh.bounds.maximum.z,30.787,accuracy: 0.001)
    }
    func testSTEPBoxUsesEmbeddedUnitsAndSTPAlias() throws {
        let data = try Data(contentsOf: fixture("cube.step"))
        let mesh = try MeshImporter.load(data: data,fileExtension: "STP")
        XCTAssertEqual(mesh.triangleCount,12)
        XCTAssertEqual(mesh.bounds.minimum,.zero)
        XCTAssertEqual(mesh.bounds.maximum,SIMD3(10,10,10))
        let metres = String(decoding: data,as: UTF8.self).replacingOccurrences(of: "SI_UNIT(.MILLI.,.METRE.)",with: "SI_UNIT($,.METRE.)")
        let large = try MeshImporter.load(data: Data(metres.utf8),fileExtension: "step")
        XCTAssertEqual(large.bounds.maximum,SIMD3(10000,10000,10000))
    }
    func testSTEPConversionBasedInches() throws {
        let source = try String(contentsOf: fixture("cube.step"),encoding: .utf8).replacingOccurrences(of: "\r\n",with: "\n")
        let inches = source.replacingOccurrences(of: "LENGTH_UNIT() NAMED_UNIT(*) SI_UNIT(.MILLI.,.METRE.)",with: "CONVERSION_BASED_UNIT('INCH',#9001) LENGTH_UNIT() NAMED_UNIT(*)")
            .replacingOccurrences(of: "ENDSEC;\nEND-ISO-10303-21;",with: "#9001=LENGTH_MEASURE_WITH_UNIT(LENGTH_MEASURE(0.0254),#9002);\n#9002=(LENGTH_UNIT() NAMED_UNIT(*) SI_UNIT($,.METRE.));\nENDSEC;\nEND-ISO-10303-21;")
        let mesh = try MeshImporter.load(data: Data(inches.utf8),fileExtension: "step")
        XCTAssertEqual(mesh.bounds.maximum.x,254,accuracy: 0.001)
    }
    func testCurvedSTEPFacesAndTorusHoleAreRetained() throws {
        let cylinder = try MeshImporter.load(url: fixture("cylinder.step"),unit: .millimeters)
        XCTAssertEqual(cylinder.bounds.maximum.z,10,accuracy: 0.001)
        XCTAssertEqual(cylinder.bounds.maximum.x,2,accuracy: 0.03)
        XCTAssertGreaterThan(cylinder.triangleCount,20)
        let torus = try MeshImporter.load(url: fixture("torus.step"),unit: .millimeters)
        XCTAssertGreaterThan(torus.triangleCount,100)
        XCTAssertTrue(torus.positions.allSatisfy { hypot($0.x,$0.y) >= 7.9 }, "The torus hole must remain open")
    }
    /// Faces meet exactly, along their shared edges and at their corners, so a STEP part comes in sealed.
    func testSTEPImportsAreSealed() throws {
        for name in ["cube.step","plasticity-cube.step","cylinder.step","torus.step","assembly.step"] {
            let mesh = try MeshImporter.load(url: fixture(name),unit: .millimeters)
            let inspection = try MeshInspection.inspect(mesh)
            XCTAssertFalse(inspection.hasEdgeIssues, "\(name): \(inspection)")
        }
    }
    func testSTEPAssemblyPlacements() throws {
        let mesh = try MeshImporter.load(url: fixture("assembly.step"),unit: .millimeters)
        XCTAssertGreaterThan(mesh.triangleCount,24)
        XCTAssertEqual(mesh.bounds.minimum.z,4,accuracy: 0.001)
        XCTAssertEqual(mesh.bounds.maximum.z,10,accuracy: 0.001)
        XCTAssertEqual(mesh.bounds.maximum.x,10,accuracy: 0.001)
    }
    func testMalformedOrUnsupportedCADDoesNotReturnPartialGeometry() throws {
        XCTAssertThrowsError(try MeshImporter.load(data: Data("not FBX".utf8),fileExtension: "fbx"))
        XCTAssertThrowsError(try MeshImporter.load(data: Data("not STEP".utf8),fileExtension: "step"))
        let cylinder = try String(contentsOf: fixture("cylinder.step"),encoding: .utf8)
        XCTAssertThrowsError(try MeshImporter.load(data: Data(cylinder.replacingOccurrences(of: "CYLINDRICAL_SURFACE",with: "UNSUPPORTED_SURFACE").utf8),fileExtension: "step"))
        XCTAssertThrowsError(try MeshImporter.load(data: Data(cylinder.replacingOccurrences(of: "SI_UNIT($,.RADIAN.)",with: "SI_UNIT(.MILLI.,.RADIAN.)").utf8),fileExtension: "step"))
    }
    func testImportCancellation() async throws {
        let url = fixture("cube.step")
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try MeshImporter.load(url: url,unit: .millimeters)
        }
        do { _ = try await task.value; XCTFail("Cancelled import returned geometry") }
        catch { XCTAssertTrue(error is CancellationError) }
    }

    private func sleepingHelper() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("#!/bin/sh\nexec /bin/sleep 30\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755],ofItemAtPath: url.path)
        return url
    }
    func testRunningHelperCanBeCancelled() async throws {
        let url = fixture("cube.step"), helper = try sleepingHelper()
        defer { try? FileManager.default.removeItem(at: helper) }
        let task = Task.detached { try NativeModelImporter.load(url: url,helperURL: helper) }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        do { _ = try await task.value; XCTFail("Running helper did not cancel") }
        catch { XCTAssertTrue(error is CancellationError) }
    }
    func testHelperTimeoutIsBounded() throws {
        let helper = try sleepingHelper()
        defer { try? FileManager.default.removeItem(at: helper) }
        let start = ProcessInfo.processInfo.systemUptime
        XCTAssertThrowsError(try NativeModelImporter.load(url: fixture("cube.step"),helperURL: helper,timeout: 0.1))
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime-start,2)
    }
}

import XCTest
@testable import ResinroomCore

final class PreparationTests: XCTestCase {
    func testCubeWeldsDuplicatedFaceVertices() throws {
        let report = try MeshInspection.inspect(.calibrationBlock())
        XCTAssertFalse(report.hasEdgeIssues)
        XCTAssertEqual(report.shells, 1)
    }
    func testMissingFaceAndWindingConflict() throws {
        let cube = Mesh.calibrationBlock()
        let open = try Mesh(positions: cube.positions, indices: Array(cube.indices.dropFirst(6)))
        XCTAssertEqual(try MeshInspection.inspect(open).boundaryEdges, 4)
        var indices = cube.indices; indices.swapAt(0, 1)
        let reversed = try Mesh(positions: cube.positions, indices: indices)
        XCTAssertEqual(try MeshInspection.inspect(reversed).inconsistentEdges, 3)
    }
    func testNonManifoldEdge() throws {
        let mesh = try Mesh(positions: [SIMD3(0,0,0), SIMD3(1,0,0), SIMD3(0,1,0), SIMD3(0,-1,0), SIMD3(0,0,1)],
                            indices: [0,1,2, 1,0,3, 0,1,4])
        let report = try MeshInspection.inspect(mesh)
        XCTAssertEqual(report.nonManifoldEdges, 1)
        XCTAssertEqual(report.boundaryEdges, 6)
    }
    func testClosedPiecesTouchingAlongAnEdgeAreNotBroken() throws {
        // Two cubes sharing one edge exactly: four faces meet there, two running each way.
        let cube = Mesh.calibrationBlock(), count = UInt32(cube.positions.count)
        let size = cube.positions.map(\.x).max()! - cube.positions.map(\.x).min()!
        let height = cube.positions.map(\.z).max()! - cube.positions.map(\.z).min()!
        let pair = try Mesh(positions: cube.positions + cube.positions.map { $0 + SIMD3(size, 0, height) },
                            indices: cube.indices + cube.indices.map { $0 + count })
        let report = try MeshInspection.inspect(pair)
        XCTAssertFalse(report.hasEdgeIssues)
        XCTAssertEqual(report.shells, 1)
    }
    func testSeparateShellsAndTinyGapsAreNotHealed() throws {
        let cube = Mesh.calibrationBlock(), count = UInt32(cube.positions.count)
        let pair = try Mesh(positions: cube.positions + cube.positions.map { $0 + SIMD3(60,0,0) },
                            indices: cube.indices + cube.indices.map { $0 + count })
        XCTAssertEqual(try MeshInspection.inspect(pair).shells, 2)
        var points = cube.positions; points[0].x += 0.0001
        XCTAssertTrue(try MeshInspection.inspect(Mesh(positions: points, indices: cube.indices)).hasEdgeIssues)
    }
    private func profileData(exposure: Double = 2, suffix: String = "pp1") throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "machine_type": ["key_suffix": suffix],
            "machine_extern": ["factory_resins": [[
                "property": ["name": "Anycubic@test@normal", "resin_name": "abs_like_resin_2.0", "setting_name": "normal_print", "film_name": "NFEP", "target_temperature": 25],
                "slicepara": ["zthick": 0.05, "exposure_time": exposure, "bott_time": 25, "bott_layers": 1],
                "future_motion_field": ["preserve": 123]
            ]]]
        ])
    }
    func testProfileSnapshotPreservesSourceAndUnknownFields() throws {
        let data = try profileData()
        let profile = try XCTUnwrap(WorkshopProfiles.read(data, version: "test").first)
        XCTAssertEqual(profile.resin, "ABS-Like Resin 2.0")
        XCTAssertEqual(profile.sourceHash.count, 64)
        XCTAssertEqual(profile.layerHeight, 0.05)
        let raw = try JSONSerialization.jsonObject(with: profile.originalPreset) as? [String: Any]
        XCTAssertNotNil(raw?["future_motion_field"])
        let saved = try Project.read(Project(objects: [], material: profile).data())
        XCTAssertEqual(saved.material, profile)
        XCTAssertNotEqual(try WorkshopProfiles.read(profileData(exposure: 3), version: "test").first?.sourceHash, profile.sourceHash)
    }
    func testInvalidAndWrongPrinterProfilesRejected() throws {
        XCTAssertThrowsError(try WorkshopProfiles.read(profileData(exposure: -2), version: "test"))
        XCTAssertThrowsError(try WorkshopProfiles.read(profileData(suffix: "pp1m"), version: "test"))
        XCTAssertThrowsError(try WorkshopProfiles.read(Data("{}".utf8), version: "test"))
    }
    func testLegacyProjectsWithoutMaterialStillOpen() throws {
        let project = try Project.read(Data("{\"formatVersion\":1,\"objects\":[]}".utf8))
        XCTAssertNil(project.material)
    }
    func testLocalWorkshopLibraryIfAvailable() throws {
        let url = URL(fileURLWithPath: "/Applications/AnycubicPhotonWorkshop.app/Contents/MacOS/machines/type/Anycubic Photon P1.pwsp")
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("Workshop not installed") }
        let profiles = try WorkshopProfiles.read(Data(contentsOf: url), version: "local test")
        XCTAssertTrue(profiles.contains { $0.resin == "ABS-Like Resin 2.0" })
        XCTAssertTrue(profiles.contains { $0.resin == "16K Standard Resin" })
        XCTAssertTrue(profiles.allSatisfy(\.isValid))
        print("Validated \(profiles.count) installed Photon P1 material presets.")
    }
}

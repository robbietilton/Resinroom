import XCTest
@testable import ResinroomCore

final class DocumentFilesTests: XCTestCase {
    func testProjectsRouteSeparatelyFromModelImport() throws {
        for ext in ["resin","RESIN","resinroom"] {
            let url = URL(fileURLWithPath:"/tmp/plate.\(ext)")
            XCTAssertEqual(try DocumentFiles.route([url]),.project(url))
        }
        let models = ["stl","obj","fbx","step","stp"].map { URL(fileURLWithPath:"/tmp/part.\($0)") }
        XCTAssertEqual(try DocumentFiles.route(models),.models(models))
        let project = URL(fileURLWithPath:"/tmp/plate.resin")
        XCTAssertThrowsError(try DocumentFiles.route([project]+models))
        XCTAssertThrowsError(try DocumentFiles.route([project,project]))
        XCTAssertThrowsError(try DocumentFiles.route([]))
        XCTAssertThrowsError(try DocumentFiles.route([URL(string:"https://example.com/plate.resin")!]))
        XCTAssertThrowsError(try DocumentFiles.route([URL(fileURLWithPath:"/tmp/a.txt")]))
    }
    func testDiskSaveReopenPreservesGeometryTransformAndSupports() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:directory) }
        var object = SceneObject(name:"Saved block",mesh:.calibrationBlock())
        object.transform.position = [12,8,6]; object.transform.scale = 1.7
        var settings = SLASupports.Settings(); settings.spacing = 2.2; settings.padBevel = false
        let saved = Project(objects:[object],supportSettings:settings,supportsEnabled:false)
        for ext in DocumentFiles.projectExtensions {
            let url = directory.appendingPathComponent("test").appendingPathExtension(ext)
            try saved.data().write(to:url,options:.atomic)
            let reopened = try Project.read(Data(contentsOf:url))
            XCTAssertEqual(reopened.objects[0].id,object.id)
            XCTAssertEqual(reopened.objects[0].name,object.name)
            XCTAssertEqual(reopened.objects[0].mesh.positions,object.mesh.positions)
            XCTAssertEqual(reopened.objects[0].mesh.indices,object.mesh.indices)
            XCTAssertEqual(reopened.objects[0].transform,object.transform)
            XCTAssertEqual(reopened.supportSettings,settings)
            XCTAssertEqual(reopened.supportsEnabled,false)
        }
    }
    func testLegacySettingsMissingAndInvalidSettingsRejected() throws {
        let legacy = try Project.read(Data("{\"formatVersion\":2,\"objects\":[]}".utf8))
        XCTAssertNil(legacy.supportSettings); XCTAssertNil(legacy.supportsEnabled)
        var invalid = SLASupports.Settings(); invalid.spacing = -1
        XCTAssertThrowsError(try Project.read(Project(objects:[],supportSettings:invalid).data()))
    }
}

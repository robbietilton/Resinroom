import XCTest
@testable import ResinroomCore

final class ProjectThumbnailTests: XCTestCase {
    let png = Data([137,80,78,71,13,10,26,10,255,254,253])
    func testRoundTripThumbnailAndHiddenGeometry() throws {
        var object = SceneObject(name: "Hidden",mesh: .calibrationBlock()); object.isVisible = false
        let project = Project(objects: [object],thumbnailPNG: png)
        let data = try project.data(), restored = try Project.read(data)
        XCTAssertEqual(restored.thumbnailPNG,png)
        XCTAssertFalse(restored.objects[0].isVisible)
        XCTAssertEqual(restored.objects[0].mesh.indices,object.mesh.indices)
        XCTAssertEqual(ProjectThumbnail.decode(prefix: data),png)
        XCTAssertEqual(ProjectThumbnail.decode(prefix: data.prefix(50)),png)
    }
    func testLegacyProjectsAndMalformedPreview() throws {
        let old = try Project(objects: [.init(name: "Old",mesh: .calibrationBlock())]).data()
        XCTAssertNil(try Project.read(old).thumbnailPNG)
        XCTAssertNil(ProjectThumbnail.decode(prefix: old))
        for text in ["", "{\"_thumbnailPNG\":\"!!!!\"}","{\"_thumbnailPNG\":null}","{\"_thumbnailPNG\":\"YWJj\"}","{\"_thumbnailPNG\":\"unterminated"] {
            XCTAssertNil(ProjectThumbnail.decode(prefix: Data(text.utf8)))
        }
        var huge = png; huge.append(Data(repeating:0,count:ProjectThumbnail.maximumBytes))
        let oversized = Data(("{\"_thumbnailPNG\":\""+huge.base64EncodedString()+"\"}").utf8)
        XCTAssertNil(ProjectThumbnail.decode(prefix:oversized))
    }
    func testBoundedReadDoesNotParseGeometry() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".resin")
        defer { try? FileManager.default.removeItem(at:url) }
        var data = Data(("{\"_thumbnailPNG\":\""+png.base64EncodedString()+"\",\"objects\":").utf8)
        // Intentionally invalid geometry after image: Finder must never parse it.
        data.append(Data(repeating:120,count:8*1024*1024)); try data.write(to:url)
        XCTAssertEqual(try ProjectThumbnail.read(from:url),png)
    }
}

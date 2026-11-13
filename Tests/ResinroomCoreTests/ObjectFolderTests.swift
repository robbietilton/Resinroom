import XCTest
@testable import ResinroomCore

final class ObjectFolderTests: XCTestCase {
    private func part(_ name: String, _ folder: UUID? = nil) -> SceneObject {
        var object = SceneObject(name: name, mesh: .calibrationBlock()); object.folder = folder; return object
    }
    func testTidyGathersMembersAtFirstAndDropsEmptyAndUnknownFolders() {
        let a = ObjectFolder(name: "A"), empty = ObjectFolder(name: "Empty"), gone = UUID()
        var folders = [a, empty]
        var objects = [part("1"), part("2", a.id), part("3"), part("4", a.id), part("5", gone)]
        ObjectFolder.tidy(&objects, &folders)
        XCTAssertEqual(objects.map(\.name), ["1", "2", "4", "3", "5"])
        XCTAssertNil(objects[4].folder)
        XCTAssertEqual(folders.map(\.id), [a.id])
    }
    func testFoldersSaveWithTheProject() throws {
        var folder = ObjectFolder(name: "Variants"); folder.isCollapsed = true
        let project = Project(objects: [part("1", folder.id), part("2")], folders: [folder])
        let loaded = try Project.read(try project.data())
        XCTAssertEqual(loaded.folders, [folder])
        XCTAssertEqual(loaded.objects.map(\.folder), [folder.id, nil])
    }
    func testNextNameSkipsUsedNumbers() {
        XCTAssertEqual(ObjectFolder.nextName([]), "Folder 1")
        XCTAssertEqual(ObjectFolder.nextName([ObjectFolder(name: "Folder 1"), ObjectFolder(name: "Folder 3")]), "Folder 2")
    }
}

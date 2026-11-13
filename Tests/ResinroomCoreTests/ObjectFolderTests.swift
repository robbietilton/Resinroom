import XCTest
@testable import ResinroomCore

final class ObjectFolderTests: XCTestCase {
    private func part(_ name: String, _ folder: UUID? = nil) -> SceneObject {
        var object = SceneObject(name: name, mesh: .calibrationBlock()); object.folder = folder; return object
    }
    private func names(_ objects: [SceneObject]) -> [String] { objects.map(\.name) }

    func testTidyKeepsEmptyFoldersAndArrangesPartsByTheList() {
        let a = ObjectFolder(name: "A"), empty = ObjectFolder(name: "Empty"), gone = UUID()
        var folders = [a, empty], order: [UUID] = []
        var objects = [part("1"), part("2", a.id), part("3"), part("4", a.id), part("5", gone)]
        ObjectList.tidy(&objects, &folders, &order)
        XCTAssertEqual(names(objects), ["1", "2", "4", "3", "5"])
        XCTAssertNil(objects[4].folder)
        XCTAssertEqual(folders.map(\.id), [a.id, empty.id])
        XCTAssertEqual(order, [objects[0].id, a.id, objects[3].id, objects[4].id, empty.id])
    }
    func testMovingPartsInAndOutOfFoldersKeepsTheFolder() {
        let a = ObjectFolder(name: "A")
        var folders = [a], order: [UUID] = []
        var objects = [part("1"), part("2", a.id), part("3")]
        ObjectList.tidy(&objects, &folders, &order)
        let two = objects[1].id, three = objects[2].id
        // Out of the folder, to the top of the list: the folder stays, empty.
        ObjectList.move([two], to: .top(before: objects[0].id), &objects, &folders, &order)
        XCTAssertEqual(names(objects), ["2", "1", "3"])
        XCTAssertEqual(folders.map(\.id), [a.id])
        XCTAssertEqual(order, [two, objects[1].id, a.id, three])
        // Into the empty folder.
        ObjectList.move([three], to: .inFolder(a.id, before: nil), &objects, &folders, &order)
        XCTAssertEqual(objects.first { $0.id == three }?.folder, a.id)
        XCTAssertEqual(order.last, a.id)
        // Just above itself stays put.
        let before = order
        ObjectList.move([two], to: .top(before: two), &objects, &folders, &order)
        XCTAssertEqual(order, before)
    }
    func testWholeFolderMovesAndCopies() {
        let a = ObjectFolder(name: "A")
        var folders = [a], order: [UUID] = []
        var objects = [part("1"), part("2", a.id), part("3", a.id)]
        ObjectList.tidy(&objects, &folders, &order)
        ObjectList.placeFolder(a, before: objects[0].id, &objects, &folders, &order)
        XCTAssertEqual(names(objects), ["2", "3", "1"])
        let copy = ObjectFolder(name: "A copy")
        ObjectList.placeFolder(copy, contents: [part("2c"), part("3c")], before: nil, &objects, &folders, &order)
        XCTAssertEqual(names(objects), ["2", "3", "1", "2c", "3c"])
        XCTAssertEqual(objects.suffix(2).map(\.folder), [copy.id, copy.id])
    }
    func testFoldersAndOrderSaveWithTheProject() throws {
        var folder = ObjectFolder(name: "Variants"); folder.isCollapsed = true
        let empty = ObjectFolder(name: "Empty")
        let objects = [part("1", folder.id), part("2")]
        let project = Project(objects: objects, folders: [folder, empty], order: [empty.id, objects[1].id, folder.id])
        let loaded = try Project.read(try project.data())
        XCTAssertEqual(loaded.folders, [folder, empty])
        XCTAssertEqual(loaded.order, [empty.id, objects[1].id, folder.id])
        XCTAssertEqual(names(loaded.objects), ["2", "1"])
    }
    /// Like a layer group: hiding the folder hides its parts without touching their own eyes, so showing it again
    /// shows only the ones that were showing; hiding every part leaves the folder's own eye alone.
    func testFolderEyeKeepsEachPartsOwnVisibility() {
        var folder = ObjectFolder(name: "A")
        var objects = [part("1", folder.id), part("2", folder.id), part("3", folder.id), part("4", folder.id)]
        for i in 1...3 { objects[i].ownVisible = false }
        var folders = [folder], order: [UUID] = []
        ObjectList.tidy(&objects, &folders, &order)
        XCTAssertEqual(objects.map(\.isVisible), [true, false, false, false])
        folders[0].isVisible = false
        ObjectList.tidy(&objects, &folders, &order)
        XCTAssertEqual(objects.map(\.isVisible), [false, false, false, false])
        XCTAssertEqual(objects.map(\.ownVisible), [true, false, false, false])
        folders[0].isVisible = true
        ObjectList.tidy(&objects, &folders, &order)
        XCTAssertEqual(objects.map(\.isVisible), [true, false, false, false])
        objects[0].ownVisible = false
        ObjectList.tidy(&objects, &folders, &order)
        XCTAssertTrue(folders[0].isVisible)
        folder = folders[0]
        XCTAssertTrue(folder.isVisible)
    }
    func testNextNameSkipsUsedNumbers() {
        XCTAssertEqual(ObjectFolder.nextName([]), "Folder 1")
        XCTAssertEqual(ObjectFolder.nextName([ObjectFolder(name: "Folder 1"), ObjectFolder(name: "Folder 3")]), "Folder 2")
    }
}

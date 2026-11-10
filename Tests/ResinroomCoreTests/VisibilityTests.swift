import XCTest
@testable import ResinroomCore

final class VisibilityTests: XCTestCase {
    private func visible() -> SceneObject {
        var part = SceneObject(name:"Part",mesh:.calibrationBlock()); part.transform.scale = 0.1
        return part
    }
    private func hidden() -> SceneObject {
        var part = visible(); part.isVisible = false; part.transform.position = [2000,0,300]
        return part
    }
    func testVisibilityRoundTripAndLegacyDefaults() throws {
        let part = hidden()
        let restored = try Project.read(Project(objects:[part]).data())
        XCTAssertFalse(restored.objects[0].isVisible)
        var json = try JSONSerialization.jsonObject(with:Project(objects:[part]).data()) as! [String:Any]
        var objects = json["objects"] as! [[String:Any]]
        objects[0].removeValue(forKey:"isVisible"); json["objects"] = objects
        XCTAssertTrue(try Project.read(JSONSerialization.data(withJSONObject:json)).objects[0].isVisible)
    }
    func testHiddenObjectsExcludedFromSlicesAndSupports() throws {
        let part = visible(), hidden = hidden()
        let baseline = try PlateSlice(objects:[part],thickness:0.1,supports:nil,width:223,height:126)
        let mixed = try PlateSlice(objects:[part,hidden],thickness:0.1,supports:nil,width:223,height:126)
        XCTAssertEqual(baseline.count,mixed.count)
        XCTAssertEqual(try baseline.layer(1).pixels,try mixed.layer(1).pixels)
        var settings = SLASupports.Settings(); settings.spacing = 6
        let supports = try SLASupports.plan([part],settings:settings,thickness:0.1)
        let mixedSupports = try SLASupports.plan([part,hidden],settings:settings,thickness:0.1)
        XCTAssertEqual(supports.pillars.count,mixedSupports.pillars.count)
        XCTAssertThrowsError(try MeshSlicer(objects:[hidden]))
        XCTAssertThrowsError(try PlateSlice(objects:[hidden],thickness:0.1,supports:nil))
        XCTAssertThrowsError(try SLASupports.plan([hidden],settings:settings,thickness:0.1))
    }
    func testPrintExportsExcludeHiddenObjectsWithAndWithoutSupports() throws {
        let part = visible(), hidden = hidden()
        let template = try PrinterProfile(template: PP1File(archive:ZipArchive(data:PP1WriterTests.template())))
        for supported in [false,true] {
            func export(_ objects:[SceneObject]) throws -> PP1File {
                let data = supported ? try PlateExport.exportWithSupports(objects,printer: template,antialias:false)
                    : try PlateExport.export(objects,printer: template)
                return try PP1File(archive:ZipArchive(data:data))
            }
            let baseline = try export([part]), mixed = try export([part,hidden])
            XCTAssertEqual(baseline.layers.count,mixed.layers.count)
            for i in baseline.layers.indices { XCTAssertEqual(try baseline.layer(i).pixels,try mixed.layer(i).pixels) }
            XCTAssertThrowsError(try export([hidden]))
        }
    }
    func testDragPaintsFixedStateAndVisitsEachObjectOnce() {
        let first = UUID(),second = UUID()
        var hide = VisibilityStroke(startingVisible:true)
        XCTAssertFalse(hide.visible)
        XCTAssertTrue(hide.visit(first)); XCTAssertTrue(hide.visit(second)); XCTAssertFalse(hide.visit(first))
        var show = VisibilityStroke(startingVisible:false)
        XCTAssertTrue(show.visible); XCTAssertTrue(show.visit(first)); XCTAssertFalse(show.visit(first))
    }
    func testFastEyeSwipeIncludesEveryCrossedRowAndMissesOutsideColumn() {
        for y in [0.0,30,60,90] {
            let low = SIMD2<Double>(0,y),high = SIMD2<Double>(22,y+24)
            XCTAssertTrue(VisibilityStroke.crosses(from:[10,-10],to:[10,125],minimum:low,maximum:high))
            XCTAssertTrue(VisibilityStroke.crosses(from:[10,125],to:[10,-10],minimum:low,maximum:high))
            XCTAssertFalse(VisibilityStroke.crosses(from:[30,-10],to:[30,125],minimum:low,maximum:high))
        }
        XCTAssertTrue(VisibilityStroke.crosses(from:[10,10],to:[10,10],minimum:[0,0],maximum:[22,24]))
        XCTAssertFalse(VisibilityStroke.crosses(from:[30,10],to:[30,10],minimum:[0,0],maximum:[22,24]))
        XCTAssertFalse(VisibilityStroke.crosses(from:[0,-10],to:[0,-1],minimum:[0,0],maximum:[22,24]))
    }
}

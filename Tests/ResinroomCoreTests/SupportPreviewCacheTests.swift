import XCTest
@testable import ResinroomCore

final class SupportPreviewCacheTests: XCTestCase {
    private func parts() -> [SceneObject] {
        [-40.0,0,40].enumerated().map { index,x in
            var part = SceneObject(name:"Part \(index)",mesh:.calibrationBlock())
            part.transform.scale = 0.1; part.transform.position.x = Float(x)
            return part
        }
    }
    func testHideShowReusesUnchangedMeshesAndHiddenCache() throws {
        var objects = parts(),cache = SupportPreviewCache()
        let settings = SLASupports.Settings()
        let initial = SupportPreviewCache.requests(objects:objects,settings:settings,thickness:0.1)
        XCTAssertEqual(initial.count,3)
        for request in initial { cache.insert(try SupportPreviewCache.build(request)) }
        let ids = Dictionary(uniqueKeysWithValues:try initial.map { request in
            (request.objects[0].id,try XCTUnwrap(cache.entry(for:request)?.mesh?.id))
        })
        objects[1].isVisible = false
        cache.retain(objects:objects)
        let hidden = SupportPreviewCache.requests(objects:objects,settings:settings,thickness:0.1)
        XCTAssertEqual(hidden.count,2)
        for request in hidden { XCTAssertEqual(cache.entry(for:request)?.mesh?.id,ids[request.objects[0].id]) }
        objects[1].isVisible = true
        let restored = SupportPreviewCache.requests(objects:objects,settings:settings,thickness:0.1)
        for request in restored { XCTAssertEqual(cache.entry(for:request)?.mesh?.id,ids[request.objects[0].id]) }
        objects[1].transform.position.y += 10
        let moved = SupportPreviewCache.requests(objects:objects,settings:settings,thickness:0.1)
        XCTAssertEqual(moved.filter { cache.entry(for:$0) == nil }.count,1,"Only changed object needs new supports")
    }
    func testInteractingObjectsGroupedAndSettingsInvalidateCache() throws {
        var objects = parts(); objects[1].transform.position = objects[0].transform.position
        let settings = SLASupports.Settings()
        let requests = SupportPreviewCache.requests(objects:objects,settings:settings,thickness:0.1)
        XCTAssertEqual(requests.count,2)
        XCTAssertTrue(requests.contains { $0.objects.count == 2 })
        var cache = SupportPreviewCache()
        for request in requests { cache.insert(try SupportPreviewCache.build(request)) }
        var changed = settings; changed.tipRadius += 0.05
        XCTAssertTrue(SupportPreviewCache.requests(objects:objects,settings:changed,thickness:0.1).allSatisfy { cache.entry(for:$0) == nil })
        XCTAssertTrue(SupportPreviewCache.requests(objects:objects,settings:settings,thickness:0.05).allSatisfy { cache.entry(for:$0) == nil })
        objects.removeFirst(); cache.retain(objects:objects)
        let remaining = SupportPreviewCache.requests(objects:objects,settings:settings,thickness:0.1)
        XCTAssertEqual(remaining.filter { cache.entry(for:$0) != nil }.count,1,"Deleted dependency invalidates its group only")
    }
    func testAutoPrepareSeedingAndCanonicalPlanMatchCacheGroups() throws {
        let objects = parts(),settings = SLASupports.Settings()
        let plan = try SLASupports.plan(objects,settings:settings,thickness:0.1)
        let entries = try SupportPreviewCache.seed(objects:objects,plan:plan,thickness:0.1)
        XCTAssertEqual(entries.count,3)
        XCTAssertEqual(plan.pillars.count,entries.reduce(0) { $0+$1.plan.pillars.count })
        XCTAssertEqual(plan.braces.count,entries.reduce(0) { $0+$1.plan.braces.count })
        XCTAssertEqual(plan.objectIDs,Set(objects.map(\.id)))
        // Rasterize cached preview meshes in print coordinates and compare with canonical support discs.
        let supportObjects = entries.compactMap(\.mesh).map { mesh -> SceneObject in
            var object = SceneObject(name:"Supports",mesh:mesh); object.transform.position.z = Float(plan.lift)
            return object
        }
        let meshSlicer = try MeshSlicer(objects:supportObjects)
        let modelSlicer = try MeshSlicer(objects:objects)
        let raster = PlateRaster(width:223,height:126,pitchX:1,pitchY:1)
        for layer in [0,3,8,14] {
            let height = (Double(layer)+0.5)*0.5
            let meshLayer = meshSlicer.layer(layer,thickness:0.5,raster:raster,antialias:false)
            let discs = modelSlicer.layer(layer,thickness:0.5,raster:raster,antialias:false,lift:1000,discs:plan.discs(at:height))
            let a = try PW0.decode(meshLayer.image,width:223,height:126)
            let b = try PW0.decode(discs.image,width:223,height:126)
            XCTAssertLessThanOrEqual(abs(a.litPixels-b.litPixels),12,"Cached group mesh should represent canonical support output")
        }
    }
    func testPlateLiftDoesNotChangeWhenOneObjectIsHiddenOrMeshesAreNotGenerated() {
        var objects = parts()
        let settings = SLASupports.Settings()
        let baseline = SupportPreviewCache.lift(objects:objects,enabled:true,settings:settings)
        XCTAssertEqual(baseline,6)
        objects[1].isVisible = false
        XCTAssertEqual(SupportPreviewCache.lift(objects:objects,enabled:true,settings:settings),baseline)
        XCTAssertEqual(SupportPreviewCache.lift(objects:objects,enabled:false,settings:settings),0)
        for i in objects.indices { objects[i].isVisible = false }
        XCTAssertEqual(SupportPreviewCache.lift(objects:objects,enabled:true,settings:settings),0)
    }
}

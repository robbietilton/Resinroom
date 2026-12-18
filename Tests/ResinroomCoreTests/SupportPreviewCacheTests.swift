import XCTest
import simd
@testable import ResinroomCore

final class SupportPreviewCacheTests: XCTestCase {
    private func parts() -> [SceneObject] {
        [-40.0,0,40].enumerated().map { index,x in
            var part = SceneObject(name:"Part \(index)",mesh:.calibrationBlock())
            part.transform.scale = 0.1; part.transform.position.x = Float(x)
            return part
        }
    }
    func testIndependentCopiesKeepTranslatedContactsAndSeparateOwnershipAfterReload() throws {
        var original = SceneObject(name: "Block", mesh: .calibrationBlock())
        original.transform.rotation = [37, 12, 5]
        original.centerOnPlate()
        original.transform.position.x -= 32
        var duplicate = original
        duplicate.id = UUID()
        duplicate.transform.position += [68.3125, 2.125, 0]
        let objects = try Project.read(Project(objects: [original, duplicate]).data()).objects
        let recipe = SLASupports.Settings(preset: .medium)
        let combined = try SLASupports.plan(objects, settings: recipe, thickness: 0.05)
        XCTAssertEqual(combined.components.count, 2)
        let a = try XCTUnwrap(combined.components.first { $0.objectIDs == [original.id] })
        let b = try XCTUnwrap(combined.components.first { $0.objectIDs == [duplicate.id] })
        let shift = duplicate.transform.position - original.transform.position
        let moved = a.placed(by: SupportPlacement(translation: shift))
        XCTAssertEqual(moved.pillars.count, b.pillars.count)
        for (p, q) in zip(moved.pillars, b.pillars) {
            XCTAssertLessThan(simd_distance(p.contactPoint, q.contactPoint), 1e-6)
        }
        XCTAssertEqual(moved.trunks.count, b.trunks.count)
        XCTAssertEqual(moved.branches.count, b.branches.count)
        let entries = try SupportPreviewCache.seed(objects: objects, plan: combined, thickness: 0.05, buildFullMesh: false)
        XCTAssertEqual(Set(entries.flatMap { $0.plan.objectIDs }), [original.id, duplicate.id])
        var edited = objects[1]
        edited.supports = ObjectSupports(enabled: true, settings: recipe)
        let contact = try XCTUnwrap(b.pillars.first).contactPoint - SIMD3(0, 0, b.lift)
        let local = edited.transform.matrix.inverse * SIMD4(SIMD3<Float>(contact), 1)
        edited.supports?.edits.removeSupport(at: SIMD3(local.x, local.y, local.z))
        let changed = try SLASupports.plan([edited], settings: recipe, thickness: 0.05)
        XCTAssertFalse(changed.pillars.contains { simd_distance($0.contactPoint, contact + SIMD3(0, 0, b.lift)) < 0.01 })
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
        XCTAssertTrue(moved.allSatisfy { cache.entry(for:$0) != nil },"XY placement reuses existing supports")
        for request in moved { XCTAssertEqual(cache.entry(for:request)?.mesh?.id,ids[request.objects[0].id]) }
    }

    func testXYMovesAndUndoKeepMeshBuffersAndAbsoluteOffset() throws {
        let settings = SLASupports.Settings()
        var object = parts()[0],cache = SupportPreviewCache()
        let original = SupportPreviewCache.requests(objects:[object],settings:settings,thickness:0.1)[0]
        let entry = try SupportPreviewCache.build(original); cache.insert(entry)
        let mesh = try XCTUnwrap(entry.mesh), initial = object.transform.position
        // Fractional drag/text-input positions, repeated movement, and undo to origin.
        for shift: SIMD3<Float> in [[7.25,-3.125,0],[-12.5,18.75,0],[0,0,0]] {
            object.transform.position = initial+shift
            let request = SupportPreviewCache.requests(objects:[object],settings:settings,thickness:0.1)[0]
            let reused = try XCTUnwrap(cache.entry(for:request))
            XCTAssertEqual(reused.translation,shift)
            XCTAssertEqual(reused.mesh?.id,mesh.id)
            XCTAssertEqual(reused.mesh?.positions,mesh.positions,"No vertex rewrite or mesh rebuild on XY moves")
            XCTAssertEqual(reused.mesh?.indices,mesh.indices)
            XCTAssertEqual(reused.instance?.translation,shift)
            XCTAssertEqual(reused.plan.pillars,entry.plan.pillars)
            XCTAssertEqual(SLASupports.volume(reused.plan),SLASupports.volume(entry.plan))
        }
    }
    func testMoveResetReusesSupportsOnlyWhenZUnchanged() throws {
        let settings = SLASupports.Settings()
        var object = SceneObject(name:"Part",mesh:.calibrationBlock()); object.transform.scale = 0.1
        object.transform.position = [17,8,0]
        var cache = SupportPreviewCache()
        let request = SupportPreviewCache.requests(objects:[object],settings:settings,thickness:0.1)[0]
        let built = try SupportPreviewCache.build(request); cache.insert(built)
        let reset = TransformReset.applying(to:[object],selection:[object.id],component:.move)
        let moved = SupportPreviewCache.requests(objects:reset,settings:settings,thickness:0.1)[0]
        XCTAssertEqual(cache.entry(for:moved)?.mesh?.id,built.mesh?.id)
        XCTAssertEqual(cache.entry(for:moved)?.translation,[-17,-8,0])
        for changed in [0,1,2,3] {
            var next = object
            switch changed {
            case 0: next.transform.position.z += 1
            case 1: next.transform.rotation.x += 10
            case 2: next.transform.scale *= 1.1
            default: next.transform = next.transform.scaled(by:[1.2,1,1],about:next.worldBounds.center)
            }
            let request = SupportPreviewCache.requests(objects:[next],settings:settings,thickness:0.1)[0]
            XCTAssertNil(cache.entry(for:request),"Z, rotation and any scale must invalidate support geometry")
        }
    }
    func testTurningAboutZKeepsSupportsAndPlacesThemWithThePart() throws {
        let settings = SLASupports.Settings()
        for tilt: Float in [0, 90] { // Also a part already lying on its side.
            var object = SceneObject(name:"Part",mesh:.calibrationBlock()); object.transform.scale = 0.1
            object.transform.position = [12,-5,0]; object.transform.rotation.x = tilt
            object.transform.position.z -= object.worldBounds.minimum.z // Sitting on the plate.
            var cache = SupportPreviewCache()
            let request = SupportPreviewCache.requests(objects:[object],settings:settings,thickness:0.1)[0]
            let built = try SupportPreviewCache.build(request); cache.insert(built)
            let turn = simd_quatf(angle: .pi/5, axis: [0,0,1])
            let turned = object.transform.rotated(by: turn, about: object.worldBounds.center + [3,1,0])
            var next = object; next.transform = turned
            let moved = SupportPreviewCache.requests(objects:[next],settings:settings,thickness:0.1)[0]
            let reused = try XCTUnwrap(cache.entry(for:moved),"A turn about Z keeps the supports")
            XCTAssertEqual(reused.mesh?.id,built.mesh?.id)
            XCTAssertEqual(reused.placement.angle, .pi/5, accuracy: 0.0005)
            // A point fixed to the part lands where the part's new transform puts it.
            let local = SIMD3<Float>(4,-7,2)
            let before = object.transform.matrix * SIMD4(local,1), after = next.transform.matrix * SIMD4(local,1)
            let placed = reused.placement.apply(SIMD3(before.x,before.y,before.z))
            XCTAssertLessThan(simd_distance(placed, SIMD3(after.x,after.y,after.z)), 0.001)
            XCTAssertLessThan(simd_distance(reused.placement.unapply(placed), SIMD3(before.x,before.y,before.z)), 0.001)
            let m = reused.placement.matrix * SIMD4(SIMD3(before.x,before.y,before.z),1)
            XCTAssertLessThan(simd_distance(SIMD3(m.x,m.y,m.z), placed), 0.001)
            // Tilting is not a turn about Z: overhangs change, so supports are planned again.
            var tilted = next; tilted.transform = next.transform.rotated(by: simd_quatf(angle: 0.2, axis: [1,0,0]), about: next.worldBounds.center)
            XCTAssertNil(cache.entry(for: SupportPreviewCache.requests(objects:[tilted],settings:settings,thickness:0.1)[0]))
        }
    }
    func testSharedGroupOnlyReusesForRigidXYMovement() throws {
        let settings = SLASupports.Settings()
        var objects = Array(parts().prefix(2)); objects[1].transform.position = objects[0].transform.position+[2,0,6]
        var cache = SupportPreviewCache()
        let request = SupportPreviewCache.requests(objects:objects,settings:settings,thickness:0.1)[0]
        XCTAssertEqual(request.objects.count,2)
        let built = try SupportPreviewCache.build(request); cache.insert(built)
        let shift = SIMD3<Float>(3.25,-4.5,0)
        for index in objects.indices { objects[index].transform.position += shift }
        let moved = SupportPreviewCache.requests(objects:objects,settings:settings,thickness:0.1)[0]
        XCTAssertEqual(cache.entry(for:moved)?.mesh?.id,built.mesh?.id)
        XCTAssertEqual(cache.entry(for:moved)?.translation,shift)
        objects[0].transform.position.x += 1
        let relativeMove = SupportPreviewCache.requests(objects:objects,settings:settings,thickness:0.1)[0]
        XCTAssertNil(cache.entry(for:relativeMove),"Inter-part contacts/shared bases need rebuilding after relative movement")
        objects[0].transform.position.x += 80
        let split = SupportPreviewCache.requests(objects:objects,settings:settings,thickness:0.1)
        XCTAssertEqual(split.count,2)
        XCTAssertTrue(split.allSatisfy { cache.entry(for:$0) == nil },"Changed group ownership must not reuse shared geometry")
    }
    func testTranslatedSupportsRemainAlignedWithCanonicalSlicePlan() throws {
        let settings = SLASupports.Settings()
        var object = SceneObject(name:"Tilted part",mesh:.calibrationBlock())
        object.transform.scale = 0.35; object.transform.rotation = [25,15,0]; object.dropToPlate()
        var cache = SupportPreviewCache()
        let original = SupportPreviewCache.requests(objects:[object],settings:settings,thickness:0.1)[0]
        let built = try SupportPreviewCache.build(original); cache.insert(built)
        let shift = SIMD3<Float>(8.25,-4.5,0); object.transform.position += shift
        let moved = SupportPreviewCache.requests(objects:[object],settings:settings,thickness:0.1)[0]
        let reused = try XCTUnwrap(cache.entry(for:moved))
        let canonical = try SLASupports.plan([object],settings:settings,thickness:0.1)
        XCTAssertEqual(canonical.pillars.count,reused.plan.pillars.count)
        for (a,b) in zip(canonical.pillars,reused.plan.pillars) {
            XCTAssertEqual(a.x,b.x+Double(shift.x),accuracy:0.0001)
            XCTAssertEqual(a.y,b.y+Double(shift.y),accuracy:0.0001)
            XCTAssertEqual(a.top,b.top,accuracy:0.0001)
            XCTAssertEqual(a.bottom,b.bottom,accuracy:0.0001)
            XCTAssertEqual(a.onPart,b.onPart)
        }
        var supports = SceneObject(name:"Moved supports",mesh:try XCTUnwrap(reused.mesh))
        supports.transform.position = reused.translation+[0,0,Float(canonical.lift)]
        let slicer = try MeshSlicer(objects:[supports]), model = try MeshSlicer(objects:[object])
        let raster = PlateRaster(width:223,height:126,pitchX:1,pitchY:1)
        for layer in [0,3,8,14] {
            let height = (Double(layer)+0.5)*0.5
            let mesh = slicer.layer(layer,thickness:0.5,raster:raster,antialias:false)
            let discs = model.layer(layer,thickness:0.5,raster:raster,antialias:false,lift:1000,discs:canonical.discs(at:height))
            let a = try PW0.decode(mesh.image,width:223,height:126),b = try PW0.decode(discs.image,width:223,height:126)
            XCTAssertLessThanOrEqual(abs(a.litPixels-b.litPixels),16) // Branches are drawn slightly differently in the preview and the print.
        }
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
        XCTAssertEqual(baseline,5.0)
        objects[1].isVisible = false
        XCTAssertEqual(SupportPreviewCache.lift(objects:objects,enabled:true,settings:settings),baseline)
        XCTAssertEqual(SupportPreviewCache.lift(objects:objects,enabled:false,settings:settings),0)
        for i in objects.indices { objects[i].isVisible = false }
        XCTAssertEqual(SupportPreviewCache.lift(objects:objects,enabled:true,settings:settings),0)
    }
}

import XCTest
import simd
@testable import ResinroomCore

final class ObjectSupportsTests: XCTestCase {
    private func part(_ x: Float) -> SceneObject {
        var object = SceneObject(name: "Part", mesh: .calibrationBlock())
        object.transform.scale = 0.2; object.transform.position.x = x
        object.dropToPlate(); return object
    }
    func testOverridesRoundTripAndDuplicate() throws {
        var object = part(-20)
        object.supportOverride = ObjectSupports(enabled: false, settings: .init(preset: .heavy))
        let data = try Project(objects: [object], supportSettings: .init()).data()
        let loaded = try Project.read(data)
        XCTAssertEqual(loaded.formatVersion, 3)
        XCTAssertEqual(loaded.objects[0].supportOverride, object.supportOverride)
        let copies = try SceneDuplicator.copies(of: [object.id], in: [object])
        XCTAssertEqual(copies.first?.supportOverride, object.supportOverride)
        XCTAssertNotEqual(copies.first?.id, object.id)
        var legacy = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        legacy["formatVersion"] = 2
        var rows = legacy["objects"] as! [[String: Any]]; rows[0].removeValue(forKey: "supportOverride"); legacy["objects"] = rows
        XCTAssertNil(try Project.read(JSONSerialization.data(withJSONObject: legacy)).objects[0].supportOverride)
    }
    func testInvalidTransientInputDoesNotCreateNonfiniteViewportOffsets() {
        var object = part(0), settings = SLASupports.Settings(); settings.elevation = .nan
        object.supportOverride = .init(enabled: true, settings: settings)
        XCTAssertEqual(SupportScene.lift(for: object, defaults: .init()), 0)
        XCTAssertTrue(SupportScene.displayObjects([object], defaults: .init())[0].transform.isValid)
    }
    func testInvalidOverrideIsRejected() throws {
        var object = part(0), settings = SLASupports.Settings(); settings.spacing = -1
        object.supportOverride = .init(enabled: false, settings: settings)
        XCTAssertThrowsError(try Project.read(Project(objects: [object]).data()))
    }
    func testIndependentHeightsAndDisabledObjectStayOnPhysicalPlate() throws {
        let defaults = SLASupports.Settings()
        let a = part(-25)
        var b = part(0), c = part(25)
        var taller = defaults; taller.elevation = 10
        b.supportOverride = .init(enabled: true, settings: taller)
        c.supportOverride = .init(enabled: false, settings: defaults)
        let objects = [a, b, c], lift = SupportScene.lift(objects: objects, defaults: defaults)
        let display = SupportScene.displayObjects(objects, defaults: defaults)
        XCTAssertEqual(lift, 11)
        for (object, expected) in zip(display, [6.0, 11.0, 0.0]) {
            XCTAssertEqual(Double(object.worldBounds.minimum.z) + lift, expected, accuracy: 0.0001)
        }
        let plate = try PlateSlice(objects: objects, thickness: 0.1, supports: defaults, width: 223, height: 126)
        XCTAssertEqual(plate.lift, lift)
        XCTAssertEqual(plate.supports?.objectIDs, Set([a.id, b.id]))
        XCTAssertEqual(plate.count, 190)
        XCTAssertGreaterThan(try plate.layer(0).pixels.filter { $0 != 0 }.count, 0)
        let mesh = try XCTUnwrap(plate.supports?.mesh())
        XCTAssertEqual(Double(mesh.bounds.minimum.z) + lift, 0, accuracy: 0.0001)
    }
    func testExplicitOnSurvivesDefaultOffAndOffExcludesPillars() throws {
        var a = part(-20), b = part(20)
        a.supportOverride = .init(enabled: true, settings: .init(preset: .light))
        b.supportOverride = .init(enabled: false, settings: .init())
        let requests = SupportPreviewCache.requests(objects: [a,b], settings: .init(), thickness: 0.1, enabled: false)
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].objects.map(\.id), [a.id])
        XCTAssertEqual(try SupportScene.plan([a,b], defaults: nil, thickness: 0.1)?.objectIDs, [a.id])
        XCTAssertEqual(SupportScene.lift(for: b, defaults: .init()), 0)
    }
    func testCompositeUsesEachRecipeForSectionsAndMesh() throws {
        let a = part(-25); var b = part(25)
        b.supportOverride = .init(enabled: true, settings: .init(preset: .heavy))
        let settings = SLASupports.Settings(preset: .light)
        let plan = try XCTUnwrap(SupportScene.plan([a,b], defaults: settings, thickness: 0.1))
        XCTAssertEqual(plan.components.count, 2)
        let children = try [a,b].map { object in
            try SLASupports.plan([object], settings: SupportScene.settings(for: object, defaults: settings)!, thickness: 0.1)
        }
        XCTAssertEqual(SLASupports.volume(plan), children.reduce(0) { $0 + SLASupports.volume($1) }, accuracy: 1e-8)
        for z in [0.5, 2.0, 5.8, 8.0] {
            XCTAssertEqual(plan.discs(at: z).count, children.flatMap { $0.discs(at: z) }.count)
        }
        XCTAssertEqual(try plan.mesh()?.triangleCount, try children.compactMap { try $0.mesh()?.triangleCount }.reduce(0,+))
    }
    func testUnchangedObjectCacheSurvivesAnotherOverrideEdit() throws {
        let a = part(-40); var b = part(40)
        let settings = SLASupports.Settings()
        let requests = SupportPreviewCache.requests(objects: [a,b], settings: settings, thickness: 0.1)
        let original = try XCTUnwrap(requests.first { $0.objects[0].id == a.id })
        let entry = try SupportPreviewCache.build(original)
        var cache = SupportPreviewCache(); cache.insert(entry)
        b.supportOverride = .init(enabled: false, settings: .init(preset: .heavy))
        let updated = try XCTUnwrap(SupportPreviewCache.requests(objects: [a,b], settings: settings, thickness: 0.1).first)
        XCTAssertEqual(cache.entry(for: updated)?.mesh?.id, entry.mesh?.id)
    }
    func testExportKeepsPerObjectHeightAndProfilesIncludingDefaultOff() throws {
        let template = try PP1File(archive: ZipArchive(data: PP1WriterTests.template()))
        var a = part(-25), b = part(0), c = part(25)
        var tall = SLASupports.Settings(preset: .heavy); tall.elevation = 10
        let light = SLASupports.Settings(preset: .light)
        a.supportOverride = .init(enabled: true, settings: light)
        b.supportOverride = .init(enabled: true, settings: tall)
        c.supportOverride = .init(enabled: false, settings: .init())
        let objects = [a,b,c]
        let file = try PP1File(archive: ZipArchive(data: PlateExport.exportWithSupports(objects, template: template, settings: nil, antialias: false)))
        XCTAssertEqual(file.layers.count, 38)
        // Independent physical coordinates verify the shared-origin conversion across every exported layer.
        a.transform.position.z += 6; b.transform.position.z += 11
        let physical = try MeshSlicer(objects: [a,b,c])
        let children = try [SLASupports.plan([objects[0]], settings: light, thickness: 0.5),
                            SLASupports.plan([objects[1]], settings: tall, thickness: 0.5)]
        let raster = PlateRaster(machine: template.machine)
        for index in file.layers.indices {
            let z = (Double(index)+0.5)*0.5
            let expected = physical.layer(index, thickness: 0.5, raster: raster,
                                          discs: children.flatMap { $0.discs(at: z) })
            XCTAssertEqual(try file.layer(index).pixels, try PW0.decode(expected.image, width: raster.width, height: raster.height).pixels)
        }
        var floating = objects; floating[2].transform.position.z = 2
        XCTAssertThrowsError(try PlateExport.exportWithSupports(floating, template: template, settings: nil))
    }

    func testDifferentRecipeTreatsNeighborAsBlocker() throws {
        var roof = part(0), blocker = part(0)
        roof.transform.position.z = 15
        blocker.supportOverride = .init(enabled: false, settings: .init())
        let request = try XCTUnwrap(SupportPreviewCache.requests(objects: [roof, blocker], settings: .init(), thickness: 0.1).first)
        XCTAssertFalse(request.obstacles.isEmpty)
        XCTAssertThrowsError(try SupportPreviewCache.build(request))
        XCTAssertThrowsError(try SupportScene.plan([roof,blocker], defaults: .init(), thickness: 0.1))
    }

    func testOlderProjectsConvertToOwnSettingsAndKeepTheirOutput() throws {
        let plateRecipe = SLASupports.Settings(preset: .light)
        var own = SceneObject(name: "own", mesh: .calibrationBlock()); own.supportOverride = .init(enabled: false, settings: .init(preset: .heavy))
        let inherited = SceneObject(name: "inherited", mesh: .calibrationBlock())
        let converted = SupportScene.materialized([own, inherited], template: .init(enabled: true, settings: plateRecipe))
        XCTAssertEqual(converted[0].supportOverride, own.supportOverride) // Existing settings are untouched.
        XCTAssertEqual(converted[1].supportOverride, .init(enabled: true, settings: plateRecipe))
        XCTAssertEqual(SupportScene.settings(for: converted[1], defaults: nil), SupportScene.settings(for: inherited, defaults: plateRecipe))
    }

    func testPlateSliceAndExportUseEachObjectsOwnSettingsWithNoSharedRecipe() throws {
        var part = SceneObject(name: "part", mesh: .calibrationBlock()); part.transform.scale = 0.2
        part.supportOverride = .init(enabled: true, settings: .init(preset: .normal))
        let slice = try PlateSlice(objects: [part], thickness: 0.05, supports: nil, isCancelled: { false })
        XCTAssertNotNil(slice.supports)
        var off = part; off.supportOverride?.enabled = false
        XCTAssertNil(try PlateSlice(objects: [off], thickness: 0.05, supports: nil, isCancelled: { false }).supports)
        let template = try PP1File(archive: ZipArchive(data: PP1WriterTests.template()))
        let supported = try PP1File(archive: ZipArchive(data: PlateExport.exportWithSupports([part], template: template, settings: nil, antialias: false)))
        XCTAssertGreaterThan(supported.layers.count, 16) // 8 mm part plus its lift.
    }
}

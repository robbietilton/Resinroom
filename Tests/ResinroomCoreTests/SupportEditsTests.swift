import XCTest
import simd
@testable import ResinroomCore

final class SupportEditsTests: XCTestCase {
    /// A box held above the plate, so its whole underside asks for supports.
    private func part(_ edits: SupportEdits = .init(), position: SIMD3<Float> = SIMD3(0,0,10)) throws -> SceneObject {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.position = position
        object.supports = ObjectSupports(enabled: true,settings: .init(preset: .medium),edits: edits)
        return object
    }
    private func plan(_ object: SceneObject) throws -> SLASupports.Plan {
        try SLASupports.plan([object],settings: object.supports!.settings,thickness: 0.05)
    }
    private func tips(_ plan: SLASupports.Plan) -> [SIMD3<Double>] {
        plan.pillars.map { SIMD3($0.x,$0.y,($0.contactZ ?? $0.top)-plan.lift) }
    }
    /// A point on the part's underside, in its own coordinates.
    private func underside(_ object: SceneObject, x: Float = 0.5, y: Float = 0.5) -> SIMD3<Float> {
        let b = object.mesh.bounds
        return SIMD3(b.minimum.x+(b.maximum.x-b.minimum.x)*x,b.minimum.y+(b.maximum.y-b.minimum.y)*y,b.minimum.z)
    }

    func testEditsRoundTripAndMatchMeansRemovingAPlacedSupport() throws {
        var edits = SupportEdits()
        edits.addPin(SIMD3(1,2,3))
        edits.paint([.init(center: SIMD3(4,5,6),radius: 2,kind: .noSupports)])
        edits.removeSupport(at: SIMD3(7,8,9))
        XCTAssertEqual(try JSONDecoder().decode(SupportEdits.self,from: JSONEncoder().encode(edits)),edits)
        edits.removeSupport(at: SIMD3(1,2,3.01))
        XCTAssertTrue(edits.pins.isEmpty)
        XCTAssertEqual(edits.removed.count,1)
    }
    func testPaintReplacesOtherKindAndEraseClearsMarks() {
        var edits = SupportEdits()
        edits.paint([.init(center: .zero,radius: 2,kind: .moreSupports)])
        edits.paint([.init(center: .zero,radius: 2,kind: .moreSupports)])
        XCTAssertEqual(edits.stamps.count,1,"The same spot adds nothing")
        edits.paint([.init(center: SIMD3(0.5,0,0),radius: 2,kind: .noSupports)])
        XCTAssertEqual(edits.stamps.map(\.kind),[.noSupports])
        edits.removed = [SIMD3(0,0,0)]; edits.pins = [SIMD3(0,0,0)]
        edits.erase(center: .zero,radius: 2)
        XCTAssertTrue(edits.stamps.isEmpty); XCTAssertTrue(edits.removed.isEmpty)
        XCTAssertEqual(edits.pins.count,1,"Erasing paint leaves placed supports")
    }
    func testPlacedSupportStaysAcrossLevelsAndFollowsThePart() throws {
        var object = try part()
        let local = underside(object,x: 0.37,y: 0.41)
        object.supports?.edits.addPin(local)
        for preset in [SLASupports.Settings.Preset.light,.medium,.heavy] {
            object.supports?.settings = .init(preset: preset)
            object.transform.position = SIMD3(5,-3,12)
            let world = object.transform.matrix*SIMD4(local,1)
            let result = try plan(object)
            XCTAssertTrue(tips(result).contains { simd_distance($0,SIMD3<Double>(Double(world.x),Double(world.y),Double(world.z))) < 0.01 },"\(preset)")
            XCTAssertEqual(result.diagnostics?.rejectedPins,0)
        }
    }
    func testPlacedSupportOnTopFaceIsReportedNotBuilt() throws {
        var object = try part()
        let b = object.mesh.bounds
        object.supports?.edits.addPin(SIMD3((b.minimum.x+b.maximum.x)/2,(b.minimum.y+b.maximum.y)/2,b.maximum.z))
        XCTAssertEqual(try plan(object).diagnostics?.rejectedPins,1)
    }
    func testNoSupportPaintClearsTheAreaAndWarns() throws {
        var object = try part()
        let center = underside(object),radius: Float = 5
        object.supports?.edits.paint([.init(center: center,radius: radius,kind: .noSupports)])
        let result = try plan(object)
        let world = object.transform.matrix*SIMD4(center,1)
        let middle = SIMD3<Double>(Double(world.x),Double(world.y),Double(world.z))
        XCTAssertFalse(tips(result).contains { simd_distance($0,middle) < Double(radius)-0.01 })
        XCTAssertGreaterThan(result.diagnostics?.skippedOverhangArea ?? 0,0)
    }
    func testPlacedSupportWinsInsideNoSupportPaint() throws {
        var object = try part()
        let center = underside(object)
        object.supports?.edits.paint([.init(center: center,radius: 5,kind: .noSupports)])
        object.supports?.edits.addPin(center)
        let world = object.transform.matrix*SIMD4(center,1)
        XCTAssertTrue(try tips(plan(object)).contains { simd_distance($0,SIMD3<Double>(Double(world.x),Double(world.y),Double(world.z))) < 0.01 })
    }
    func testMoreSupportPaintAddsSupportsThere() throws {
        let plain = try part()
        var object = plain
        let center = underside(object),radius: Float = 6
        object.supports?.edits.paint([.init(center: center,radius: radius,kind: .moreSupports)])
        let world = object.transform.matrix*SIMD4(center,1)
        let middle = SIMD3<Double>(Double(world.x),Double(world.y),Double(world.z))
        let inside = { (plan: SLASupports.Plan) in self.tips(plan).filter { simd_distance($0,middle) < Double(radius) }.count }
        XCTAssertGreaterThan(try inside(plan(object)),try inside(plan(plain)))
    }
    func testRemovedSupportStaysGoneAndOthersMostlyHold() throws {
        var object = try part()
        let before = try plan(object)
        let target = before.pillars.first { $0.role == .overhang } ?? before.pillars[before.pillars.count/2]
        let contact = SIMD3(Float(target.x),Float(target.y),Float((target.contactZ ?? target.top)-before.lift))
        let local = try XCTUnwrap(SupportEditing.owner(of: contact,among: [object])).local
        object.supports?.edits.removeSupport(at: local)
        let after = try plan(object)
        XCTAssertFalse(tips(after).contains { simd_distance($0,SIMD3<Double>(contact)) < Double(SupportEdits.removedMarkRadius)*0.99 })
        XCTAssertLessThanOrEqual(after.pillars.count,before.pillars.count+2)
    }
    func testPaintingTheWholePartIsAWarningNotAnError() throws {
        var object = try part()
        let b = object.mesh.bounds
        object.supports?.edits.paint([.init(center: (b.minimum+b.maximum)/2,radius: simd_length(b.maximum-b.minimum),kind: .noSupports)])
        let result = try plan(object)
        XCTAssertTrue(result.pillars.isEmpty)
        XCTAssertNil(try result.mesh())
        XCTAssertGreaterThan(result.diagnostics?.unresolvedStarts ?? 0,0)
        XCTAssertGreaterThan(result.diagnostics?.skippedOverhangArea ?? 0,0)
    }
    func testPlanningIsDeterministicWithEdits() throws {
        var object = try part()
        let center = underside(object)
        object.supports?.edits.paint([.init(center: center,radius: 4,kind: .noSupports)])
        XCTAssertEqual(try plan(object).pillars.map(\.x),try plan(object).pillars.map(\.x))
    }
    func testCacheReplansAfterAnEditButKeepsPlanAfterAMove() throws {
        var cache = SupportPreviewCache()
        var object = try part()
        let settings = object.supports!.settings
        let request = SupportPreviewCache.Request(objects: [object],settings: settings,thickness: 0.05)
        cache.insert(try SupportPreviewCache.build(request))
        object.transform.position.x += 3
        XCTAssertNotNil(cache.entry(for: .init(objects: [object],settings: settings,thickness: 0.05)))
        let center = underside(object)
        object.supports?.edits.addPin(center)
        XCTAssertNil(cache.entry(for: .init(objects: [object],settings: settings,thickness: 0.05)))
    }
    func testSurfacePickReturnsPartCoordinatesAndFacing() throws {
        let object = try part()
        let world = object.worldBounds, x = (world.minimum.x+world.maximum.x)/2, y = (world.minimum.y+world.maximum.y)/2
        let up = try XCTUnwrap(SupportEditing.surface(objects: [object],origin: SIMD3(x,y,-50),direction: SIMD3(0,0,1)))
        XCTAssertTrue(up.facesDown)
        XCTAssertEqual(up.world.z,world.minimum.z,accuracy: 0.001)
        XCTAssertEqual(up.local.z,object.mesh.bounds.minimum.z,accuracy: 0.001)
        let down = try XCTUnwrap(SupportEditing.surface(objects: [object],origin: SIMD3(x,y,500),direction: SIMD3(0,0,-1)))
        XCTAssertFalse(down.facesDown)
        XCTAssertNil(try SupportEditing.surface(objects: [object],origin: SIMD3(x+500,y,500),direction: SIMD3(0,0,-1)))
    }
    func testPillarPickFindsTheSupportAtItsDisplayedPosition() throws {
        let object = try part()
        let result = try plan(object), target = result.pillars[0]
        let shift = SIMD3<Float>(10,20,0), display = shift+SIMD3<Float>(0,0,1)
        let placed = SupportEditing.PlacedPlan(plan: result,storedTranslation: shift,displayTranslation: display)
        let origin = SIMD3(Float(target.x),Float(target.y),0)+display+SIMD3(0,-300,5)
        let hit = try XCTUnwrap(SupportEditing.pillar(in: [placed],origin: origin,direction: SIMD3(0,1,0),tolerance: 0.1))
        XCTAssertEqual(hit.contact.z,Float((target.contactZ ?? target.top)-result.lift),accuracy: 0.001)
        XCTAssertNil(SupportEditing.pillar(in: [placed],origin: origin+SIMD3(500,0,0),direction: SIMD3(0,1,0),tolerance: 0.1))
    }
}

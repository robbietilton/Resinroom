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
    func testRemembersSlowResultsWithoutChangingThePlan() throws {
        var object = try part()
        let first = try plan(object), again = try plan(object)
        XCTAssertEqual(first.pillars.map(\.x),again.pillars.map(\.x))
        let center = underside(object)
        object.supports?.edits.addPin(center)
        let edited = try plan(object)
        // A copy of the mesh has a new identity, so nothing is remembered and everything is computed again.
        var fresh = SceneObject(name: "Copy",mesh: try Mesh(positions: object.mesh.positions,indices: object.mesh.indices))
        fresh.transform = object.transform; fresh.supports = object.supports
        XCTAssertEqual(edited.pillars.map(\.x),try plan(fresh).pillars.map(\.x))
    }
    func testInstantRemoveAndAddMatchWhatWasClicked() throws {
        var object = try part()
        let request = SupportPreviewCache.Request(objects: [object],settings: object.supports!.settings,thickness: 0.05)
        let entry = try SupportPreviewCache.build(request)
        let target = entry.plan.pillars[0]
        let contact = SIMD3(Float(target.x),Float(target.y),Float((target.contactZ ?? target.top)-entry.plan.lift))
        let removed = try XCTUnwrap(SupportEditing.removing(contact: contact,from: entry))
        XCTAssertEqual(removed.pillars.count,entry.plan.pillars.count-1)
        XCTAssertNil(try SupportEditing.removing(contact: contact,from: entry.replacing(plan: removed)),"Already gone")
        XCTAssertNotNil(try entry.replacing(plan: removed).mesh)
        let local = underside(object,x: 0.37,y: 0.41), w = object.transform.matrix*SIMD4(local,1)
        let spot = SIMD3(w.x,w.y,w.z)
        let added = try XCTUnwrap(SupportEditing.adding(contact: spot,to: entry))
        XCTAssertEqual(added.pillars.count,entry.plan.pillars.count+1)
        XCTAssertNil(try SupportEditing.adding(contact: spot,to: entry.replacing(plan: added)),"Already there")
        object.supports?.edits.addPin(local)
        let full = try plan(object)
        XCTAssertTrue(tips(full).contains { simd_distance($0,SIMD3<Double>(spot)) < 0.01 },"The full plan agrees with the instant result")
    }
    func testHandEditKeepsShownSupportsButRotationDoesNot() throws {
        var object = try part()
        let settings = object.supports!.settings
        let entry = try SupportPreviewCache.build(.init(objects: [object],settings: settings,thickness: 0.05))
        let center = underside(object)
        object.supports?.edits.addPin(center)
        XCTAssertNotNil(SupportPreviewCache.carried(entry,to: .init(objects: [object],settings: settings,thickness: 0.05)))
        object.transform.rotation.x = 30
        XCTAssertNil(SupportPreviewCache.carried(entry,to: .init(objects: [object],settings: settings,thickness: 0.05)),"A rotated part's old supports would be wrong")
    }
    func testHandEditsLeaveOtherSupportsWhereTheyAre() throws {
        var object = try part()
        object.transform.rotation.x = 35
        let before = try plan(object), all = tips(before)
        let target = before.pillars.first { $0.role == .overhang } ?? before.pillars[0]
        let contact = SIMD3(Float(target.x),Float(target.y),Float((target.contactZ ?? target.top)-before.lift))
        let local = try XCTUnwrap(SupportEditing.owner(of: contact,among: [object])).local
        object.supports?.edits.removeSupport(at: local)
        let after = tips(try plan(object))
        let lost = all.filter { a in !after.contains { simd_distance(a,$0) < 0.001 } }
        XCTAssertEqual(lost.count,1,"Only the clicked support goes")
        XCTAssertLessThanOrEqual(after.count,all.count)
        object.supports?.edits = .init()
        XCTAssertEqual(tips(try plan(object)),all,"Clearing edits restores the plan")
    }
    func testReportShowsOnlyTheSelectedPartAndNamesTheFlatArea() throws {
        var a = SceneObject(name: "A",mesh: .calibrationBlock()), b = SceneObject(name: "B",mesh: .calibrationBlock())
        a.centerOnPlate(); b.centerOnPlate()
        a.transform.position.x -= 60; b.transform.position.x += 60
        let settings = SLASupports.Settings(preset: .light)
        a.supports = ObjectSupports(enabled: true,settings: settings); b.supports = a.supports
        let entries = try SupportPreviewCache.requests(objects: [a,b],settings: settings,thickness: 0.05).map { try SupportPreviewCache.build($0) }
        XCTAssertEqual(entries.count,2,"Far apart, so planned separately")
        let one = try XCTUnwrap(SupportReport.make(parts: [a.id],entries: entries))
        let both = try XCTUnwrap(SupportReport.make(parts: [a.id,b.id],entries: entries))
        XCTAssertEqual(both.supports,one.supports*2)
        XCTAssertEqual(both.resin,one.resin*2,accuracy: 0.001)
        XCTAssertEqual(one.summary,"\(one.supports) supports · about \(one.resin.formatted(.number.precision(.fractionLength(1)))) ml of support resin")
        XCTAssertTrue(one.warnings.contains("Big flat area may fail to print. Tilt the part."))
        XCTAssertNil(SupportReport.make(parts: [UUID()],entries: entries))
    }
    func testReportSplitsPartsPlannedTogether() throws {
        var a = SceneObject(name: "A",mesh: .calibrationBlock()), b = SceneObject(name: "B",mesh: .calibrationBlock())
        a.centerOnPlate(); b.centerOnPlate()
        let width = a.worldBounds.size.x
        a.transform.position.x -= width/2+1; b.transform.position.x += width/2+1
        let settings = SLASupports.Settings(preset: .light)
        a.supports = ObjectSupports(enabled: true,settings: settings); b.supports = a.supports
        let entries = try SupportPreviewCache.requests(objects: [a,b],settings: settings,thickness: 0.05).map { try SupportPreviewCache.build($0) }
        XCTAssertEqual(entries.count,1,"Close together, so planned as one group")
        let first = try XCTUnwrap(SupportReport.make(parts: [a.id],entries: entries))
        let second = try XCTUnwrap(SupportReport.make(parts: [b.id],entries: entries))
        let both = try XCTUnwrap(SupportReport.make(parts: [a.id,b.id],entries: entries))
        XCTAssertGreaterThan(first.supports,0); XCTAssertGreaterThan(second.supports,0)
        XCTAssertEqual(first.supports+second.supports,both.supports)
        XCTAssertEqual(first.resin+second.resin,both.resin,accuracy: 0.001)
    }
    func testReportWarnsAboutEditsInPlainWords() throws {
        var object = try part()
        let center = underside(object)
        object.supports?.edits.paint([.init(center: center,radius: 5,kind: .noSupports)])
        let entry = try SupportPreviewCache.build(.init(objects: [object],settings: object.supports!.settings,thickness: 0.05))
        let warnings = try XCTUnwrap(SupportReport.make(parts: [object.id],entries: [entry])).warnings
        XCTAssertTrue(warnings.contains { $0.hasPrefix("Your edits left about ") })
    }
    /// Samples across a square 20 mm plane that faces down by `down`, with no supports registered.
    private func uncovered(down: Double, size: Double = 20) throws -> Int {
        let side = sqrt(1-down*down), normal = SIMD3(side,0,-down), along = SIMD3(down,0,side), pitch = 0.5
        let steps = Int(size/pitch)
        var samples: [AdaptiveSurfaceCoverage.Sample] = []
        for u in 0..<steps { for v in 0..<steps {
            samples.append(.init(point: SIMD3(0,Double(u)*pitch,0)+along*Double(v)*pitch,normal: normal,patch: 0,reach: 3))
        } }
        let coverage = try AdaptiveSurfaceCoverage(samples: samples,pitch: pitch,isCancelled: { false })
        return try coverage.unresolvedRegions(overhangDown: cos(45 * .pi/180),minimumArea: 1,isCancelled: { false }).count
    }
    func testOnlyRealOverhangsCountAsUnsupportedAreas() throws {
        XCTAssertEqual(try uncovered(down: 0.26),0,"A wall leaning 15° prints without supports")
        XCTAssertEqual(try uncovered(down: 0.9),1)
        XCTAssertEqual(try uncovered(down: 0.9,size: 0.5),0,"Too small to mention")
    }
    func testLeaningPartDoesNotWarnAboutItsWalls() throws {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.rotation.x = 15; object.centerOnPlate()
        object.supports = ObjectSupports(enabled: true,settings: .init(preset: .light))
        XCTAssertEqual(try plan(object).diagnostics?.unresolvedSurfaceRegions,0)
    }
    func testNoBlankLayerAtTheTop() throws {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        // Height 30.0225 mm is 600.45 layers, so a 601st layer would sample just above the top.
        object.transform.scale = 30.0225/object.mesh.bounds.size.z
        object.dropToPlate()
        let slice = try PlateSlice(objects: [object],thickness: 0.05,supports: nil)
        XCTAssertEqual(slice.count,600)
        XCTAssertGreaterThan(try slice.layer(slice.count-1).litPixels,0)
        // Past the middle of a layer, that layer is kept.
        object.transform.scale = 30.04/object.mesh.bounds.size.z
        object.dropToPlate()
        XCTAssertEqual(try PlateSlice(objects: [object],thickness: 0.05,supports: nil).count,601)
    }
    func testExportDropsBlankLayersAtTheEndOnly() {
        func layer(_ lit: Int) -> EncodedLayer { EncodedLayer(image: Data(),litPixels: lit,bounds: nil,contours: 0) }
        let results = LayerResults(count: 4)
        for (i,lit) in [5,0,5,0].enumerated() { results.set(i,layer(lit)) }
        XCTAssertEqual(results.finished.map(\.litPixels),[5,0,5],"A blank layer in the middle is a real problem to report")
    }
}

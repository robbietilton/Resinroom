import XCTest
import simd
@testable import ResinroomCore

final class SupportEditsTests: XCTestCase {
    /// A box held above the plate, so its whole underside asks for supports.
    private func part(_ edits: SupportEdits = .init(), position: SIMD3<Float> = SIMD3(0,0,10)) throws -> SceneObject {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.position = position
        object.supports = ObjectSupports(enabled: true,settings: .classic(preset: .medium),edits: edits)
        return object
    }
    private func plan(_ object: SceneObject) throws -> SLASupports.Plan {
        try SLASupports.plan([object],settings: object.supports!.settings,thickness: 0.05)
    }
    private func tips(_ plan: SLASupports.Plan) -> [SIMD3<Double>] {
        plan.pillars.map { $0.contactPoint-SIMD3(0,0,plan.lift) }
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
            object.supports?.settings = .classic(preset: preset)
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
        XCTAssertGreaterThanOrEqual(result.diagnostics?.skippedOverhangArea ?? 0,AdaptiveSupportPlanner.smallestGap)
        let skippedPoints = result.diagnostics?.skippedOverhangPoints ?? []
        XCTAssertEqual(skippedPoints.count,1)
        if let first = skippedPoints.first {
            XCTAssertLessThan(simd_distance(first,middle),Double(radius)+1)
        }
    }
    func testSmallSkippedEditPatchDoesNotWarnAndSeparatePatchesEachGetAPoint() throws {
        // Removing a single tip on a dense flat underside leaves a tiny (< smallestGap) skipped patch: no warning.
        var single = try part()
        let before = try plan(single)
        let target = before.pillars.first { $0.role == .overhang } ?? before.pillars[before.pillars.count/2]
        let contact = SIMD3<Float>(target.contactPoint-SIMD3(0,0,before.lift))
        let local = try XCTUnwrap(SupportEditing.owner(of: contact,among: [single])).local
        single.supports?.edits.removeSupport(at: local)
        let afterSingle = try plan(single)
        XCTAssertEqual(afterSingle.diagnostics?.skippedOverhangPoints.count,0)
        XCTAssertEqual(afterSingle.diagnostics?.skippedOverhangArea,0)

        // Painting two separate large no-supports regions produces two distinct warning points.
        var twoSpots = try part()
        twoSpots.transform.scale = 2.0 // 40 mm wide underside so two radius-6 patches stay well separated.
        twoSpots.transform.position = SIMD3(0,0,10)
        let left = underside(twoSpots,x: 0.25,y: 0.5)
        let right = underside(twoSpots,x: 0.75,y: 0.5)
        twoSpots.supports?.edits.paint([
            .init(center: left,radius: 3.5,kind: .noSupports),
            .init(center: right,radius: 3.5,kind: .noSupports),
        ])
        let afterTwo = try plan(twoSpots)
        XCTAssertEqual(afterTwo.diagnostics?.skippedOverhangPoints.count,2)
        if let pts = afterTwo.diagnostics?.skippedOverhangPoints, pts.count == 2 {
            XCTAssertGreaterThan(simd_distance(pts[0],pts[1]),10)
        }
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
        let contact = SIMD3<Float>(target.contactPoint-SIMD3(0,0,before.lift))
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
        XCTAssertFalse(result.diagnostics?.skippedOverhangPoints.isEmpty ?? true)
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
        XCTAssertTrue(up.canTakeSupport)
        XCTAssertEqual(up.world.z,world.minimum.z,accuracy: 0.001)
        XCTAssertEqual(up.local.z,object.mesh.bounds.minimum.z,accuracy: 0.001)
        let down = try XCTUnwrap(SupportEditing.surface(objects: [object],origin: SIMD3(x,y,500),direction: SIMD3(0,0,-1)))
        XCTAssertFalse(down.canTakeSupport)
        XCTAssertNil(try SupportEditing.surface(objects: [object],origin: SIMD3(x+500,y,500),direction: SIMD3(0,0,-1)))
    }
    func testPillarPickFindsTheSupportAtItsDisplayedPosition() throws {
        let object = try part()
        let result = try plan(object), target = result.pillars[0]
        let shift = SIMD3<Float>(10,20,0), display = shift+SIMD3<Float>(0,0,1)
        let placed = SupportEditing.PlacedPlan(plan: result,stored: SupportPlacement(translation: shift),display: SupportPlacement(translation: display))
        let origin = SIMD3(Float(target.x),Float(target.y),0)+display+SIMD3(0,-300,5)
        let hit = try XCTUnwrap(SupportEditing.pillar(in: [placed],origin: origin,direction: SIMD3(0,1,0),tolerance: 0.1))
        XCTAssertEqual(hit.contact.z,Float(target.contactPoint.z-result.lift),accuracy: 0.001)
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
        let contact = SIMD3<Float>(target.contactPoint-SIMD3(0,0,before.lift))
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
        let settings = SLASupports.Settings.classic(preset: .light)
        a.supports = ObjectSupports(enabled: true,settings: settings); b.supports = a.supports
        let entries = try SupportPreviewCache.requests(objects: [a,b],settings: settings,thickness: 0.05).map { try SupportPreviewCache.build($0) }
        XCTAssertEqual(entries.count,2,"Far apart, so planned separately")
        let one = try XCTUnwrap(SupportReport.make(parts: [a.id],entries: entries))
        let both = try XCTUnwrap(SupportReport.make(parts: [a.id,b.id],entries: entries))
        XCTAssertEqual(both.supports,one.supports*2)
        XCTAssertEqual(both.resin,one.resin*2,accuracy: 0.001)
        XCTAssertEqual(one.summary,"\(one.supports) touchpoints · \(one.resin.formatted(.number.precision(.fractionLength(1)))) ml resin")
        let flat = try XCTUnwrap(entries[0].plan.diagnostics)
        XCTAssertGreaterThan(flat.largestFlatStep,SupportReport.largeFlatLayer)
        XCTAssertNotNil(flat.largestFlatPoint)
        XCTAssertNil(SupportReport.make(parts: [UUID()],entries: entries))
    }
    func testReportSplitsPartsPlannedTogether() throws {
        var a = SceneObject(name: "A",mesh: .calibrationBlock()), b = SceneObject(name: "B",mesh: .calibrationBlock())
        a.centerOnPlate(); b.centerOnPlate()
        let width = a.worldBounds.size.x
        a.transform.position.x -= width/2+1; b.transform.position.x += width/2+1
        let settings = SLASupports.Settings.classic(preset: .light)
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
        let b = object.mesh.bounds
        object.supports?.edits.addPin(SIMD3((b.minimum.x+b.maximum.x)/2,(b.minimum.y+b.maximum.y)/2,b.maximum.z))
        let entry = try SupportPreviewCache.build(.init(objects: [object],settings: object.supports!.settings,thickness: 0.05))
        let notices = SupportReport.notices(part: object.id,entries: [entry])
        XCTAssertTrue(notices.contains { $0.title == "Support can't be built" })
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
        object.supports = ObjectSupports(enabled: true,settings: .classic(preset: .light))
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
    // MARK: Leaning tips
    private func tall(rotation: SIMD3<Float> = .zero) -> SceneObject {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.rotation = rotation
        object.centerOnPlate(); object.transform.position.z += 12
        object.supports = ObjectSupports(enabled: true,settings: .classic(preset: .light))
        return object
    }
    /// A point on the +X side wall, halfway up, in the part's own coordinates.
    private func wallPoint(_ object: SceneObject) -> SIMD3<Float> {
        let b = object.mesh.bounds
        return SIMD3(b.maximum.x,(b.minimum.y+b.maximum.y)/2,(b.minimum.z+b.maximum.z)/2)
    }
    private func placed(_ plan: SLASupports.Plan, at object: SceneObject, _ local: SIMD3<Float>) throws -> SLASupports.Pillar {
        let w = object.transform.matrix*SIMD4(local,1), world = SIMD3<Double>(Double(w.x),Double(w.y),Double(w.z))
        return try XCTUnwrap(plan.pillars.first { simd_distance($0.contactPoint-SIMD3(0,0,plan.lift),world) < 0.01 })
    }
    func testSupportCanBePlacedOnASideWall() throws {
        var object = tall()
        let local = wallPoint(object)
        object.supports?.edits.addPin(local)
        let result = try plan(object)
        XCTAssertEqual(result.diagnostics?.rejectedPins,0)
        let pillar = try placed(result,at: object,local), head = try XCTUnwrap(pillar.head)
        let wall = Double(object.worldBounds.maximum.x)
        XCTAssertGreaterThan(pillar.x-(pillar.shaftRadius ?? 0),wall,"The shaft stands clear of the wall")
        XCTAssertEqual(pillar.y,head.contact.y,accuracy: 0.001,"A +X wall leans the tip only in X")
        let axis = simd_normalize(head.contact-head.knee)
        XCTAssertEqual(axis.z,cos(AdaptiveSupportPlanner.maximumTipLean),accuracy: 0.001,"Leans as far as allowed toward a wall")
        XCTAssertLessThan(head.tip.x,wall,"The tip runs slightly into the part")
        XCTAssertEqual(result.diagnostics?.unresolvedStarts,0)
    }
    func testLeaningTipIsInTheSlicesFromKneeToWall() throws {
        var object = tall()
        let local = wallPoint(object)
        object.supports?.edits.addPin(local)
        let result = try plan(object)
        let pillar = try placed(result,at: object,local), head = try XCTUnwrap(pillar.head)
        func covers(_ q: SIMD3<Double>) -> Bool {
            result.discs(at: q.z).contains { hypot($0.x-q.x,$0.y-q.y) <= $0.r+1e-6 }
        }
        for i in 0...20 {
            XCTAssertTrue(covers(head.knee+(head.tip-head.knee)*(Double(i)/20)),"Tip must be solid at step \(i)")
        }
        XCTAssertTrue(covers(SIMD3(pillar.x,pillar.y,pillar.top-0.01)),"Shaft reaches the knee")
        XCTAssertFalse(covers(SIMD3(pillar.x,pillar.y,head.tip.z+0.5)),"Nothing above the tip")
        // The widest slice of the tip spans the ellipse a 45° cut makes: longer along the lean.
        let z = head.knee.z+0.01, discs = result.discs(at: z).filter { abs($0.y-pillar.y) < 0.01 && abs($0.x-pillar.x) < 2 }
        let span = (discs.map { $0.x+$0.r }.max() ?? 0)-(discs.map { $0.x-$0.r }.min() ?? 0)
        XCTAssertEqual(span,2*pillar.tipShoulderRadius(settings: result.settings)/cos(AdaptiveSupportPlanner.maximumTipLean),accuracy: 0.03)
    }
    func testLeaningTipIsInThePreviewMeshAndResinEstimate() throws {
        var object = tall()
        let plain = try plan(object)
        let local = wallPoint(object)
        object.supports?.edits.addPin(local)
        let result = try plan(object)
        let head = try XCTUnwrap(try placed(result,at: object,local).head)
        let mesh = try XCTUnwrap(try result.mesh())
        let end = SIMD3<Float>(head.tip-SIMD3(0,0,result.lift))
        XCTAssertTrue(mesh.positions.contains { simd_distance($0,end) < 0.3 },"Mesh reaches the wall, in plate space")
        XCTAssertGreaterThan(SLASupports.volume(result),SLASupports.volume(plain))
    }
    func testFlatUndersideStaysStraightAndSlopesLeanLess() throws {
        var flat = tall()
        let under = underside(flat)
        flat.supports?.edits.addPin(under)
        XCTAssertNil(try placed(try plan(flat),at: flat,under).head,"Straight up to a surface facing straight down")
        var sloped = tall(rotation: SIMD3(0,20,0))
        let b = sloped.mesh.bounds, bottom = SIMD3((b.minimum.x+b.maximum.x)/2,(b.minimum.y+b.maximum.y)/2,b.minimum.z)
        sloped.supports?.edits.addPin(bottom)
        let head = try XCTUnwrap(try placed(try plan(sloped),at: sloped,bottom).head)
        let axis = simd_normalize(head.contact-head.knee)
        XCTAssertEqual(acos(axis.z)*180 / .pi,20,accuracy: 0.5,"Leans just enough to meet a 20° slope head-on")
    }
    func testLeaningTipFollowsThePartAndFailsCleanlyIfBlocked() throws {
        var object = tall()
        let local = wallPoint(object)
        object.supports?.edits.addPin(local)
        object.transform.rotation.z = 90
        object.centerOnPlate(); object.transform.position.z += 12
        XCTAssertNotNil(try placed(try plan(object),at: object,local).head)
        // Too close to the plate for the tip's shoulder and the pad: no support, and it's reported.
        var low = SceneObject(name: "Block",mesh: .calibrationBlock())
        low.dropToPlate()
        low.supports = ObjectSupports(enabled: true,settings: .classic(preset: .light))
        let b = low.mesh.bounds
        low.supports?.edits.addPin(SIMD3(b.maximum.x,(b.minimum.y+b.maximum.y)/2,b.minimum.z+0.01))
        XCTAssertNoThrow(try plan(low))
    }
    func testInstantAddMatchesFullPlanAndPickFindsTheTip() throws {
        var object = tall()
        let settings = object.supports!.settings
        let entry = try SupportPreviewCache.build(.init(objects: [object],settings: settings,thickness: 0.05))
        let local = wallPoint(object), w = object.transform.matrix*SIMD4(local,1), contact = SIMD3(w.x,w.y,w.z)
        let quick = try XCTUnwrap(SupportEditing.adding(contact: contact,to: entry))
        object.supports?.edits.addPin(local)
        let full = try plan(object)
        let a = try placed(quick,at: object,local), b = try placed(full,at: object,local)
        XCTAssertEqual(a.x,b.x,accuracy: 0.001); XCTAssertEqual(a.top,b.top,accuracy: 0.001)
        let placedPlan = SupportEditing.PlacedPlan(plan: full,stored: SupportPlacement(),display: SupportPlacement())
        let head = try XCTUnwrap(b.head), middle = SIMD3<Float>((head.knee+head.contact)/2-SIMD3(0,0,full.lift))
        let hit = try XCTUnwrap(SupportEditing.pillar(in: [placedPlan],origin: middle+SIMD3(0,-200,0),direction: SIMD3(0,1,0),tolerance: 0.05))
        XCTAssertEqual(simd_distance(hit.contact,contact),0,accuracy: 0.01,"Clicking the leaning tip selects that support")
        XCTAssertNotNil(hit.displayContact)
        let removed = try XCTUnwrap(SupportEditing.removing(contact: contact,from: entry.replacing(plan: quick)))
        XCTAssertEqual(removed.pillars.count,quick.pillars.count-1)
    }
    func testLeaningTipAddsPixelsToTheRealSlice() throws {
        var object = tall()
        let plain = try PlateSlice(objects: [object],thickness: 0.05,supports: nil)
        let local = wallPoint(object)
        object.supports?.edits.addPin(local)
        let edited = try PlateSlice(objects: [object],thickness: 0.05,supports: nil)
        let head = try XCTUnwrap(try placed(try XCTUnwrap(edited.supports),at: object,local).head)
        let layer = Int((((head.knee.z+head.contact.z)/2)/0.05).rounded(.down))
        XCTAssertGreaterThan(try edited.layer(layer).litPixels,try plain.layer(layer).litPixels,"The tip prints beside the wall")
    }
    // MARK: Automatic leaning
    private func automatic(rotation: SIMD3<Float>, preset: SLASupports.Settings.Preset = .light) throws -> (SceneObject,SLASupports.Plan) {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.rotation = rotation; object.centerOnPlate()
        return (object,try SLASupports.plan([object],settings: .classic(preset: preset),thickness: 0.05))
    }
    func testAutomaticSupportsLeanOnSlopesAndStayStraightOnFlats() throws {
        XCTAssertTrue(try automatic(rotation: .zero).1.pillars.allSatisfy { $0.head == nil },"A flat underside needs no bend")
        let tilted = try automatic(rotation: SIMD3(35,0,0)).1
        let leaning = tilted.pillars.filter { $0.head != nil }
        XCTAssertGreaterThan(leaning.count,tilted.pillars.count/2,"A tilted underside leans most tips")
        for pillar in tilted.pillars where pillar.role == .anchor || pillar.role == .reinforcement {
            XCTAssertNil(pillar.head,"Supports carrying the most load stay straight")
        }
    }
    func testAutomaticLeanMeetsTheSlopeWithinTheLimit() throws {
        // Surface-following leans: tips joined to a trunk aim at the trunk instead, and have their own test.
        let leaning = try automatic(rotation: SIMD3(35,0,0)).1.pillars.filter { !$0.joined }.compactMap(\.head)
        for head in leaning {
            let lean = acos(simd_normalize(head.contact-head.knee).z)
            XCTAssertLessThanOrEqual(lean,AdaptiveSupportPlanner.maximumTipLean+1e-6)
            XCTAssertGreaterThanOrEqual(lean,14 * .pi/180,"Only real leans, down to the smallest fallback")
        }
        // This block has two downward faces: its underside, 35° off flat, and a side 55° off flat, capped at 45°.
        let degrees = leaning.map { acos(simd_normalize($0.contact-$0.knee).z)*180 / .pi }
        func count(_ angle: Double) -> Int { degrees.filter { abs($0-angle) < 0.5 }.count }
        XCTAssertGreaterThan(count(35),0,"Underside tips lean by the tilt")
        XCTAssertGreaterThan(count(45),0,"Steeper side tips stop at the limit")
        XCTAssertEqual(count(35)+count(45)+count(30)+count(15),degrees.count,"Every lean is the surface's, the limit, or a fallback")
    }
    func testAutomaticLeaningStaysOutOfThePart() throws {
        for preset in SLASupports.Settings.Preset.allCases {
            let (object,plan) = try automatic(rotation: SIMD3(35,20,0),preset: preset)
            let world = SupportGeometry([object]), lift = plan.lift
            for pillar in plan.pillars {
                guard let head = pillar.head else { continue }
                XCTAssertFalse(world.contains(head.knee-SIMD3(0,0,lift)),"Knee is outside the part")
                XCTAssertFalse(world.contains(SIMD3(pillar.x,pillar.y,(pillar.top+pillar.bottom)/2-lift)),"Shaft is outside the part")
                XCTAssertTrue(world.contains(head.tip-SIMD3(0,0,lift)) || simd_distance(head.tip,head.contact) < 0.11,"Tip ends at or in the surface")
                XCTAssertLessThan(simd_distance(head.contact-SIMD3(0,0,lift),nearestSurfacePoint(world,head.contact-SIMD3(0,0,lift))),0.01)
            }
        }
    }
    private func nearestSurfacePoint(_ world: SupportGeometry, _ p: SIMD3<Double>) -> SIMD3<Double> {
        var best = p, distance = Double.infinity
        for t in world.triangles {
            let n = simd_normalize(simd_cross(t.1-t.0,t.2-t.0)), q = p-n*simd_dot(p-t.0,n)
            let d = simd_distance(p,q)
            if d < distance, simd_dot(simd_cross(t.1-t.0,q-t.0),n) >= -1e-6, simd_dot(simd_cross(t.2-t.1,q-t.1),n) >= -1e-6,
               simd_dot(simd_cross(t.0-t.2,q-t.2),n) >= -1e-6 { best = q; distance = d }
        }
        return best
    }
    func testTiltedPartWithAutomaticLeaningIsStillFullySupported() throws {
        let (_,plan) = try automatic(rotation: SIMD3(35,0,0))
        XCTAssertEqual(plan.diagnostics?.unresolvedStarts,0)
        XCTAssertEqual(plan.diagnostics?.unresolvedSurfaceRegions,0)
        XCTAssertNotNil(try plan.mesh())
    }
    func testRemovingAnAutomaticLeaningSupportTakesOnlyThatOne() throws {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.rotation = SIMD3(35,0,0); object.centerOnPlate()
        object.supports = ObjectSupports(enabled: true,settings: .classic(preset: .light))
        let before = try plan(object), all = tips(before)
        let target = try XCTUnwrap(before.pillars.first { $0.head != nil && $0.role == .overhang })
        let contact = SIMD3<Float>(target.contactPoint-SIMD3(0,0,before.lift))
        let local = try XCTUnwrap(SupportEditing.owner(of: contact,among: [object])).local
        object.supports?.edits.removeSupport(at: local)
        let after = tips(try plan(object))
        XCTAssertEqual(all.filter { a in !after.contains { simd_distance(a,$0) < 0.001 } }.count,1)
        XCTAssertLessThanOrEqual(after.count,all.count)
    }
    func testEveryLevelSupportsASteepWallToTheSameHeight() throws {
        var reach: [Double] = [], counts: [Int] = []
        for preset in SLASupports.Settings.Preset.allCases {
            let (object,plan) = try automatic(rotation: SIMD3(0,30,0),preset: preset)
            let world = SupportGeometry([object])
            let wall = plan.pillars.map { $0.contactPoint-SIMD3(0,0,plan.lift) }.filter { -(world.surfaceNormal(near: $0)?.z ?? -1) < 0.7 }
            reach.append(wall.map(\.z).max() ?? 0); counts.append(wall.count)
            XCTAssertEqual(plan.diagnostics?.unresolvedStarts,0)
        }
        XCTAssertGreaterThan(reach[0],20,"Light goes well up the wall")
        for height in reach { XCTAssertGreaterThanOrEqual(height,reach[0]-2.5,"Thicker levels must reach within a tip's spacing of Light: \(reach)") }
        XCTAssertGreaterThan(counts.min() ?? 0,10,"Every level supports the wall: \(counts)")
    }
    func testNearVerticalFacesDoNotGrowSupports() throws {
        for tilt in [Float(5), Float(25)] {
            let (object,plan) = try automatic(rotation: SIMD3(0,tilt,0))
            let world = SupportGeometry([object])
            let contacts = plan.pillars.map { $0.contactPoint-SIMD3(0,0,plan.lift) }
            let wallContacts = contacts.filter { -(world.surfaceNormal(near: $0)?.z ?? -1) < 0.5 }
            XCTAssertLessThanOrEqual(wallContacts.count,5,"A \(tilt)° exterior wall must stay clean (got \(wallContacts.count))")
        }
    }
    func testAPlacedSupportStillWorksOnANearVerticalFace() throws {
        var object = tall(rotation: SIMD3(0,5,0))
        let local = wallPoint(object)
        object.supports?.edits.addPin(local)
        XCTAssertEqual(try plan(object).diagnostics?.rejectedPins,0)
    }
    // MARK: Island fixes
    private func supportedBlock() -> SceneObject {
        var object = SceneObject(name: "Block", mesh: .calibrationBlock())
        object.centerOnPlate(); object.transform.position.z += 5
        object.supports = ObjectSupports(enabled: true, settings: SLASupports.Settings.classic(preset: .light))
        return object
    }
    func testSameLayerRepairsStayWithTheirOwnCopies() throws {
        var first = supportedBlock(), second = first
        second.id = UUID()
        first.transform.position.y -= 22
        second.transform.position.y += 22
        let z = first.worldBounds.minimum.z + 0.02
        let fixes = SupportEditing.islandFixes([first, second], at: [[1,22,z], [1,-22,z], [4,-22,z], [0,0,z]])
        XCTAssertEqual(fixes.map(\.id), [second.id, first.id, first.id])
        XCTAssertEqual(fixes.first?.local, fixes.dropFirst().first?.local)
    }
    func testIslandFixIsPlacedAsAnAutomaticSupport() throws {
        var object = supportedBlock()
        let underside = SIMD3<Float>(3.3, 2.7, object.worldBounds.minimum.z + 0.02)
        let local = try XCTUnwrap(SupportEditing.islandFix(object, at: underside))
        XCTAssertTrue(object.supports!.edits.addFix(local, partMatrix: object.transform.matrix))
        XCTAssertFalse(object.supports!.edits.hasUserChanges, "The app's own fix isn't something the user changed")
        let plan = try SLASupports.plan([object], settings: object.supports!.settings, thickness: 0.05)
        XCTAssertTrue(plan.pillars.contains { simd_distance(SIMD2($0.contactPoint.x, $0.contactPoint.y), SIMD2(3.3, 2.7)) < 0.01 })
        // Deleted, it stays deleted, and the same island isn't fixed again.
        object.supports!.edits.removeSupport(at: local)
        XCTAssertFalse(object.supports!.edits.addFix(local, partMatrix: object.transform.matrix))
        let after = try SLASupports.plan([object], settings: object.supports!.settings, thickness: 0.05)
        XCTAssertFalse(after.pillars.contains { simd_distance(SIMD2($0.contactPoint.x, $0.contactPoint.y), SIMD2(3.3, 2.7)) < 0.01 })
    }
    func testIslandFixesFollowMovesButNotTurns() throws {
        var object = supportedBlock()
        XCTAssertTrue(object.supports!.edits.addFix([1, 2, -20], partMatrix: object.transform.matrix))
        XCTAssertFalse(object.supports!.edits.addFix([1.5, 2, -20], partMatrix: object.transform.matrix), "One fix per spot")
        object.transform.position.x += 10
        XCTAssertEqual(object.supports!.edits.fixes(for: object.transform.matrix).count, 1)
        object.transform.rotation.x = 30
        XCTAssertTrue(object.supports!.edits.fixes(for: object.transform.matrix).isEmpty, "Turned, the part needs its own fixes")
        XCTAssertTrue(object.supports!.edits.addFix([1, 2, -20], partMatrix: object.transform.matrix))
        XCTAssertEqual(object.supports!.edits.fixes.count, 1, "The old orientation's fixes are dropped")
    }
    func testEditsWithoutFixesStillRead() throws {
        let edits = try JSONDecoder().decode(SupportEdits.self, from: Data(#"{"pins":[[1,2,3]],"removed":[],"stamps":[]}"#.utf8))
        XCTAssertEqual(edits.pins, [[1, 2, 3]]); XCTAssertTrue(edits.fixes.isEmpty)
        var fixed = edits; _ = fixed.addFix([0, 0, 0], partMatrix: matrix_identity_float4x4)
        XCTAssertEqual(try JSONDecoder().decode(SupportEdits.self, from: JSONEncoder().encode(fixed)), fixed)
    }

    // MARK: Suction cups
    /// A box with a sealed floor and open top: walls `wall` thick, hollow from `floor` up.
    private func cupMesh(size w: Float = 30, height h: Float = 30, wall t: Float = 3, floor f: Float = 3) throws -> Mesh {
        let a = w/2, i = a-t
        let p: [SIMD3<Float>] = [[-a,-a,0],[a,-a,0],[a,a,0],[-a,a,0],[-a,-a,h],[a,-a,h],[a,a,h],[-a,a,h],[-i,-i,h],[i,-i,h],[i,i,h],[-i,i,h],[-i,-i,f],[i,-i,f],[i,i,f],[-i,i,f]]
        let t2: [[UInt32]] = [[0,2,1],[0,3,2],[0,1,5],[0,5,4],[1,2,6],[1,6,5],[2,3,7],[2,7,6],[3,0,4],[3,4,7],
            [4,5,9],[4,9,8],[5,6,10],[5,10,9],[6,7,11],[6,11,10],[7,4,8],[7,8,11],
            [8,9,13],[8,13,12],[9,10,14],[9,14,13],[10,11,15],[10,15,14],[11,8,12],[11,12,15],[12,13,14],[12,14,15]]
        return try Mesh(positions: p,indices: t2.flatMap { $0 })
    }
    private func cups(_ mesh: Mesh, rotation: SIMD3<Float> = .zero) throws -> [SuctionCups.Cup] {
        var object = SceneObject(name: "Cup",mesh: mesh)
        object.transform.rotation = rotation; object.centerOnPlate()
        return try AdaptiveSupportAnalysis(objects: [object],thickness: 0.05,isCancelled: { false }).cups
    }
    func testCupOpeningAwayFromThePlateIsFound() throws {
        let found = try cups(try cupMesh())
        XCTAssertEqual(found.count,1)
        XCTAssertGreaterThan(try XCTUnwrap(found.first).peakArea,500)
    }
    func testCupOpeningTowardThePlateIsVented() throws {
        XCTAssertEqual(try cups(try cupMesh(),rotation: SIMD3(180,0,0)).count,0)
    }
    func testTiltedCupIsStillFound() throws {
        XCTAssertEqual(try cups(try cupMesh(),rotation: SIMD3(25,0,0)).count,1)
    }
    func testSolidBlockAndSmallPocketsAreNotCups() throws {
        XCTAssertEqual(try cups(.calibrationBlock()).count,0)
        XCTAssertEqual(try cups(try cupMesh(size: 8,height: 8,wall: 3,floor: 3)).count,0,"A 2 mm pocket is too small to mention")
    }
    func testThroughTubeIsVented() throws {
        // The same box with no floor: open at both ends.
        let a: Float = 15, i: Float = 12, h: Float = 30
        let p: [SIMD3<Float>] = [[-a,-a,0],[a,-a,0],[a,a,0],[-a,a,0],[-a,-a,h],[a,-a,h],[a,a,h],[-a,a,h],[-i,-i,0],[i,-i,0],[i,i,0],[-i,i,0],[-i,-i,h],[i,-i,h],[i,i,h],[-i,i,h]]
        let t: [[UInt32]] = [[0,1,5],[0,5,4],[1,2,6],[1,6,5],[2,3,7],[2,7,6],[3,0,4],[3,4,7],
            [4,5,13],[4,13,12],[5,6,14],[5,14,13],[6,7,15],[6,15,14],[7,4,12],[7,12,15],
            [1,0,8],[1,8,9],[2,1,9],[2,9,10],[3,2,10],[3,10,11],[0,3,11],[0,11,8],
            [9,8,12],[9,12,13],[10,9,13],[10,13,14],[11,10,14],[11,14,15],[8,11,15],[8,15,12]]
        XCTAssertEqual(try cups(try Mesh(positions: p,indices: t.flatMap { $0 })).count,0)
    }
    func testAutoPrepareChoosesAnOrientationThatDoesNotTrapResin() throws {
        var object = SceneObject(name: "Cup",mesh: try cupMesh())
        object.centerOnPlate()
        let asImported = try SLASupports.plan([object],settings: .classic(preset: .light),thickness: 0.05)
        XCTAssertFalse(try XCTUnwrap(asImported.diagnostics).cupPoints.isEmpty,"As imported, this part traps resin")
        let prepared = try AutoPreparer.prepare([object],settings: .classic(preset: .light))
        let diagnostics = try XCTUnwrap(prepared.supports.diagnostics)
        XCTAssertTrue(diagnostics.cupPoints.isEmpty,"Auto-prepare turns it so it drains")
        XCTAssertEqual(diagnostics.unresolvedStarts,0)
    }
    func testShallowDishIsNotACup() throws {
        // A 20 mm square recess 1 mm deep in a surface facing away from the plate: sealed for a few layers, then open.
        XCTAssertEqual(try cups(try cupMesh(size: 30,height: 4,wall: 5,floor: 3)).count,0,"A 1 mm dish barely pulls")
        // Deeper recesses hold enough to matter. (7 mm once lost its walls to a slicing rounding error; see
        // `testSharedEdgeCrossesTheLayerAtOnePoint`.)
        for height: Float in [6,7,8,9] { XCTAssertEqual(try cups(try cupMesh(size: 30,height: height,wall: 5,floor: 3)).count,1,"\(height) mm") }
    }
    func testSharedEdgeCrossesTheLayerAtOnePoint() throws {
        // The cup's 7 mm walls, sliced at a height where the two triangles of a wall used to disagree in the last bits:
        // the wall must be counted once on every row, leaving the inside closed off from the outside.
        var object = SceneObject(name: "Cup",mesh: try cupMesh(size: 30,height: 7,wall: 5,floor: 3)); object.centerOnPlate()
        let slicer = try MeshSlicer(objects: [object]), grid = try SupportAnalysisGrid(objects: [object],pitch: 0.25)
        for z in [60.5*0.05, 65.5*0.05, 70.5*0.05, 75.5*0.05] {
            let voids = grid.mask(segments: slicer.segments(at: z)).map { UInt8($0 == 0 ? 1:0) }
            XCTAssertEqual(try grid.components(voids,isCancelled: { false }).regions.count,2,"z \(z)")
        }
    }
    func testCupIsReportedWithItsLocation() throws {
        var object = SceneObject(name: "Cup",mesh: try cupMesh())
        object.centerOnPlate()
        object.supports = ObjectSupports(enabled: true,settings: .classic(preset: .light))
        let entry = try SupportPreviewCache.build(.init(objects: [object],settings: object.supports!.settings,thickness: 0.05))
        XCTAssertFalse(try XCTUnwrap(entry.plan.diagnostics).cupPoints.isEmpty)
    }
    // MARK: Bundling
    private func bundled(rotation: SIMD3<Float> = SIMD3(35,0,0), preset: SLASupports.Settings.Preset = .medium, x: Float = 0) throws -> (SceneObject,SLASupports.Plan) {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.rotation = rotation; object.centerOnPlate(); object.transform.position.x += x
        var settings = SLASupports.Settings.classic(preset: preset); settings.bundling = true
        settings.spacing = 1.5 // Close enough together for neighbours to share.
        object.supports = ObjectSupports(enabled: true,settings: settings)
        return (object,try SLASupports.plan([object],settings: settings,thickness: 0.05))
    }
    func testTiltedFacesAreSpacedWiderWithoutLeavingGaps() throws {
        for preset in SLASupports.Settings.Preset.allCases {
            var object = SceneObject(name: "Block",mesh: .calibrationBlock())
            object.transform.rotation = SIMD3(45,0,0); object.centerOnPlate()
            let plan = try SLASupports.plan([object],settings: .classic(preset: preset),thickness: 0.05)
            XCTAssertTrue((60...160).contains(plan.pillars.count),"\(preset): \(plan.pillars.count) tips")
            XCTAssertEqual(plan.diagnostics?.unresolvedSurfaceRegions,0,"\(preset)")
            XCTAssertEqual(plan.diagnostics?.unresolvedStarts,0,"\(preset)")
        }
    }
    func testATiltedFaceIsHeldEveryFewMillimetresOfHeight() throws {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.rotation = SIMD3(45,0,0); object.centerOnPlate()
        let plan = try SLASupports.plan([object],settings: .classic(preset: .medium),thickness: 0.05)
        let middle = Double(object.worldBounds.center.y)
        for side in [1.0,-1.0] {
            let heights = plan.pillars.map(\.contactPoint).filter { ($0.y-middle)*side > 0.01 }.map(\.z).sorted()
            XCTAssertGreaterThan(heights.count,10)
            let gap = zip(heights,heights.dropFirst()).map { $1-$0 }.max() ?? 0
            XCTAssertLessThan(gap,3.5,"No more than about 70 layers pass without a new support")
        }
    }
    func testWhereATiltedPartStartsGetsCloserTips() throws {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.rotation = SIMD3(20,10,0); object.centerOnPlate()
        let plan = try SLASupports.plan([object],settings: .classic(preset: .medium),thickness: 0.05)
        XCTAssertGreaterThanOrEqual(plan.pillars.filter { $0.contactPoint.z-plan.lift < 3 }.count,12,"The first 3 mm above the lowest corner")
        let shafts = plan.shafts.filter { !$0.onPart }
        for (i,a) in shafts.enumerated() { for b in shafts[(i+1)...] {
            XCTAssertGreaterThanOrEqual(hypot(a.x-b.x,a.y-b.y),2*plan.settings.pillarRadius,"Their pillars still stand apart")
        } }
        XCTAssertEqual(plan.diagnostics?.unresolvedSurfaceRegions,0)
    }
    func testNoTwoPillarsOverlapAndEveryPillarIsOneWidth() throws {
        for (rotation,preset) in [(SIMD3<Float>(45,0,0),SLASupports.Settings.Preset.light),(SIMD3(20,10,0),.medium),(SIMD3(12,30,0),.heavy)] {
            var object = SceneObject(name: "Block",mesh: .calibrationBlock())
            object.transform.rotation = rotation; object.centerOnPlate()
            let plan = try SLASupports.plan([object],settings: .classic(preset: preset),thickness: 0.05)
            let shafts = plan.shafts.filter { !$0.onPart }
            XCTAssertEqual(Set(shafts.compactMap(\.shaftRadius)),[plan.settings.pillarRadius],"\(preset)")
            let world = SupportGeometry([object])
            for pillar in plan.pillars {
                let p = pillar.contactPoint-SIMD3(0,0,plan.lift)
                let above = world.lowestSurface(aboveX: p.x,y: p.y,z: p.z-0.05)
                XCTAssertTrue(above.map { !$0.facesUp && $0.z-p.z < 0.1 } ?? false,"Every tip meets the underside of the part: \(preset)")
            }
            let tips = plan.pillars.map(\.contactPoint)
            for (i,a) in tips.enumerated() { for b in tips[(i+1)...] { XCTAssertGreaterThanOrEqual(simd_distance(a,b),0.99,"Tips never print as one: \(preset)") } }
            for (i,a) in shafts.enumerated() { for b in shafts[(i+1)...] {
                XCTAssertGreaterThanOrEqual(hypot(a.x-b.x,a.y-b.y),2*plan.settings.pillarRadius,"\(preset) \(rotation)")
            } }
            XCTAssertEqual(plan.diagnostics?.unresolvedSurfaceRegions,0)
        }
    }
    func testNearbyTallSupportsShareTrunksWithoutMovingContacts() throws {
        let (object,plan) = try bundled()
        var separate = object.supports!.settings; separate.bundling = false
        let alone = try SLASupports.plan([object],settings: separate,thickness: 0.05)
        XCTAssertFalse(plan.trunks.isEmpty)
        XCTAssertEqual(plan.pillars.count,alone.pillars.count,"Same number of contacts")
        for (a,b) in zip(plan.pillars,alone.pillars) { XCTAssertLessThan(simd_distance(a.contactPoint,b.contactPoint),1e-6) }
        XCTAssertLessThan(plan.shafts.count,alone.shafts.count)
        XCTAssertLessThan(SLASupports.volume(plan),SLASupports.volume(alone))
        XCTAssertLessThan(alone.trunks.count,plan.trunks.count,"Turned off, pillars are shared only where they would overlap")
        XCTAssertEqual(plan.diagnostics?.unresolvedStarts,0)
        XCTAssertEqual(plan.diagnostics?.unresolvedSurfaceRegions,0)
    }
    /// Traces a Classic joined tip down through any branch rods to the XY axis of the trunk that carries it.
    private func trunkAxis(for p: SLASupports.Pillar, in plan: SLASupports.Plan) -> SIMD2<Double> {
        guard let knee = p.head?.knee else { return SIMD2(p.x, p.y) }
        var cur = knee
        while let rod = plan.branches.first(where: { simd_distance($0.high, cur) < 1e-5 }) {
            cur = rod.low
        }
        return SIMD2(cur.x, cur.y)
    }
    func testBundlesFollowTheRules() throws {
        for preset in SLASupports.Settings.Preset.allCases {
            let (object,plan) = try bundled(preset: preset)
            let world = SupportGeometry([object]), lift = plan.lift
            var members: [SIMD2<Double>: Int] = [:]
            for p in plan.pillars where p.joined {
                XCTAssertTrue(p.role == .overhang || p.role == .stabilization,"Heavily loaded supports stay separate")
                let head = try XCTUnwrap(p.head)
                XCTAssertLessThanOrEqual(acos(simd_normalize(head.contact-head.knee).z),SupportBundler.lean+1e-6,"Tip stays printable")
                XCTAssertFalse(world.contains(head.knee-SIMD3(0,0,lift)),"Junction is outside the part")
                let axis = trunkAxis(for: p, in: plan)
                let key = plan.trunks.first(where: { hypot($0.x-axis.x,$0.y-axis.y) < 1e-5 }).map { SIMD2($0.x,$0.y) } ?? axis
                members[key,default: 0] += 1
            }
            for branch in plan.branches {
                XCTAssertLessThanOrEqual(acos(simd_normalize(branch.high-branch.low).z),SupportBundler.lean+1e-6,"Branch rod stays printable")
            }
            for trunk in plan.trunks {
                let count = try XCTUnwrap(members[SIMD2(trunk.x,trunk.y)],"Every trunk has tips")
                XCTAssertTrue((2...SupportBundler.maximumMembers).contains(count))
                XCTAssertEqual(trunk.bottom,plan.settings.padThickness,"Trunks stand on the pad")
                XCTAssertNil(world.highestSurface(belowX: trunk.x,y: trunk.y,z: trunk.top-lift,radius: 0),"Nothing of the part under a trunk")
                XCTAssertFalse(world.contains(SIMD3(trunk.x,trunk.y,(trunk.top+trunk.bottom)/2-lift)))
                XCTAssertGreaterThan(trunk.shaftRadius ?? 0,plan.settings.pillarRadius*0.8,"Thicker than the tips it carries")
            }
            XCTAssertEqual(members.count,plan.trunks.count)
        }
    }
    func testTipsConnectToTheirTrunkInEverySlice() throws {
        let plan = try bundled().1
        func solid(_ q: SIMD3<Double>) -> Bool { plan.discs(at: q.z).contains { hypot($0.x-q.x,$0.y-q.y) <= $0.r+1e-6 } }
        let p = try XCTUnwrap(plan.pillars.first { $0.joined }), head = try XCTUnwrap(p.head)
        for i in 0...20 { XCTAssertTrue(solid(head.knee+(head.tip-head.knee)*(Double(i)/20)),"Tip at step \(i)") }
        // Trace branch rods (if any) from knee down to the shared trunk, then the trunk down to the pad.
        var cur = head.knee
        while let rod = plan.branches.first(where: { simd_distance($0.high, cur) < 1e-5 }) {
            for i in 0...10 { XCTAssertTrue(solid(rod.low+(rod.high-rod.low)*(Double(i)/10)),"Branch at step \(i)") }
            cur = rod.low
        }
        for z in stride(from: cur.z,to: plan.settings.padThickness,by: -1) { XCTAssertTrue(solid(SIMD3(cur.x,cur.y,z)),"Trunk at \(z)") }
        XCTAssertTrue(try XCTUnwrap(try plan.mesh()).positions.contains { simd_distance($0,SIMD3<Float>(head.tip-SIMD3(0,0,plan.lift))) < 0.5 })
    }
    func testPadSitsUnderTrunksNotJoinedTips() throws {
        let plan = try bundled().1
        for trunk in plan.trunks { XCTAssertTrue(plan.discs(at: 0.5).contains { hypot($0.x-trunk.x,$0.y-trunk.y) <= $0.r }) }
    }
    func testMovingAPartKeepsItsBundlesRelativeToIt() throws {
        let a = try bundled().1, b = try bundled(x: 7.3).1
        XCTAssertEqual(a.trunks.count,b.trunks.count)
        for (p,q) in zip(a.trunks,b.trunks) { XCTAssertEqual(q.x-p.x,7.3,accuracy: 1e-3) }
    }
    func testRemovingATipLeavesOtherTipsAndTrunks() throws {
        var (object,before) = try bundled()
        let target = try XCTUnwrap(before.pillars.first { $0.joined })
        let contact = SIMD3<Float>(target.contactPoint-SIMD3(0,0,before.lift))
        let local = try XCTUnwrap(SupportEditing.owner(of: contact,among: [object])).local
        object.supports?.edits.removeSupport(at: local)
        let after = try plan(object)
        let tipsBefore = tips(before), tipsAfter = tips(after)
        XCTAssertEqual(tipsBefore.filter { a in !tipsAfter.contains { simd_distance(a,$0) < 0.001 } }.count,1,"Only the clicked one goes")
        XCTAssertLessThanOrEqual(tipsAfter.count,tipsBefore.count)
        object.supports?.edits = .init()
        XCTAssertEqual(tips(try plan(object)),tipsBefore,"Clearing edits restores the plan")
        XCTAssertEqual(try plan(object).trunks.count,before.trunks.count)
    }
    func testInstantRemoveDropsAnEmptyTrunk() throws {
        let (object,_) = try bundled()
        let entry = try SupportPreviewCache.build(.init(objects: [object],settings: object.supports!.settings,thickness: 0.05))
        var current = entry.plan
        let trunk = try XCTUnwrap(current.trunks.first)
        let group = current.pillars.filter { $0.joined && hypot(trunkAxis(for: $0, in: current).x - trunk.x, trunkAxis(for: $0, in: current).y - trunk.y) < 1e-5 }
        XCTAssertGreaterThanOrEqual(group.count, 2)
        let start = current.trunks.count
        for (i,member) in group.enumerated() {
            let contact = SIMD3<Float>(member.contactPoint-SIMD3(0,0,current.lift))
            current = try XCTUnwrap(SupportEditing.removing(contact: contact,from: entry.replacing(plan: current)))
            XCTAssertEqual(current.trunks.count,i == group.count-1 ? start-1:start)
        }
        XCTAssertNotNil(try current.mesh())
    }
    func testAPlacedSupportKeepsItsOwnShaft() throws {
        var (object,_) = try bundled()
        let b = object.mesh.bounds, local = SIMD3((b.minimum.x+b.maximum.x)/2,(b.minimum.y+b.maximum.y)/2,b.minimum.z)
        object.supports?.edits.addPin(local)
        XCTAssertFalse(try placed(try plan(object),at: object,local).joined)
    }
    func testBundlesAreDeterministicAndOldSettingsStillDecode() throws {
        XCTAssertEqual(try bundled().1.trunks.map(\.x),try bundled().1.trunks.map(\.x))
        let data = Data(#"{"spacing":3}"#.utf8)
        XCTAssertTrue(try JSONDecoder().decode(SLASupports.Settings.self,from: data).bundling)
        var off = SLASupports.Settings.classic(preset: .light); off.bundling = false
        XCTAssertEqual(off.preset,.light,"Turning it off doesn't make the level Custom")
    }
    // MARK: Holes
    private func holed(_ mesh: Mesh, _ hole: PartAdjustments.Hole) -> SceneObject {
        var object = SceneObject(name: "Part",mesh: mesh)
        object.centerOnPlate()
        object.adjustments.holes = .init(); object.adjustments.holes?.items = [hole]
        return object
    }
    func testHoleRemovesMaterialOnlyInsideThePart() throws {
        let block = Mesh.calibrationBlock(), b = block.bounds
        let center = SIMD3((b.minimum.x+b.maximum.x)/2,(b.minimum.y+b.maximum.y)/2,b.maximum.z)
        let plain = SceneObject(name: "Part",mesh: block)
        var solid = plain; solid.centerOnPlate()
        let object = holed(block,.init(point: center,axis: SIMD3(0,0,-1),diameter: 6))
        let layer = 200
        let lit = try PlateSlice(objects: [solid],thickness: 0.05,supports: nil).layer(layer).litPixels
        let cut = try PlateSlice(objects: [object],thickness: 0.05,supports: nil)
        let holedLit = try cut.layer(layer).litPixels
        XCTAssertLessThan(holedLit,lit,"The hole removes material")
        let pixelArea = Double(BuildPlate.size.x)/1664*Double(BuildPlate.size.y)/640
        XCTAssertEqual(Double(lit-holedLit)*pixelArea,Double.pi*9,accuracy: 3,"About the area of a 6 mm circle")
        XCTAssertEqual(cut.count,try PlateSlice(objects: [solid],thickness: 0.05,supports: nil).count,"A hole doesn't change the height")
    }
    func testHoleVentsACup() throws {
        let mesh = try cupMesh()
        var object = SceneObject(name: "Cup",mesh: mesh)
        object.centerOnPlate()
        let analysis = { (o: SceneObject) in try AdaptiveSupportAnalysis(objects: [o],thickness: 0.05,isCancelled: { false }).cups.count }
        XCTAssertEqual(try analysis(object),1)
        // Through the floor, the pocket's lowest point.
        object.adjustments.holes = .init()
        object.adjustments.holes?.items = [.init(point: SIMD3(0,0,mesh.bounds.minimum.z),axis: SIMD3(0,0,1),diameter: 4)]
        XCTAssertEqual(try analysis(object),0)
        object.adjustments.holes?.enabled = false
        XCTAssertEqual(try analysis(object),1,"Turning the step off brings the original back")
    }
    func testSupportsAvoidAHoleAndFollowIt() throws {
        let block = Mesh.calibrationBlock(), b = block.bounds
        let center = SIMD3((b.minimum.x+b.maximum.x)/2,(b.minimum.y+b.maximum.y)/2,b.minimum.z)
        var object = holed(block,.init(point: center,axis: SIMD3(0,0,1),diameter: 8))
        object.supports = ObjectSupports(enabled: true,settings: .classic(preset: .heavy))
        let plan = try SLASupports.plan([object],settings: object.supports!.settings,thickness: 0.05)
        let cylinder = try XCTUnwrap(object.holeCylinders().first)
        for tip in tips(plan) {
            XCTAssertGreaterThan(hypot(tip.x-Double(cylinder.start.x),tip.y-Double(cylinder.start.y)),Double(cylinder.radius),"No support inside the hole")
        }
        XCTAssertEqual(try plan.mesh() != nil,true)
    }
    func testHoleGoesThroughTheWallAndStopsAtTheOpenSpace() throws {
        let mesh = try cupMesh(wall: 3,floor: 4)
        let object = holed(mesh,.init(point: SIMD3(0,0,mesh.bounds.minimum.z),axis: SIMD3(0,0,1),diameter: 3))
        let c = try XCTUnwrap(object.holeCylinders().first)
        XCTAssertEqual(simd_distance(c.start,c.end),5,accuracy: 0.01,"4 mm floor plus 1 mm margin")
        XCTAssertEqual(simd_distance(c.start,c.opening),4,accuracy: 0.01,"Its wall is drawn only through the floor")
    }
    func testAdjustmentsSaveAndCacheProperly() throws {
        var object = SceneObject(name: "Part",mesh: .calibrationBlock())
        object.adjustments.hollow = .init()
        object.adjustments.holes = .init(); object.adjustments.holes?.items = [.init(point: .zero,axis: SIMD3(0,0,1),diameter: 3)]
        let back = try JSONDecoder().decode(SceneObject.self,from: JSONEncoder().encode(object))
        XCTAssertEqual(back.adjustments,object.adjustments)
        var cached = SupportPreviewCache(), part = try part()
        let s = part.supports!.settings
        cached.insert(try SupportPreviewCache.build(.init(objects: [part],settings: s,thickness: 0.05)))
        XCTAssertNotNil(cached.entry(for: .init(objects: [part],settings: s,thickness: 0.05)))
        part.adjustments.holes = .init()
        XCTAssertNil(cached.entry(for: .init(objects: [part],settings: s,thickness: 0.05)),"Adjustments replan")
    }
    // MARK: Hollow
    private func hollowed(_ mesh: Mesh = .calibrationBlock(), wall: Float = 3) throws -> SceneObject {
        var object = SceneObject(name: "Part",mesh: mesh)
        object.centerOnPlate()
        object.adjustments.hollow = .init(); object.adjustments.hollow?.wall = wall
        object.resolvedShell = .init(wall: wall,mesh: try HollowShell.build(mesh,wall: wall))
        return object
    }
    func testNoSupportsInsideTheHollowUnlessAskedFor() throws {
        var object = try hollowed()
        object.supports = ObjectSupports(enabled: true,settings: .classic(preset: .medium))
        let floor = Double(object.worldBounds.minimum.z)
        func inside(_ plan: SLASupports.Plan) -> Int { tips(plan).filter { $0.z > floor+1 }.count }
        let sealed = try plan(object)
        XCTAssertEqual(inside(sealed),0,"No tips on the cavity's ceiling")
        XCTAssertFalse(sealed.pillars.isEmpty,"The underside is still supported")
        XCTAssertTrue((sealed.diagnostics?.unresolvedSurfacePoints ?? []).allSatisfy { $0.z < floor+1 },"The cavity isn't reported")
        object.supports?.settings.insideHollow = true
        XCTAssertGreaterThan(inside(try plan(object)),0,"Asked for: the ceiling gets tips")
    }
    func testHollowLeavesAWallOfTheRightThickness() throws {
        let object = try hollowed()
        let shell = try XCTUnwrap(object.resolvedShell?.mesh)
        let outer = object.mesh.bounds, inner = shell.bounds
        for axis in 0..<3 {
            XCTAssertEqual(inner.minimum[axis]-outer.minimum[axis],3,accuracy: 0.4)
            XCTAssertEqual(outer.maximum[axis]-inner.maximum[axis],3,accuracy: 0.4)
        }
        let world = SupportGeometry([object]), c = object.worldBounds.center
        let middle = SIMD3<Double>(Double(c.x),Double(c.y),Double(c.z))
        XCTAssertFalse(world.contains(middle),"The middle is empty")
        XCTAssertTrue(world.contains(SIMD3(middle.x,middle.y,Double(object.worldBounds.minimum.z)+1.5)),"The wall is solid")
    }
    func testHollowUsesLessResinInEveryLayer() throws {
        let object = try hollowed()
        var solid = object; solid.adjustments.hollow = nil; solid.resolvedShell = nil
        let a = try PlateSlice(objects: [object],thickness: 0.05,supports: nil), b = try PlateSlice(objects: [solid],thickness: 0.05,supports: nil)
        let middle = a.count/2
        let hollowLit = try a.layer(middle).litPixels, solidLit = try b.layer(middle).litPixels
        // A 30 x 20 mm section with a 3 mm wall leaves (24 x 14)/(30 x 20) open.
        XCTAssertEqual(Double(hollowLit)/Double(solidLit),1-24.0*14/(30*20),accuracy: 0.04)
        XCTAssertEqual(try a.layer(5).litPixels,try b.layer(5).litPixels,accuracy: 5,"The floor stays solid")
    }
    func testOneMillimetreWallPrintsOneMillimetreThick() throws {
        let object = try hollowed(wall: 1)
        var solid = object; solid.adjustments.hollow = nil; solid.resolvedShell = nil
        // Hard edges at 20 µm, finer than the printer, so the count is the shape and not edge pixels.
        let raster = PlateRaster(width: 4000, height: 2000, pitchX: 0.02, pitchY: 0.02)
        func lit(_ o: SceneObject) throws -> Double {
            Double(try MeshSlicer(objects: [o]).layer(400, thickness: 0.05, raster: raster).litPixels)
        }
        // A 1 mm wall around a 30 x 20 mm section leaves 28 x 18 open; 1.1 mm would leave 27.8 x 17.8.
        XCTAssertEqual(try lit(object)/lit(solid),1-28.0*18/(30*20),accuracy: 0.003)
    }
    func testHollowPendingStopsSlicingAndTurningOffRestoresIt() throws {
        var object = SceneObject(name: "Part",mesh: .calibrationBlock())
        object.centerOnPlate()
        object.adjustments.hollow = .init()
        XCTAssertTrue(object.hollowIsPending)
        XCTAssertThrowsError(try PlateSlice(objects: [object],thickness: 0.05,supports: nil))
        object.adjustments.hollow?.enabled = false
        XCTAssertFalse(object.hollowIsPending)
        XCTAssertNoThrow(try PlateSlice(objects: [object],thickness: 0.05,supports: nil))
    }
    func testTooThinToHollowGivesNoShell() throws {
        XCTAssertNil(try HollowShell.build(.calibrationBlock(),wall: 11))
    }
    func testClosedHollowIsACupUntilItHasAHoleAtTheBottom() throws {
        var object = try hollowed()
        func cups(_ o: SceneObject) throws -> Int { try AdaptiveSupportAnalysis(objects: [o],thickness: 0.05,isCancelled: { false }).cups.count }
        XCTAssertEqual(try cups(object),1)
        let b = object.mesh.bounds
        object.adjustments.holes = .init()
        object.adjustments.holes?.items = [.init(point: SIMD3((b.minimum.x+b.maximum.x)/2,(b.minimum.y+b.maximum.y)/2,b.minimum.z),axis: SIMD3(0,0,1),diameter: 4)]
        XCTAssertEqual(try cups(object),0)
    }
    func testNoSupportStandsWhereADrainHoleIsCut() throws {
        var object = try hollowed()
        object.transform.position.z += 8
        object.supports = ObjectSupports(enabled: true,settings: .classic(preset: .light))
        object.supports?.settings.insideHollow = true
        // Holes through the floor of the cavity, right where its ceiling supports would otherwise stand.
        let b = object.mesh.bounds
        object.adjustments.holes = .init(); object.adjustments.holes?.enabled = true
        object.adjustments.holes?.items = [-6.0,0,6].map { x in
            .init(point: SIMD3(Float(x),(b.minimum.y+b.maximum.y)/2,b.minimum.z),axis: SIMD3(0,0,1),diameter: 4)
        }
        let plan = try SLASupports.plan([object],settings: object.supports!.settings,thickness: 0.05)
        let world = SupportGeometry([object])
        XCTAssertFalse(world.holes.isEmpty)
        XCTAssertFalse(plan.pillars.contains { $0.onPart && world.inHole(SIMD3($0.x,$0.y,$0.bottom-plan.lift)) },"Nothing stands in a hole")
        XCTAssertTrue(plan.pillars.contains { $0.onPart },"The cavity ceiling is still held from the floor")
        XCTAssertEqual(plan.diagnostics?.unresolvedStarts,0)
    }
    func testInsideHollowSupportsTheCavityFromItsFloor() throws {
        var object = try hollowed()
        object.transform.position.z += 8
        object.supports = ObjectSupports(enabled: true,settings: .classic(preset: .light))
        object.supports?.settings.insideHollow = true
        let plan = try SLASupports.plan([object],settings: object.supports!.settings,thickness: 0.05)
        let top = Double(object.worldBounds.maximum.z)
        let insideCeiling = tips(plan).filter { abs($0.z-(top-3)) < 0.6 }
        XCTAssertFalse(insideCeiling.isEmpty,"The cavity's ceiling gets supports")
        XCTAssertTrue(plan.pillars.contains { $0.onPart },"They stand on the cavity floor")
        XCTAssertEqual(plan.diagnostics?.unresolvedStarts,0)
    }
    // MARK: Painting side walls
    private func paintedWall(angle: Float, preset: SLASupports.Settings.Preset) throws -> (added: Int, plan: SLASupports.Plan, world: SIMD3<Double>) {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.transform.rotation = SIMD3(0,angle,0); object.centerOnPlate(); object.transform.position.z += 12
        object.supports = ObjectSupports(enabled: true,settings: .classic(preset: preset))
        let before = try plan(object)
        let local = wallPoint(object), w = object.transform.matrix*SIMD4(local,1)
        let center = SIMD3<Double>(Double(w.x),Double(w.y),Double(w.z))
        let inside = { (p: SLASupports.Plan) in self.tips(p).filter { simd_distance($0,center) < 8 }.count }
        object.supports?.edits.paint([.init(center: local,radius: 8,kind: .moreSupports)])
        let after = try plan(object)
        return (inside(after)-inside(before),after,center)
    }
    func testPaintingMoreOnAVerticalSideAddsLeaningSupports() throws {
        for preset in SLASupports.Settings.Preset.allCases {
            let result = try paintedWall(angle: 0,preset: preset)
            XCTAssertGreaterThan(result.added,0,"\(preset)")
            XCTAssertEqual(result.plan.diagnostics?.unresolvedStarts,0)
            let onWall = result.plan.pillars.filter { simd_distance($0.contactPoint-SIMD3(0,0,result.plan.lift),result.world) < 8 }
            XCTAssertTrue(onWall.allSatisfy { $0.head != nil },"A side wall needs a leaning tip")
        }
    }
    func testPaintingMoreOnANearVerticalSideAddsSupports() throws {
        XCTAssertGreaterThan(try paintedWall(angle: 5,preset: .light).added,0)
    }
    func testUnpaintedSidesStillGetNone() throws {
        var object = SceneObject(name: "Block",mesh: .calibrationBlock())
        object.centerOnPlate(); object.transform.position.z += 12
        let plan = try SLASupports.plan([object],settings: .classic(preset: .light),thickness: 0.05)
        let bottom = Double(object.worldBounds.minimum.z)
        XCTAssertTrue(tips(plan).allSatisfy { abs($0.z-bottom) < 0.01 },"Only the underside")
    }
    // MARK: One pad
    func testPadIsOneSlabUnderSharedTrunks() throws {
        for preset in SLASupports.Settings.Preset.allCases {
            let (_,plan) = try bundled(preset: preset)
            XCTAssertFalse(plan.trunks.isEmpty)
            XCTAssertEqual(plan.pad?.pieces.count,1,"\(preset): one pad, not separate feet")
        }
    }
    func testRaisedPartKeepsOnePad() throws {
        for preset in SLASupports.Settings.Preset.allCases {
            var object = SceneObject(name: "Block",mesh: .calibrationBlock())
            object.centerOnPlate(); object.transform.position.z += 20
            var settings = SLASupports.Settings.classic(preset: preset); settings.bundling = true
            let plan = try SLASupports.plan([object],settings: settings,thickness: 0.05)
            XCTAssertFalse(plan.trunks.isEmpty)
            XCTAssertEqual(plan.pad?.pieces.count,1,"\(preset)")
        }
    }
    func testDistantPadPiecesStaySeparate() throws {
        func pieces(_ centers: [SIMD2<Double>]) throws -> Int {
            try SupportRaft.layout(centers: centers,radius: 3,height: 1,pillarRadius: 0.5,beveled: true).pieces.count
        }
        XCTAssertEqual(try pieces([SIMD2(0,0),SIMD2(9,0)]),1,"A short gap is filled in")
        XCTAssertEqual(try pieces([SIMD2(0,0),SIMD2(5.8,0)]),1,"Discs that barely touch become one slab")
        XCTAssertEqual(try pieces([SIMD2(0,0),SIMD2(60,0)]),2,"Parts far apart keep their own pads")
    }
}

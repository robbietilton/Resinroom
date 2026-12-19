import XCTest
import simd
@testable import ResinroomCore

final class AdaptiveSupportTests: XCTestCase {
    private let settings=SLASupports.Settings.classic(preset:.medium)
    private func box(_ size:SIMD3<Float>,at offset:SIMD3<Float> = .zero) throws -> SceneObject {
        let block=Mesh.calibrationBlock()
        return SceneObject(name:"Box",mesh:try Mesh(positions:block.positions.map { SIMD3($0.x*size.x/30,$0.y*size.y/20,$0.z*size.z/40)+offset },indices:block.indices))
    }
    func testIndexedWeldMatchesIndependentCornerWalkAcrossMeshes() throws {
        let mesh = try Mesh(positions: [[0,0,0], [5,0,0], [5,3,0], [0,3,0], [0.00001,0,0]],
                            indices: [2,0,1, 2,3,4])
        var a = SceneObject(name: "A", mesh: mesh)
        a.transform.rotation = [31,12,6]
        a.transform.scale = 0.5
        var b = SceneObject(name: "B", mesh: mesh)
        b.transform = a.transform
        b.transform.position = [0,0,2]
        let parts = [a,b,a]
        let welded = try SupportGeometry.weldedCorners(parts, isCancelled: { false })
        var numbers: [SIMD3<Int64>: Int32] = [:], expected = [Int32]()
        for part in parts {
            for index in part.mesh.indices {
                let p = part.transform.matrix * SIMD4(part.mesh.positions[Int(index)], 1)
                let key = SupportGeometry.weldKey(SIMD3(Double(p.x), Double(p.y), Double(p.z)))
                if numbers[key] == nil { numbers[key] = Int32(numbers.count) }
                expected.append(numbers[key]!)
            }
        }
        XCTAssertEqual(welded.ids, expected)
        XCTAssertEqual(welded.vertexCount, numbers.count)
        XCTAssertEqual(try SupportGeometry.weldedCorners([a], isCancelled: { false }).ids, [0,1,2,0,3,1])
    }

    func testWeldedMinimumEdgeUsesLastEndpointsAcrossRowThreshold() throws {
        // Both edges weld to the same pair, but only one is long enough to hold a row.
        let mesh = try Mesh(positions: [[0,0,0], [4.20001,0,0], [2,1,0], [4.19999,0,0], [2,-1,0]],
                            indices: [0,1,2, 3,0,4])
        let parts = [SceneObject(name: "Rim", mesh: mesh)]
        let welded = try SupportGeometry.weldedCorners(parts, isCancelled: { false })
        let minima = SupportGeometry.localMinima(.init(parts), welded: welded, minimumEdgeLength: 4.2)
        XCTAssertTrue(minima.edges.isEmpty)
        XCTAssertEqual(minima.points.count, 4)
    }

    func testWarmPresetAndChangedPoseMatchFreshPlans() throws {
        var a = try box([15,10,8]), b = try box([15,10,8])
        a.transform.position.x = -8
        b.transform.position.x = 8
        let medium = SLASupports.Settings(preset: .medium)
        _ = try SLASupports.plan([a,b], settings: .init(preset: .light), thickness: 0.05)
        let unchanged = try SLASupports.plan([a,b], settings: medium, thickness: 0.05)
        var tilted = b
        tilted.transform.rotation.x = 24
        tilted.dropToPlate()
        let moved = try SLASupports.plan([a,tilted], settings: medium, thickness: 0.05)
        for (part, warm) in [(b, unchanged), (tilted, moved)] {
            // Fresh geometry identities, same object IDs and order.
            let fresh = try Project.read(Project(objects: [a,part]).data()).objects
            let cold = try SLASupports.plan(fresh, settings: medium, thickness: 0.05)
            XCTAssertFalse(warm.pillars.isEmpty)
            XCTAssertEqual(warm.pillars, cold.pillars)
            XCTAssertEqual(warm.braces, cold.braces)
            XCTAssertEqual(warm.frustums(), cold.frustums())
            XCTAssertEqual(warm.diagnostics?.unresolvedPoints, cold.diagnostics?.unresolvedPoints)
            XCTAssertEqual(warm.diagnostics?.cupPoints, cold.diagnostics?.cupPoints)
        }
    }
    func testSettingsRoundTrip() throws {
        // Files don't store a structure: whatever was saved comes back as Lattice, the only one the app uses.
        let lattice=SLASupports.Settings(preset:.medium)
        XCTAssertEqual(try JSONDecoder().decode(SLASupports.Settings.self,from:JSONEncoder().encode(lattice)),lattice)
        XCTAssertEqual(try JSONDecoder().decode(SLASupports.Settings.self,from:JSONEncoder().encode(settings)).structure,.lattice)
        XCTAssertEqual(lattice.preset,.medium)
    }
    func testPerContactProfileDrivesSliceMeshAndVolume() throws {
        var p=SLASupports.Pillar(x:0,y:0,top:12,bottom:2,onPart:true)
        p.tipRadius=0.12;p.shaftRadius=0.7;p.role = .anchor
        let plan=SLASupports.Plan(settings:settings,lift:0,pillars:[p])
        XCTAssertEqual(plan.discs(at:2).first?.r,0.12)
        XCTAssertEqual(plan.discs(at:12).first?.r,0.12)
        XCTAssertEqual(plan.discs(at:7).first?.r,0.7)
        let mesh=try XCTUnwrap(plan.mesh(sides:32))
        for section in p.sections(settings:settings) {
            XCTAssertTrue(mesh.positions.contains { abs(Double($0.z)-section.z)<1e-5 && abs(hypot(Double($0.x),Double($0.y))-section.radius)<1e-5 })
        }
        var integrated=0.0
        for i in 0..<10_000 {
            let r=try XCTUnwrap(p.radius(at:2+(Double(i)+0.5)*0.001,settings:settings))
            integrated += Double.pi*r*r*0.001/1000
        }
        XCTAssertEqual(SLASupports.volume(plan),integrated,accuracy:1e-8)
    }
    func testFlatPlateHasOneEssentialStartWithALargerTip() throws {
        let object=try box([20,12,2])
        let plan=try SLASupports.plan([object],settings:settings,thickness:0.1)
        XCTAssertEqual(plan.pillars.filter {$0.role == .anchor}.count,1)
        XCTAssertTrue(plan.pillars.contains {$0.role == .stabilization})
        XCTAssertTrue(plan.pillars.contains {$0.role == .overhang})
        // The start's tip is a size larger; every other tip is the set size.
        XCTAssertEqual(Set(plan.pillars.filter {$0.role == .anchor}.map {$0.tipRadius!}),[settings.tipRadius*AdaptiveSupportPlanner.startTipScale])
        XCTAssertEqual(Set(plan.pillars.filter {$0.role != .anchor}.map {$0.tipRadius!}),[settings.tipRadius])
        XCTAssertEqual(plan.diagnostics?.unresolvedStarts,0)
        XCTAssertEqual(plan.diagnostics?.unresolvedSurfaceRegions,0)
        XCTAssertTrue(plan.pillars.allSatisfy { $0.top > $0.contactZ! && $0.shaftRadius!<=settings.pillarRadius })
        XCTAssertNotNil(try plan.mesh())
    }
    func testSurfaceRetessellationDoesNotChangePlanarCoverage() throws {
        let original=try box([16,10,2]),m=original.mesh
        var positions:[SIMD3<Float>]=[],indices:[UInt32]=[]
        for i in stride(from:0,to:m.indices.count,by:3) {
            let a=m.positions[Int(m.indices[i])],b=m.positions[Int(m.indices[i+1])],c=m.positions[Int(m.indices[i+2])]
            let ab=(a+b)/2,bc=(b+c)/2,ca=(c+a)/2
            let triangles = i == 0 ? [[a,ab,ca],[ab,b,bc],[ca,bc,c],[ab,bc,ca]]:[[a,b,c]]
            for tri in triangles {
                let start=UInt32(positions.count);positions += tri;indices += [start,start+1,start+2]
            }
        }
        let dense=SceneObject(name:"Dense",mesh:try Mesh(positions:positions,indices:indices))
        let first=try SLASupports.plan([original],settings:settings,thickness:0.1)
        let second=try SLASupports.plan([dense],settings:settings,thickness:0.1)
        XCTAssertEqual(first.pillars,second.pillars)
    }
    func testUpperStartOverThePartIsReportedNotHeldFromThePart() throws {
        // Only the lower piece's top is under it: no support may stand there, so the start is left for the user.
        let objects=[try box([10,10,2]),try box([4,4,1],at:[0,0,8])]
        let plan=try SLASupports.plan(objects,settings:settings,thickness:0.1)
        XCTAssertFalse(plan.pillars.contains(where:\.onPart))
        XCTAssertEqual(plan.diagnostics?.unresolvedStarts,1)
    }
    func testTwoRecessedStartsOnOneLayerCanReachPastALip() throws {
        // The lower shelf blocks a straight shaft and the usual 2.5 mm cone.
        // A longer leaning tip can reach the start without touching the shelf.
        var recipe = SLASupports.Settings(preset: .medium)
        recipe.onPart = false
        let objects = try [-11, 11].flatMap { (x: Float) in
            [try box([3.6,3.6,2], at: [x,0,0]), try box([1,1,1], at: [x,0,6])]
        }
        let plan = try SLASupports.plan(objects, settings: recipe, thickness: 0.05)
        XCTAssertFalse(plan.pillars.contains(where: \.onPart))
        let upper = plan.pillars.filter { abs($0.contactPoint.z - plan.lift - 6) < 0.01 }
        for x in [-11.0, 11.0] {
            let head = try XCTUnwrap(upper.first { abs($0.contactPoint.x - x) < 0.01 }?.head)
            XCTAssertLessThanOrEqual(acos(simd_normalize(head.contact - head.knee).z), AdaptiveSupportPlanner.maximumTipLean + 1e-6)
        }
        let plate = try PlateSlice(objects: objects, thickness: 0.05, supports: recipe, planned: plan)
        let first = Int(((6 + plate.lift) / plate.thickness).rounded())
        let starts = try IslandAnalysis.inspect(plate.layer(first), previous: plate.layer(first - 1))
        XCTAssertEqual(starts.count, 0)
    }
    func testLowPointsSeparatedByALaterBridgeEachGetAnAnchor() throws {
        // The two feet are close enough to cluster but don't meet until z = 4.3.
        let feet = [try box([0.4, 0.4, 0.3], at: [-0.6,0,4]),
                    try box([0.4, 0.4, 0.25], at: [0.6,0,4.05])]
        let bridge = try box([1.6, 0.4, 1], at: [0,0,4.3])
        let plan = try SLASupports.plan(feet + [bridge], settings: settings, thickness: 0.05)
        for foot in feet {
            let target = SIMD3<Double>(Double(foot.worldBounds.center.x), 0, Double(foot.worldBounds.minimum.z) + plan.lift)
            XCTAssertTrue(plan.pillars.contains { $0.role == .anchor && simd_distance($0.contactPoint, target) < 0.01 })
        }
    }
    func testAncestryTracksGrowthAboveNarrowStart() throws {
        let objects=[try box([2,2,4]),try box([12,12,1],at:[0,0,4])]
        let analysis=try AdaptiveSupportAnalysis(objects:objects,thickness:0.1,isCancelled:{false})
        XCTAssertEqual(analysis.roots.count,1)
        XCTAssertGreaterThan(analysis.roots[0].peakArea,100)
        XCTAssertGreaterThan(analysis.demand(at:[0,0,0.1]).growth,20)
        let plan=try SLASupports.plan(objects,settings:settings,thickness:0.1)
        XCTAssertTrue(plan.pillars.contains { $0.role != .anchor && ($0.contactZ ?? 0) >= plan.lift + 3.5 },"The wide part above the narrow start is held")
    }
    func testAdaptiveDeterministicAndCancellable() throws {
        var object=try box([12,8,3]);object.transform.rotation=[30,10,5];object.dropToPlate()
        let a=try SLASupports.plan([object],settings:settings,thickness:0.1)
        let b=try SLASupports.plan([object],settings:settings,thickness:0.1)
        XCTAssertEqual(a.pillars,b.pillars);XCTAssertEqual(a.braces,b.braces)
        XCTAssertThrowsError(try SLASupports.plan([object],settings:settings,thickness:0.1,isCancelled:{true})) { XCTAssertTrue($0 is CancellationError) }
        for invalid:Double in [0,.nan,.infinity,1e-100] { XCTAssertThrowsError(try SLASupports.plan([object],settings:settings,thickness:invalid)) }
    }
    func testCombinedValidationDetectsMissingStartThenAcceptsRealSupportGeometry() throws {
        let objects=[try box([8,8,2],at:[0,0,4])]
        let empty=SLASupports.Plan(settings:settings,lift:6,pillars:[])
        XCTAssertFalse(try AdaptiveSupportValidation.inspect(objects:objects,plan:empty,thickness:0.1,pitch:0.5,isCancelled:{false}).isEmpty)
        let supported=try SLASupports.plan(objects,settings:settings,thickness:0.1)
        XCTAssertEqual(supported.diagnostics?.unresolvedStarts,0)
        XCTAssertTrue(try AdaptiveSupportValidation.inspect(objects:objects,plan:supported,thickness:0.1,pitch:0.25,isCancelled:{false}).isEmpty)
    }
    func testSimultaneousStartsCheckTheirOwnAttachments() throws {
        let middle = try box([4,4,2], at: [0,0,4])
        let row = [try box([4,4,2], at: [-12,0,4]), middle, try box([4,4,2], at: [12,0,4])]
        let plan = try SLASupports.plan([middle], settings: settings, thickness: 0.1)
        let issues = try AdaptiveSupportValidation.inspect(objects: row, plan: plan, thickness: 0.1,
                                                            pitch: 0.5, isCancelled: { false })
        XCTAssertEqual(issues.count, 2)
        XCTAssertTrue(issues.contains { $0.point.x < -9 })
        XCTAssertTrue(issues.contains { $0.point.x > 9 })
    }

    func testMixedRadiusPrimitivesStayClosedAndConsistentlyWound() throws {
        var a=SLASupports.Pillar(x:0,y:0,top:12,bottom:4,onPart:true)
        a.tipRadius=0.12;a.shaftRadius=0.4
        var b=SLASupports.Pillar(x:5,y:0,top:13,bottom:4,onPart:true)
        b.tipRadius=0.3;b.shaftRadius=0.7
        let mesh=try XCTUnwrap(SLASupports.Plan(settings:settings,lift:0,pillars:[a,b]).mesh())
        let inspection=try MeshInspection.inspect(mesh)
        XCTAssertEqual(inspection.boundaryEdges,0)
        XCTAssertEqual(inspection.inconsistentEdges,0)
        XCTAssertEqual(inspection.nonManifoldEdges,0)
    }
    func testXYCacheReuseAndRecipeChangesInvalidate() throws {
        var object=try box([8,8,2])
        let request=SupportPreviewCache.requests(objects:[object],settings:settings,thickness:0.1)[0]
        let entry=try SupportPreviewCache.build(request)
        var cache=SupportPreviewCache();cache.insert(entry)
        object.transform.position.x += 7.25
        let moved=SupportPreviewCache.requests(objects:[object],settings:settings,thickness:0.1)[0]
        XCTAssertEqual(cache.entry(for:moved)?.mesh?.id,entry.mesh?.id)
        let heavier=SupportPreviewCache.requests(objects:[object],settings: .classic(preset: .heavy),thickness:0.1)[0]
        XCTAssertNil(cache.entry(for:heavier))
    }

    /// Several parts turned about Z together keep their supports, turned with them; a tilt plans again.
    func testGroupTurnedAboutZKeepsItsSupports() throws {
        var a=try box([8,8,2]),b=try box([6,6,3])
        a.transform.position=SIMD3(-5,0,0);b.transform.position=SIMD3(5,2,0)
        let before=SupportPreviewCache.requests(objects:[a,b],settings:settings,thickness:0.1)
        XCTAssertEqual(before.count,1)
        XCTAssertEqual(before[0].objects.count,2)
        let turn=simd_quatf(angle:.pi/6,axis:SIMD3(0,0,1)),center=SIMD3<Float>(0,1,0)
        var turnedA=a,turnedB=b
        turnedA.transform=a.transform.rotated(by:turn,about:center);turnedB.transform=b.transform.rotated(by:turn,about:center)
        let after=SupportPreviewCache.requests(objects:[turnedA,turnedB],settings:settings,thickness:0.1)
        let placement=try XCTUnwrap(after.first?.placement(from:before[0]))
        XCTAssertEqual(placement.angle,.pi/6,accuracy:0.0001)
        // Each part's own origin lands where the shared turn puts it.
        for (old,new) in zip(before[0].objects,after[0].objects) {
            let o=old.transform.matrix.columns.3,n=new.transform.matrix.columns.3
            let moved=placement.apply(SIMD3(o.x,o.y,o.z))
            XCTAssertEqual(simd_distance(moved,SIMD3(n.x,n.y,n.z)),0,accuracy:0.001)
        }
        // Turning only one of them changes how they sit together.
        let one=SupportPreviewCache.requests(objects:[turnedA,b],settings:settings,thickness:0.1)
        XCTAssertNil(one.first(where:{ $0.objects.count == 2 })?.placement(from:before[0]))
        // A tilt changes the overhangs.
        var tilted=turnedB;tilted.transform=b.transform.rotated(by:simd_quatf(angle:0.2,axis:SIMD3(1,0,0)),about:center)
        let tilt=SupportPreviewCache.requests(objects:[turnedA,tilted],settings:settings,thickness:0.1)
        XCTAssertNil(tilt.first(where:{ $0.objects.count == 2 })?.placement(from:before[0]))
    }

    func testTinyFlatStartDoesNotReceiveAnOversizedAnchor() throws {
        let plan=try SLASupports.plan([box([0.2,0.2,1])],settings:settings,thickness:0.1)
        let anchor=try XCTUnwrap(plan.pillars.first { $0.role == .anchor })
        XCTAssertLessThanOrEqual(anchor.tipRadius ?? 1,0.1)
    }
    func testAdaptiveExportMatchesSharedAnalyticProfiles() throws {
        let objects=[try box([8,6,2])]
        let template=try PrinterProfile(template: PP1File(archive:ZipArchive(data:PP1WriterTests.template())))
        let thickness=try XCTUnwrap(template.layers.last?.thickness)
        let plan=try SLASupports.plan(objects,settings:settings,thickness:thickness)
        let file=try PP1File(archive:ZipArchive(data:PlateExport.exportWithSupports(objects,printer: template,settings:settings,antialias:false)))
        let slicer=try MeshSlicer(objects:objects),raster=PlateRaster(machine:template.machine)
        for index in Set([0,5,file.layers.count-1]) {
            let z=(Double(index)+0.5)*thickness
            let expected=slicer.layer(index,thickness:thickness,raster:raster,lift:plan.lift,discs:plan.discs(at:z))
            let decoded=try PW0.decode(expected.image,width:raster.width,height:raster.height)
            XCTAssertEqual(try file.layer(index).pixels,decoded.pixels)
        }
    }

    func testCoverageFollowsSurfaceAroundOpeningInsteadOfCrossingIt() throws {
        let points=(0...6).map {SIMD3<Double>(Double($0),0,0)} +
                   (1...4).map {SIMD3<Double>(6,Double($0),0)} +
                   (0...5).reversed().map {SIMD3<Double>(Double($0),4,0)}
        var coverage=try AdaptiveSurfaceCoverage(samples:points.map {.init(point:$0,normal:[0,0,-1],patch:0,reach:5)},pitch:1,isCancelled:{false})
        try coverage.register([0,0,0],isCancelled:{false})
        XCTAssertEqual(coverage.counts.last,0,"Contact must not reach directly across the opening")
        XCTAssertGreaterThan(coverage.counts[3],0)
    }
    func testCoverageDoesNotJumpToNearbyParallelSheet() throws {
        let samples=(0...5).map {AdaptiveSurfaceCoverage.Sample(point:[Double($0),0,0],normal:[0,0,-1],patch:0,reach:3)} +
                    (0...5).map {AdaptiveSurfaceCoverage.Sample(point:[Double($0),0,0.2],normal:[0,0,-1],patch:1,reach:3)}
        var coverage=try AdaptiveSurfaceCoverage(samples:samples,pitch:1,isCancelled:{false})
        try coverage.register([0,0,0],isCancelled:{false})
        XCTAssertTrue(coverage.counts[6...].allSatisfy {$0==0})
        try coverage.register([0,0,0.2],isCancelled:{false})
        XCTAssertGreaterThan(coverage.counts[6],0)
    }
    func testPruningRetainsEveryWitnessAndEssentialContacts() throws {
        let samples=(0...8).map {AdaptiveSurfaceCoverage.Sample(point:[Double($0),0,0],normal:[0,0,-1],patch:0,reach:3)}
        var coverage=try AdaptiveSurfaceCoverage(samples:samples,pitch:1,isCancelled:{false})
        var pillars:[SLASupports.Pillar]=[]
        for i in 0...8 {
            var p=SLASupports.Pillar(x:Double(i),y:0,top:6,bottom:1,onPart:false)
            p.role=i==0 ? .anchor:.overhang;pillars.append(p)
            try coverage.register([Double(i),0,0],isCancelled:{false})
        }
        let reduced=try coverage.prune(pillars,isCancelled:{false})
        XCTAssertLessThan(reduced.count,pillars.count)
        XCTAssertEqual(reduced.first?.role,.anchor)
        XCTAssertTrue(coverage.counts.allSatisfy {$0>0})
        XCTAssertTrue(try coverage.unresolvedRegions(overhangDown:0,minimumArea:0,isCancelled:{false}).isEmpty)
    }
    func testConnectedRoofNeedsCoverageEvenWhenLayerConnectivityPasses() throws {
        let objects=[try box([2,2,4]),try box([18,10,1],at:[0,0,4])]
        let noSupports=SLASupports.Plan(settings:settings,lift:0,pillars:[])
        XCTAssertTrue(try AdaptiveSupportValidation.inspect(objects:objects,plan:noSupports,thickness:0.1,pitch:0.5,isCancelled:{false}).isEmpty)
        let supported=try SLASupports.plan(objects,settings:settings,thickness:0.1)
        XCTAssertEqual(supported.diagnostics?.unresolvedSurfaceRegions,0,"\(supported.diagnostics?.unresolvedSurfacePoints ?? [])")
        XCTAssertEqual(supported.diagnostics?.unresolvedStarts,0)
        XCTAssertTrue(supported.pillars.contains {$0.x < -5 && ($0.contactZ ?? 0) >= supported.lift + 3.5})
        XCTAssertTrue(supported.pillars.contains {$0.x > 5 && ($0.contactZ ?? 0) >= supported.lift + 3.5})
    }

    func testUnroutableCoverageRemainsLocatedAndCancellationIsImmediate() throws {
        let samples=(0...4).map {AdaptiveSurfaceCoverage.Sample(point:[Double($0),0,7],normal:[0,0,-1],patch:0,reach:2)}
        var coverage=try AdaptiveSurfaceCoverage(samples:samples,pitch:1,isCancelled:{false})
        try coverage.fill(isCancelled:{false},add:{_ in false})
        XCTAssertEqual(try coverage.unresolvedRegions(overhangDown:0,minimumArea:0,isCancelled:{false}),[SIMD3<Double>(0,0,7)])
        XCTAssertThrowsError(try coverage.register([0,0,7],isCancelled:{true})) {XCTAssertTrue($0 is CancellationError)}
    }

}

import XCTest
import simd
@testable import ResinroomCore

final class AdaptiveSupportTests: XCTestCase {
    private let settings=SLASupports.Settings(preset:.adaptive)
    private func box(_ size:SIMD3<Float>,at offset:SIMD3<Float> = .zero) throws -> SceneObject {
        let block=Mesh.calibrationBlock()
        return SceneObject(name:"Box",mesh:try Mesh(positions:block.positions.map { SIMD3($0.x*size.x/30,$0.y*size.y/20,$0.z*size.z/40)+offset },indices:block.indices))
    }
    func testLegacyRecipesRemainUniformAndAdaptiveRoundTrips() throws {
        let legacy=try JSONDecoder().decode(SLASupports.Settings.self,from:Data("{}".utf8))
        XCTAssertEqual(legacy.algorithm,.uniform)
        XCTAssertEqual(try JSONDecoder().decode(SLASupports.Settings.self,from:JSONEncoder().encode(settings)),settings)
        XCTAssertEqual(settings.preset,.adaptive)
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
    func testFlatPlateHasOneEssentialStartAndMixedLocalSizes() throws {
        let object=try box([20,12,2])
        let plan=try SLASupports.plan([object],settings:settings,thickness:0.1)
        XCTAssertEqual(plan.pillars.filter {$0.role == .anchor}.count,1)
        XCTAssertTrue(plan.pillars.contains {$0.role == .stabilization})
        XCTAssertTrue(plan.pillars.contains {$0.role == .overhang})
        XCTAssertGreaterThan(plan.pillars.map {$0.tipRadius!}.max()!,plan.pillars.map {$0.tipRadius!}.min()!)
        XCTAssertEqual(plan.diagnostics?.unresolvedStarts,0)
        XCTAssertTrue(plan.pillars.allSatisfy { $0.top > $0.contactZ! && $0.shaftRadius!<=settings.maximumPillarRadius })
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
    func testUpperDisconnectedStartGetsItsOwnAnchorAndInternalSupport() throws {
        let objects=[try box([10,10,2]),try box([4,4,1],at:[0,0,8])]
        let plan=try SLASupports.plan(objects,settings:settings,thickness:0.1)
        XCTAssertTrue(plan.pillars.contains { $0.role == .anchor && $0.onPart && ($0.contactZ ?? 0)>13 })
        XCTAssertEqual(plan.diagnostics?.unresolvedStarts,0)
    }
    func testAncestryTracksGrowthAboveNarrowStart() throws {
        let objects=[try box([2,2,4]),try box([12,12,1],at:[0,0,4])]
        let analysis=try AdaptiveSupportAnalysis(objects:objects,thickness:0.1,isCancelled:{false})
        XCTAssertEqual(analysis.roots.count,1)
        XCTAssertGreaterThan(analysis.roots[0].peakArea,100)
        XCTAssertGreaterThan(analysis.demand(at:[0,0,0.1]).growth,20)
        let plan=try SLASupports.plan(objects,settings:settings,thickness:0.1)
        XCTAssertTrue(plan.pillars.contains { $0.role == .reinforcement && ($0.contactZ ?? 0)>9 })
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
    func testAdaptiveXYCacheReuseAndAlgorithmChangesInvalidate() throws {
        var object=try box([8,8,2])
        let request=SupportPreviewCache.requests(objects:[object],settings:settings,thickness:0.1)[0]
        let entry=try SupportPreviewCache.build(request)
        var cache=SupportPreviewCache();cache.insert(entry)
        object.transform.position.x += 7.25
        let moved=SupportPreviewCache.requests(objects:[object],settings:settings,thickness:0.1)[0]
        XCTAssertEqual(cache.entry(for:moved)?.mesh?.id,entry.mesh?.id)
        let legacy=SupportPreviewCache.requests(objects:[object],settings:.init(),thickness:0.1)[0]
        XCTAssertNil(cache.entry(for:legacy))
    }

    func testTinyFlatStartDoesNotReceiveAnOversizedAnchor() throws {
        let plan=try SLASupports.plan([box([0.2,0.2,1])],settings:settings,thickness:0.1)
        let anchor=try XCTUnwrap(plan.pillars.first { $0.role == .anchor })
        XCTAssertLessThanOrEqual(anchor.tipRadius ?? 1,0.1)
    }
    func testAdaptiveExportMatchesSharedAnalyticProfiles() throws {
        let objects=[try box([8,6,2])]
        let template=try PP1File(archive:ZipArchive(data:PP1WriterTests.template()))
        let thickness=try XCTUnwrap(template.layers.last?.thickness)
        let plan=try SLASupports.plan(objects,settings:settings,thickness:thickness)
        let file=try PP1File(archive:ZipArchive(data:PlateExport.exportWithSupports(objects,template:template,settings:settings,antialias:false)))
        let slicer=try MeshSlicer(objects:objects),raster=PlateRaster(machine:template.machine)
        for index in Set([0,5,file.layers.count-1]) {
            let z=(Double(index)+0.5)*thickness
            let expected=slicer.layer(index,thickness:thickness,raster:raster,lift:plan.lift,discs:plan.discs(at:z))
            let decoded=try PW0.decode(expected.image,width:raster.width,height:raster.height)
            XCTAssertEqual(try file.layer(index).pixels,decoded.pixels)
        }
    }

}

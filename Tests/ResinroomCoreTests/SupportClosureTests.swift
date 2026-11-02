import XCTest
import simd
@testable import ResinroomCore

final class SupportClosureTests:XCTestCase {
    func testPartPillarsAndAngledBracesHaveClosedConsistentSurfaces() throws {
        var plan = SLASupports.Plan(settings:.init(),lift:6,pillars:[
            .init(x:0,y:0,top:20,bottom:8,onPart:true),
            .init(x:5,y:0,top:20,bottom:8,onPart:true)])
        plan.braces = [.init(low:[0,0,10],high:[5,0,16])]
        let mesh = try XCTUnwrap(plan.mesh())
        let check = try MeshInspection.inspect(mesh)
        XCTAssertEqual(check.boundaryEdges,0,"Missing brace end faces corrupt X-Ray thickness")
        XCTAssertEqual(check.inconsistentEdges,0)
        XCTAssertEqual(check.nonManifoldEdges,0)
    }
    func testPlatePillarHasItsOwnEntryCapAboveRaft() throws {
        let plan = SLASupports.Plan(settings:.init(),lift:6,pillars:[
            .init(x:0,y:0,top:20,bottom:1,onPart:false)])
        let mesh = try XCTUnwrap(plan.mesh())
        // First pillar's base lies at print Z 1 (viewport -5). Its closed entry cap
        // must point down, independently of the separate pad underneath it.
        var area:Float = 0
        for i in stride(from:0,to:mesh.indices.count,by:3) {
            let p = (0..<3).map {mesh.positions[Int(mesh.indices[i+$0])]}
            if p.allSatisfy({abs($0.z+5)<0.00001}) {
                let n = simd_cross(p[1]-p[0],p[2]-p[0])
                if n.z < 0 { area -= n.z/2 }
            }
        }
        XCTAssertGreaterThan(area,0.1,"Plate pillars need their own downward-facing entry cap")
        let before = plan.discs(at:10)
        XCTAssertEqual(before.count,1,"Rendering caps must not change analytic slice primitives")
    }
}

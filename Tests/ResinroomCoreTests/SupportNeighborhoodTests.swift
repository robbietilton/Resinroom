import XCTest
import simd
@testable import ResinroomCore

final class SupportNeighborhoodTests: XCTestCase {
    private func block(_ height: Float) throws -> SceneObject {
        let base = Mesh.calibrationBlock()
        return SceneObject(name: "slab",mesh: try Mesh(positions: base.positions.map { SIMD3($0.x,$0.y,$0.z/40*height) },indices: base.indices))
    }
    func testNeighborhoodDistinguishesThinSlabWithoutChangingFlatSolidInterior() throws {
        let thick = SupportGeometry([try block(20)]), thin = SupportGeometry([try block(0.4)])
        var a = SupportNeighborhood(world: thick,origin: .zero), b = SupportNeighborhood(world: thin,origin: .zero)
        XCTAssertEqual(a.multiplier(at: .zero),1,accuracy: 1e-6)
        XCTAssertLessThan(b.multiplier(at: .zero),0.95)
        XCTAssertGreaterThanOrEqual(b.multiplier(at: .zero),0.90)
        XCTAssertEqual(b.multiplier(at: .zero),b.multiplier(at: .zero),"Cached geometry must not change the answer")
    }
    func testSolidColumnsUseUnionRatherThanDoubleCountingOverlappingSolids() throws {
        let a = try block(20)
        let world = SupportGeometry([a,a])
        let spans = world.solidIntervals(x:0.21,y:0.37)
        XCTAssertEqual(spans.count,1)
        XCTAssertEqual(spans[0].1-spans[0].0,20,accuracy:1e-6)
        var sampler = SupportNeighborhood(world:world,origin:.zero)
        XCTAssertEqual(sampler.multiplier(at:.zero),1,accuracy:1e-6)
    }
    func testStartTransitionIsContinuousAndDoesNotLoosenOrdinaryCoverage() {
        let f = { (z:Double) in SupportNeighborhood.transitionReach(ordinary:8,start:2,rise:z) }
        XCTAssertEqual(f(0),2)
        XCTAssertEqual(f(6),8)
        XCTAssertEqual(f(20),8)
        for i in 1...120 { XCTAssertGreaterThanOrEqual(f(Double(i)/20),f(Double(i-1)/20)) }
        XCTAssertLessThan(abs(f(3.001)-f(2.999)),0.01)
        XCTAssertEqual(SupportNeighborhood.transitionReach(ordinary:1,start:2,rise:0),1)
        XCTAssertEqual(SupportNeighborhood.transitionReach(ordinary:8,start:2,rise:nil),8)
    }
    func testLatticeVerticalCellsAreIndependentOfHorizontalPitch() {
        let world=SupportGeometry([])
        for pitch in [4.0,5.0,6.0,12.0] {
            var s=SLASupports.Settings();s.latticeSize=pitch
            let trunks=[SLASupports.Pillar(x:0,y:0,top:40,bottom:1,onPart:false),
                        SLASupports.Pillar(x:pitch,y:0,top:40,bottom:1,onPart:false)]
            let braces=SupportLattice.braces(trunks,settings:s,lift:6,world:world)
            XCTAssertFalse(braces.isEmpty)
            let expectedRise = min(pitch, max(SupportLattice.verticalCellHeight, pitch * tan(SupportLattice.minimumBraceAngle)))
            for brace in braces {
                XCTAssertEqual(brace.high.z-brace.low.z,expectedRise,accuracy:1e-8)
                XCTAssertGreaterThanOrEqual(atan2(brace.high.z-brace.low.z,pitch),SupportLattice.minimumBraceAngle-1e-8)
                XCTAssertEqual(abs(brace.high.x-brace.low.x),pitch,accuracy:1e-8)
            }
        }
    }
    func testCrowdedSharingPreservesLoadBearingStarts() {
        let s=SLASupports.Settings(),world=SupportGeometry([])
        var low=SLASupports.Pillar(x:0,y:0,top:20,bottom:1,onPart:false)
        var high=SLASupports.Pillar(x:0.5,y:0,top:21,bottom:1,onPart:false)
        low.role = .anchor; high.role = .reinforcement
        for pillars in [[high,low],[low,high]] {
            let result=SupportBundler.sharingWhereCrowded(pillars,trunks:[],settings:s,world:world)
            XCTAssertTrue(result.trunks.isEmpty)
            XCTAssertTrue(result.pillars.allSatisfy { !$0.joined && $0.head == nil })
            XCTAssertEqual(result.pillars.map(\.contactPoint),pillars.map(\.contactPoint))
        }
    }
}

import XCTest
import simd
@testable import ResinroomCore

final class BranchingScaffoldTests: XCTestCase {
    func testMixedSpacingKeepsSharedBraceLevels() {
        let settings = SLASupports.Settings(preset: .light)
        func generate(offset: SIMD2<Double>) -> [SLASupports.Brace] {
            let shafts = [0.0, 2.5, 10.0, 20.0].flatMap { x in [0.0, 10.0].map { y in
                var p = SLASupports.Pillar(x: x+offset.x, y: y+offset.y, top: 46, bottom: 1, onPart: false)
                p.isTrunk = true; p.shaftRadius = 1.05; return p
            } }
            return SupportBranches.braces(shafts, settings: settings, lift: 5.5, world: SupportGeometry([]))
        }
        let braces = generate(offset: .zero)
        XCTAssertFalse(braces.isEmpty)
        // Closely spaced pillars must not add dozens of tiny rungs to the same scaffold.
        let levels = Set(braces.flatMap { [$0.low.z, $0.high.z] }.map { ($0*1000).rounded() })
        XCTAssertLessThanOrEqual(levels.count, 5)
        XCTAssertTrue(braces.allSatisfy { $0.high.z-$0.low.z >= 5 })
        let shift = SIMD2<Double>(1.234, -7.5), moved = generate(offset: shift)
        XCTAssertEqual(moved.count, braces.count)
        for (a,b) in zip(braces,moved) {
            XCTAssertLessThan(simd_distance(a.low+SIMD3(shift.x,shift.y,0), b.low),1e-8)
            XCTAssertLessThan(simd_distance(a.high+SIMD3(shift.x,shift.y,0), b.high),1e-8)
        }
    }

    func testSlopedScaffoldsPreserveContactsAndAnchors() throws {
        let unit = Mesh.calibrationBlock()
        let mesh = try Mesh(positions: unit.positions.map { SIMD3($0.x*2, $0.y*2, $0.z/10) }, indices: unit.indices)
        for angle: Float in [0, 25, 60] {
            var object = SceneObject(name: "Sloped plate", mesh: mesh)
            object.transform.rotation = [0, angle, 0]
            object.dropToPlate(); object.transform.position.z += 20
            var settings = SLASupports.Settings(preset: .light); settings.structure = .branched
            let plan = try SLASupports.plan([object], settings: settings, thickness: 0.05)
            try checkScaffold(plan)
            XCTAssertEqual(plan.diagnostics?.unresolvedStarts, 0)
        }
    }

    func testSecondaryStartsShareScaffoldButPinnedAndLowestStartsStay() throws {
        var settings = SLASupports.Settings(preset: .light); settings.structure = .branched
        let object = SceneObject(name: "Bounds", mesh: .calibrationBlock())
        func pillar(_ x: Double, _ y: Double, _ z: Double, anchor: Bool = false) -> SLASupports.Pillar {
            var p = SLASupports.Pillar(x:x,y:y,top:z,bottom:settings.padThickness,onPart:false)
            if anchor { p.role = .anchor }
            return p
        }
        let inputs = [pillar(-10,-5,8,anchor:true), pillar(3,0,40), pillar(6,0,40),
                      pillar(7,3,30,anchor:true), pillar(8.5,3,30,anchor:true)]
        let world = SupportGeometry([])
        let result = SupportBranches.build(inputs, keepAlone: [], objects: [object], settings: settings, world: world)
        XCTAssertEqual(result.pillars[0], inputs[0], "The first start keeps its own load path")
        XCTAssertTrue(result.pillars[3].joined)
        XCTAssertTrue(result.pillars[4].joined)
        XCTAssertEqual(result.trunks.count, 1, "Starts reuse the scaffold rather than grow new columns")
        XCTAssertEqual(result.pillars.map(\.contactPoint), inputs.map(\.contactPoint))
        let pin = inputs[3].contactPoint - SIMD3(0,0,settings.padThickness+settings.elevation)
        let pinned = SupportBranches.build(inputs, keepAlone: [pin], objects: [object], settings: settings, world: world)
        XCTAssertEqual(pinned.pillars[3], inputs[3])
        for rod in pinned.branches {
            XCTAssertFalse(SupportBranches.rodMeetsShaft(rod, inputs[3], settings: settings), "Fallback must respect retained pinned shafts")
        }
    }

    func testFrameSupportedCrownKeepsBothLoadPathsWhenEditing() throws {
        var settings = SLASupports.Settings(preset: .light); settings.structure = .branched
        func shaft(_ x: Double, _ y: Double, _ top: Double) -> SLASupports.Pillar {
            var p = SLASupports.Pillar(x:x,y:y,top:top,bottom:settings.padThickness,onPart:false)
            p.isTrunk = true; p.shaftRadius = 1.05; return p
        }
        let tips = [-1.0,1.0].map { x in
            var p = SLASupports.Pillar(x:x,y:0,top:48,bottom:settings.padThickness,onPart:false)
            p.joined = true; p.head = .init(knee:SIMD3(x,0,46),contact:SIMD3(x,0,48),tip:SIMD3(x,0,48.3))
            return p
        }
        var plan = SLASupports.Plan(settings:settings,lift:5.5,pillars:tips)
        plan.trunks = [shaft(-10,0,35),shaft(0,10,35),shaft(0,0,45)]
        plan.branches = tips.map { .init(low:SIMD3(0,0,44),high:$0.head!.knee) }
        plan.braces = [.init(low:SIMD3(-10,0,11),high:SIMD3(0,0,21)),
                       .init(low:SIMD3(0,10,11),high:SIMD3(0,0,21))]
        var oneCarrier = plan; oneCarrier.braces.removeLast()
        XCTAssertEqual(SupportBranches.supportCrowns(&oneCarrier,world:SupportGeometry([])),0)
        XCTAssertEqual(oneCarrier.trunks,plan.trunks)
        XCTAssertEqual(SupportBranches.supportCrowns(&plan,world:SupportGeometry([])),1)
        XCTAssertEqual(plan.trunks[2].bottom,21.0,accuracy:1e-6)
        XCTAssertNil(plan.trunks[2].radius(at:5,settings:settings))
        XCTAssertEqual(plan.trunks[0].bottom,settings.padThickness)
        XCTAssertEqual(plan.trunks[1].bottom,settings.padThickness)
        XCTAssertEqual(plan.branches.count,4)
        XCTAssertTrue(plan.braces.isEmpty)
        plan.pillars.removeLast(); plan.pruneBranches()
        XCTAssertEqual(plan.trunks.count,3,"Both grounded hosts remain dependencies of the surviving crown")
        XCTAssertEqual(plan.branches.count,3,"One tip branch goes; both carriers stay")
        XCTAssertNotNil(try plan.mesh())
        plan.pillars.removeAll(); plan.pruneBranches()
        XCTAssertTrue(plan.trunks.isEmpty)
        XCTAssertTrue(plan.branches.isEmpty)
    }

    private func checkScaffold(_ plan: SLASupports.Plan) throws {
        XCTAssertEqual(Set(plan.pillars.map(\.contactPoint)), Set(plan.unbundled.map(\.contactPoint)))
        for anchor in plan.unbundled where anchor.role == .anchor {
            let actual = try XCTUnwrap(plan.pillars.first { $0.contactPoint == anchor.contactPoint })
            if !actual.joined { XCTAssertEqual(actual, anchor); continue }
            XCTAssertEqual(actual.role, .anchor)
            XCTAssertGreaterThanOrEqual(actual.contactPoint.z, (plan.unbundled.map { $0.contactPoint.z }.min() ?? 0) + 4)
            XCTAssertEqual(actual.tipRadius, anchor.tipRadius)
            if let head = anchor.head { XCTAssertEqual(actual.head, head) }
            let foot = SupportBranches.foot(anchor, settings: plan.settings)
            XCTAssertGreaterThanOrEqual(foot.z-plan.settings.padThickness, SupportBranches.lowZone)
            XCTAssertTrue(plan.branches.contains { simd_distance($0.high,foot) < 1e-6 && simd_distance($0.low,foot-SIMD3(0,0,4)) < 1e-6 }, "High starts retain a straight terminal stem")
        }
        let first = try XCTUnwrap(plan.trunks.first)
        let allowedRadii = [1.0, 1.25, 1.5].map { plan.settings.pillarRadius * $0 }
        for trunk in plan.trunks {
            let r = try XCTUnwrap(trunk.shaftRadius)
            XCTAssertTrue(allowedRadii.contains { abs($0 - r) < 1e-6 }, "Trunk radius \(r) should match load-scaled tiers")
            for delta in [trunk.x-first.x, trunk.y-first.y] {
                XCTAssertEqual((delta/SupportBranches.gridLevels.last!).rounded()*SupportBranches.gridLevels.last!, delta, accuracy: 1e-6, "Cleanup added an off-grid trunk")
            }
        }
    }

    func testBranchedLoadScaledTrunksAndHalfStoreyStandaloneTies() {
        let settings = SLASupports.Settings(preset: .light)
        XCTAssertEqual(SupportBranches.trunkRadius(for: 1, settings: settings), settings.pillarRadius, accuracy: 1e-6)
        XCTAssertEqual(SupportBranches.trunkRadius(for: 2, settings: settings), settings.pillarRadius, accuracy: 1e-6)
        XCTAssertEqual(SupportBranches.trunkRadius(for: 3, settings: settings), settings.pillarRadius * 1.25, accuracy: 1e-6)
        XCTAssertEqual(SupportBranches.trunkRadius(for: 5, settings: settings), settings.pillarRadius * 1.5, accuracy: 1e-6)
        // A 13 mm standalone anchor near a tall trunk cannot fit a 10 mm storey, so it receives a 5 mm half-storey tie.
        var trunk = SLASupports.Pillar(x: 0, y: 0, top: 35, bottom: settings.padThickness, onPart: false)
        trunk.isTrunk = true; trunk.shaftRadius = SupportBranches.trunkRadius(for: 5, settings: settings)
        let standalone = SLASupports.Pillar(x: 4, y: 0, top: 14, bottom: settings.padThickness, onPart: false)
        let braces = SupportBranches.braces([trunk, standalone], settings: settings, lift: 5.5, world: SupportGeometry([]))
        XCTAssertFalse(braces.isEmpty, "13 mm standalone pillar should be braced into adjacent trunk via 5 mm half-storey")
        XCTAssertTrue(braces.allSatisfy { abs(($0.high.z - $0.low.z) - 5.0) < 1e-6 })
        XCTAssertEqual(braces[0].radius ?? 0, max(settings.braceRadius, settings.pillarRadius * SupportBranches.braceScale), accuracy: 1e-6)
    }

    func testReferenceCaseBenchmark() throws {
        guard let path = ProcessInfo.processInfo.environment["RESINROOM_BRANCH_MODEL"] else {
            throw XCTSkip("Set RESINROOM_BRANCH_MODEL to an external OBJ for the Y=-20 degree benchmark")
        }
        let mesh = try MeshImporter.load(url: URL(fileURLWithPath: path), unit: .millimeters)
        for run in 0..<3 {
            var object = SceneObject(name: "Reference case", mesh: mesh)
            object.transform.rotation = [0, -20, 0]
            object.dropToPlate(); object.centerOnPlate()
            var settings = SLASupports.Settings(preset: .light); settings.structure = .branched
            let start = Date()
            let plan = try SLASupports.plan([object], settings: settings, thickness: 0.05)
            let elapsed = Date().timeIntervalSince(start)
            let suspended = plan.trunks.filter { $0.bottom > settings.padThickness+1 }.count
            let radii = Set(plan.trunks.map { (($0.shaftRadius ?? settings.pillarRadius) * 1000).rounded() })
            let offGrid = plan.braces.filter { min(abs($0.high.x-$0.low.x), abs($0.high.y-$0.low.y)) > 1e-6 }.count
            print("BRANCH_BENCH run=\(run) seconds=\(elapsed) suspended=\(suspended) contacts=\(plan.pillars.count) trunks=\(plan.trunks.count) own=\(plan.pillars.filter { !$0.joined }.count) radii=\(radii.sorted()) branches=\(plan.branches.count) braces=\(plan.braces.count) oblique=\(offGrid) ml=\(SLASupports.volume(plan)) starts=\(plan.diagnostics?.unresolvedStarts ?? -1) gaps=\(plan.diagnostics?.unresolvedSurfaceRegions ?? -1)")
            XCTAssertEqual(plan.diagnostics?.unresolvedStarts, 0)
            XCTAssertEqual(plan.diagnostics?.unresolvedSurfaceRegions, 0)
            if run == 0 {
                try checkScaffold(plan)
                // The reference's curved footprint avoids the ray/face-edge ambiguity of exact box bounds.
                let world = SupportGeometry([object])
                for brace in plan.braces {
                    XCTAssertTrue(world.isClear(brace, radius: brace.radius ?? settings.braceRadius, lift: plan.lift))
                }
            }
            if run == 0, let output = ProcessInfo.processInfo.environment["RESINROOM_BRANCH_DUMP"] {
                func line(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ r: Double) -> [Double] { [a.x,a.y,a.z,b.x,b.y,b.z,r] }
                let data: [String: [[Double]]] = [
                    "shafts": plan.shafts.map { line(SIMD3($0.x,$0.y,$0.bottom), SIMD3($0.x,$0.y,$0.top), $0.shaftRadius ?? settings.pillarRadius) },
                    "branches": plan.branches.map { line($0.low,$0.high,$0.radius ?? settings.braceRadius) },
                    "braces": plan.braces.map { line($0.low,$0.high,$0.radius ?? settings.braceRadius) }]
                try JSONSerialization.data(withJSONObject: data).write(to: URL(fileURLWithPath: output))
            }
        }
    }
}

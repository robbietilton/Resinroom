import XCTest
import simd
@testable import ResinroomCore

final class SupportGeneratorTests: XCTestCase {
    private func box(_ size: SIMD3<Float>, at offset: SIMD3<Float> = .zero) throws -> SceneObject {
        let unit = Mesh.calibrationBlock() // 30 × 20 × 40, centred in XY, z from 0.
        let positions = unit.positions.map { p in SIMD3(p.x / 30 * size.x, p.y / 20 * size.y, p.z / 40 * size.z) + offset }
        return SceneObject(name: "box", mesh: try Mesh(positions: positions, indices: unit.indices))
    }
    private let s = SLASupports.Settings.classic()

    func testPlanningRaysMatchFullCellSearchOnThinAndVerticalFaces() throws {
        // A sliver along a long diagonal, a reversed face sharing its edge,
        // a second sheet and a vertical wall that must still supply normals.
        let mesh = try Mesh(positions: [
            [-16,-16,1], [16,16,3], [16,16.001,5], [16,-16,7],
            [-16,16,9], [16,-16,10], [16,16,11],
            [-10,-8,12], [-10,8,12], [-10,0,16]
        ], indices: [0,1,2, 0,1,3, 4,5,6, 7,8,9])
        let triangles = SupportGeometry.Triangles([SceneObject(name: "Sliver", mesh: mesh)])
        let full = SupportGeometry(triangles: triangles)
        let planned = SupportGeometry(triangles: triangles, optimizeRays: true)
        XCTAssertEqual(planned.surfaceNormal(near: [-10,0,13]), [1,0,0])
        XCTAssertEqual(planned.lowestSurface(aboveX: 0, y: 0, z: 0)?.z, 2)
        XCTAssertEqual(planned.lowestSurface(aboveX: 0, y: 0, z: 0)?.facesUp, true)
        func compare(_ x: Double, _ y: Double) {
            let low = full.lowestSurface(aboveX: x, y: y, z: 0)
            let high = full.highestSurface(belowX: x, y: y, z: 20, radius: 0)
            let first = planned.lowestSurface(aboveX: x, y: y, z: 0)
            let last = planned.highestSurface(belowX: x, y: y, z: 20, radius: 0)
            XCTAssertEqual(first?.z, low?.z)
            XCTAssertEqual(first?.facesUp, low?.facesUp)
            XCTAssertEqual(last?.z, high?.z)
            XCTAssertEqual(last?.facesDown, high?.facesDown)
            let p = SIMD3(x, y, 8)
            XCTAssertEqual(planned.contains(p), full.contains(p))
        }
        for i in 0...128 {
            let x = Double(i) / 4 - 16
            for dy in [-1e-8, -1e-13, 0, 1e-13, 0.0002, 0.0008] { compare(x, x + dy) }
            for y in stride(from: -16.0, through: 16, by: 0.5) { compare(x, y) }
        }
        // Probe either side of cell boundaries that cross the diagonal.
        for x in stride(from: -14.01, through: 15.99, by: 2) {
            for a in [x.nextDown, x, x.nextUp] {
                for b in [x.nextDown, x, x.nextUp] { compare(a, b) }
            }
        }
    }

    func testCompoundRotationsRetainDistributedSupportContacts() throws {
        // None of the downward faces of a corner-balanced box need be flatter than 45°.
        // It still needs a distributed attachment to the plate, not one tip at its lowest corner.
        for rotation: SIMD3<Float> in [[45, 35.26439, 0], [45, 35.26439, 70], [135, 35.26439, 25], [45, -35.26439, 110]] {
            var object = try box([30, 20, 40])
            object.transform.rotation = rotation
            object.dropToPlate()
            let plan = try SLASupports.plan([object], settings: s, thickness: 0.05)
            XCTAssertGreaterThan(plan.pillars.count, 15, "Too few contacts at \(rotation)")
            let x = plan.pillars.map(\.x), y = plan.pillars.map(\.y)
            XCTAssertGreaterThan((x.max() ?? 0)-(x.min() ?? 0), 10, "Contact footprint collapsed in X at \(rotation)")
            XCTAssertGreaterThan((y.max() ?? 0)-(y.min() ?? 0), 10, "Contact footprint collapsed in Y at \(rotation)")
            XCTAssertTrue(plan.pillars.contains { $0.top > plan.lift+5 }, "No contacts above the lowest corner at \(rotation)")
        }
    }

    func testSupportCoverageDoesNotCollapseAcrossAngleThreshold() throws {
        var counts: [Int] = []
        for angle: Float in [44.9, 45, 45.1] {
            var object = try box([30, 20, 4])
            object.transform.rotation.x = angle
            object.dropToPlate()
            counts.append(try SLASupports.plan([object], settings: s, thickness: 0.05).pillars.count)
        }
        XCTAssertGreaterThan(Double(counts.min() ?? 0), Double(counts.max() ?? 0)*0.7, "Coverage jumps at 45°: \(counts)")
    }

    func testDenseSupportAngleChangesDensityWithoutRemovingSteepFaceContacts() throws {
        var object = try box([30, 20, 40])
        object.transform.rotation = [45, 35.26439, 0]
        object.dropToPlate()
        var lowAngle = s; lowAngle.overhangAngle = 20
        var highAngle = s; highAngle.overhangAngle = 80
        let sparse = try SLASupports.plan([object], settings: lowAngle, thickness: 0.05)
        let dense = try SLASupports.plan([object], settings: highAngle, thickness: 0.05)
        XCTAssertGreaterThan(sparse.pillars.count, 15)
        XCTAssertGreaterThan(dense.pillars.count, sparse.pillars.count)
    }

    func testFlatBottomIsCoveredByPillarsToThePad() throws {
        let plan = try SLASupports.plan([try box([30, 20, 4])], settings: s, thickness: 0.05)
        XCTAssertEqual(plan.lift, 5.0) // 0.5 mm pad + 4.5 mm elevation.
        XCTAssertTrue((40...120).contains(plan.pillars.count), "\(plan.pillars.count) pillars")
        XCTAssertTrue(plan.pillars.allSatisfy { !$0.onPart && $0.bottom == s.padThickness && abs(($0.contactZ ?? $0.top) - plan.lift) < 1e-9 })
        XCTAssertTrue(plan.pillars.allSatisfy { abs($0.x) <= 15.01 && abs($0.y) <= 10.01 })
        // Every point of the underside is within the cover distance of a tip, plus grid rounding.
        var worst = 0.0
        for x in stride(from: -14.9, through: 14.9, by: 0.5) { for y in stride(from: -9.9, through: 9.9, by: 0.5) {
            worst = max(worst, plan.pillars.map { hypot($0.x - x, $0.y - y) }.min()!)
        } }
        XCTAssertLessThan(worst, max(s.spacing * 0.9, s.pillarRadius + s.pillarRadius + 0.3) + 0.4)
    }

    func testOverhangsGetSupportsButTheStemDoesNot() throws {
        // A 4 × 4 stem (z 0–20) under a 20 × 20 cap (z 20–22). The stem sits on supports too: it starts at z 0.
        let plan = try SLASupports.plan([try box([4, 4, 20]), try box([20, 20, 2], at: [0, 0, 20])], settings: s, thickness: 0.1)
        let capContacts = plan.pillars.filter { abs(($0.contactZ ?? $0.top) - (20 + plan.lift)) < 0.15 }
        XCTAssertGreaterThan(capContacts.count, 10)
        XCTAssertTrue(capContacts.allSatisfy { max(abs($0.x), abs($0.y)) > 2 }, "no cap pillar inside the stem")
        XCTAssertTrue(capContacts.allSatisfy { !$0.onPart }) // Nothing below the cap's overhang but the pad.
    }

    func testNoSupportStandsOnThePart() throws {
        // A cap floating over a wider base: its underside can only be reached from the base's top, so it's left
        // unsupported and reported, never held by supports standing on the part (they'd scar it).
        let base = try box([20, 20, 2]), cap = try box([10, 10, 1], at: [0, 0, 8])
        let plan = try SLASupports.plan([base, cap], settings: s, thickness: 0.1)
        XCTAssertFalse(plan.pillars.contains(where: \.onPart))
        XCTAssertFalse(plan.pillars.contains { abs(($0.contactZ ?? $0.top) - (8 + plan.lift)) < 0.15 })
        XCTAssertGreaterThan(plan.diagnostics?.unresolvedStarts ?? 0, 0, "The cap's start is reported")
    }
    func testSupportsOnThePartOnlyWhereNothingElseReaches() throws {
        var allowed = s; allowed.onPart = true
        // The cap over a wider base: with the option on, its start is held from the base's top, as a last resort.
        let base = try box([20, 20, 2]), cap = try box([10, 10, 1], at: [0, 0, 8])
        let stacked = try SLASupports.plan([base, cap], settings: allowed, thickness: 0.1)
        XCTAssertTrue(stacked.pillars.contains { $0.onPart && abs(($0.contactZ ?? $0.top) - (8 + stacked.lift)) < 0.15 })
        XCTAssertEqual(stacked.diagnostics?.unresolvedStarts, 0)
        // A plain block everything reaches from the base: turning it on changes nothing.
        let block = try box([20, 12, 4], at: [0, 0, 3])
        let without = try SLASupports.plan([block], settings: s, thickness: 0.1), with = try SLASupports.plan([block], settings: allowed, thickness: 0.1)
        XCTAssertFalse(with.pillars.contains(where: \.onPart))
        XCTAssertEqual(with.pillars.count, without.pillars.count)
    }
    func testTipsKeepInFromEdges() throws {
        // A flat underside 20 × 12 mm, 3 mm up: every tip but the starts keeps the edge offset in from its rim.
        func closest(_ offset: Double) throws -> Double {
            var settings = s; settings.edgeOffset = offset
            let plan = try SLASupports.plan([try box([20, 12, 4], at: [0, 0, 3])], settings: settings, thickness: 0.1)
            return plan.pillars.filter { $0.role != .anchor }.map { p in
                let c = p.contactPoint; return min(10 - abs(c.x), 6 - abs(c.y))
            }.min() ?? 0
        }
        XCTAssertGreaterThanOrEqual(try closest(0.4), 0.4 - 0.06)
        XCTAssertGreaterThanOrEqual(try closest(1.0), 1.0 - 0.06)
        XCTAssertLessThan(try closest(0), try closest(1.0) - 0.15, "Without an offset the row along the rim sits closer")
    }
    func testThinFeaturesGetSmallerTips() throws {
        // The same underside, 1 mm thick and 6 mm thick: the thin one's tips are a size smaller.
        func tips(_ height: Float) throws -> Set<Double> {
            let plan = try SLASupports.plan([try box([20, 12, height], at: [0, 0, 3])], settings: s, thickness: 0.1)
            return Set(plan.pillars.filter { $0.role != .anchor }.compactMap(\.tipRadius))
        }
        XCTAssertEqual(try tips(6), [s.tipRadius])
        XCTAssertEqual(try tips(1), [s.tipRadius * AdaptiveSupportPlanner.thinTipScale])
    }
    func testBracingStopsTheGapBelowThePart() throws {
        // A tall block 30 mm up: bracing between its pillars ends at least the bracing gap below its underside.
        for gap in [3.0, 6.0] {
            var settings = s; settings.braceGap = gap
            let plan = try SLASupports.plan([try box([20, 12, 4], at: [0, 0, 30])], settings: settings, thickness: 0.1)
            XCTAssertFalse(plan.braces.isEmpty)
            let highest = plan.braces.map { max($0.low.z, $0.high.z) }.max() ?? 0
            XCTAssertLessThanOrEqual(highest, 30 + plan.lift - gap + 1e-6, "gap \(gap)")
        }
    }
    func testBottomCorrectionAddsTheFirstLayersBack() throws {
        // A 4 mm block printed straight on the plate: with 0.2 mm of correction it prints 4 layers more, and those
        // print its first layer.
        var part = try box([20, 12, 4])
        var supports = ObjectSupports(enabled: false, settings: s)
        part.supports = supports
        let plain = try PlateSlice(objects: [part], thickness: 0.05, supports: nil)
        supports.settings.bottomCorrection = 0.2; part.supports = supports
        let corrected = try PlateSlice(objects: [part], thickness: 0.05, supports: nil)
        XCTAssertEqual(plain.correction, 0); XCTAssertEqual(corrected.correction, 0.2)
        XCTAssertEqual(corrected.count, plain.count + 4)
        let first = try plain.layer(0).litPixels
        for i in 0..<5 { XCTAssertEqual(try corrected.layer(i).litPixels, first, "layer \(i)") }
        XCTAssertEqual(try corrected.layer(corrected.count - 1).litPixels, try plain.layer(plain.count - 1).litPixels)
        // A part with supports on the same plate: the pad takes the squash, so no correction.
        var supported = try box([10, 10, 4], at: [30, 0, 0]); supported.supports = ObjectSupports(enabled: true, settings: s)
        XCTAssertEqual(SupportScene.bottomCorrection(objects: [part, supported], defaults: nil), 0)
    }
    func testLatticeStandsTipsOnABracedGrid() throws {
        // A plate 25 mm up: with Lattice, tips branch to pillars on the grid via full-width rods and short normal-aligned
        // tips, grid pillars are braced all the way up toward braceGap, and tall anchors tie directly into the grid.
        var lattice = s; lattice.structure = .lattice; lattice.latticeSize = 5
        let part = try box([30, 20, 3], at: [0, 0, 25])
        let classic = try SLASupports.plan([part], settings: s, thickness: 0.1)
        let plan = try SLASupports.plan([part], settings: lattice, thickness: 0.1)
        XCTAssertGreaterThan(plan.trunks.count, 4)
        // Grid pillars stand on the exact lattice grid (no off-grid crowded-sharing trunks).
        let spots = plan.trunks.map { SIMD2($0.x, $0.y) }
        for a in spots { XCTAssertTrue(spots.contains { b in abs(simd_distance(a, b) - lattice.latticeSize) < 1e-6 } || spots.count == 1) }
        XCTAssertGreaterThan(plan.pillars.filter(\.joined).count, plan.pillars.count / 2, "Most tips branch to the grid")
        XCTAssertFalse(plan.branches.isEmpty, "Elevated lattice tips use full-diameter branch rods below short tip cones")
        for b in plan.branches {
            XCTAssertGreaterThan(b.high.z, b.low.z)
            XCTAssertLessThanOrEqual(acos((b.high.z - b.low.z) / simd_distance(b.low, b.high)), SupportLattice.branchLean + 1e-6)
        }
        XCTAssertGreaterThan(plan.braces.count, 0)
        // Braces reach near the top of the lattice trunks (within one vertical cell of the braceGap ceiling).
        let highestBrace = plan.braces.map { max($0.low.z, $0.high.z) }.max() ?? 0
        let ceiling = 25 + plan.lift - lattice.braceGap
        XCTAssertLessThanOrEqual(highestBrace, ceiling + 1e-6)
        XCTAssertGreaterThan(highestBrace, ceiling - lattice.latticeSize - 2, "Lattice braces should climb past trunk tipLength subtraction")
        // Every tall standalone anchor pillar is braced into the lattice rather than standing as an unbraced needle.
        for anchor in plan.pillars where !anchor.joined && anchor.role == .anchor && anchor.top - anchor.bottom > 12 {
            let tied = plan.braces.contains { b in
                (abs(b.low.x - anchor.x) < 1e-6 && abs(b.low.y - anchor.y) < 1e-6)
                    || (abs(b.high.x - anchor.x) < 1e-6 && abs(b.high.y - anchor.y) < 1e-6)
            }
            XCTAssertTrue(tied, "Tall standalone anchor at (\(anchor.x), \(anchor.y)) must be tied into the lattice")
        }
        // Frustums + raft mesh cover the same geometry as full mesh.
        XCTAssertFalse(plan.frustums().isEmpty)
        XCTAssertNotNil(try plan.raftMesh())
        // The same tips as Classic: only how they're held changes.
        XCTAssertEqual(Set(plan.pillars.map { $0.contactPoint }), Set(classic.pillars.map { $0.contactPoint }))
        XCTAssertEqual(plan.diagnostics?.unresolvedStarts, 0)
    }
    func testLatticeTiltedPartStaysClearAndTiesLowStarts() throws {
        var lattice = s; lattice.structure = .lattice; lattice.latticeSize = 5
        var tilted = try box([30, 20, 12])
        tilted.transform.rotation = [30, 15, 0]
        tilted.dropToPlate(); tilted.centerOnPlate()
        let plan = try SLASupports.plan([tilted], settings: lattice, thickness: 0.05)
        XCTAssertEqual(plan.diagnostics?.unresolvedStarts, 0)
        XCTAssertEqual(plan.diagnostics?.unresolvedSurfaceRegions, 0)
        XCTAssertFalse(plan.trunks.isEmpty)
        XCTAssertFalse(plan.braces.isEmpty)
        for brace in plan.braces {
            let run = hypot(brace.high.x - brace.low.x, brace.high.y - brace.low.y)
            XCTAssertGreaterThanOrEqual(atan2(brace.high.z - brace.low.z, run), SupportLattice.minimumBraceAngle - 1e-6)
        }
    }
    func testBranchedForksPillarsOutToTheSameTips() throws {
        // A plate 25 mm up: with Branched, groups of tips share a pillar whose top forks out to them.
        var branched = s; branched.structure = .branched
        let part = try box([40, 30, 3], at: [0, 0, 25])
        let classic = try SLASupports.plan([part], settings: s, thickness: 0.1)
        let plan = try SLASupports.plan([part], settings: branched, thickness: 0.1)
        // The same tips as Classic: only how they're held changes.
        XCTAssertEqual(Set(plan.pillars.map { $0.contactPoint }), Set(classic.pillars.map { $0.contactPoint }))
        XCTAssertEqual(plan.diagnostics?.unresolvedStarts, 0)
        XCTAssertFalse(plan.branches.isEmpty)
        XCTAssertLessThan(plan.shafts.filter { !$0.onPart }.count, classic.shafts.filter { !$0.onPart }.count)
        XCTAssertLessThan(SLASupports.volume(plan), SLASupports.volume(classic))
        let world = SupportGeometry([part]), lift = branched.padThickness + branched.elevation
        func on(_ t: SLASupports.Pillar, _ q: SIMD3<Double>) -> Bool { abs(t.x - q.x) < 1e-6 && abs(t.y - q.y) < 1e-6 }
        // Every rod rises, leans no more than a branch may, stays clear of the part, and starts on a pillar (below its
        // top) or at the end of another rod: following rods down from any tip always reaches a pillar.
        func reachesPillar(_ point: SIMD3<Double>, depth: Int = 0) -> Bool {
            if plan.trunks.contains(where: { on($0, point) && point.z <= $0.top + 1e-6 }) { return true }
            guard depth < 6 else { return false }
            return plan.branches.contains { simd_distance($0.high, point) < 1e-6 && reachesPillar($0.low, depth: depth + 1) }
        }
        for b in plan.branches {
            XCTAssertGreaterThan(b.high.z, b.low.z)
            XCTAssertLessThanOrEqual(acos((b.high.z - b.low.z) / simd_distance(b.low, b.high)), SupportBranches.branchLean + 1e-6)
            XCTAssertTrue(reachesPillar(b.low))
        }
        // Every joined tip is held: by rods down to a pillar, or (shared where crowded) straight on a pillar.
        for p in plan.pillars where p.joined {
            let knee = try XCTUnwrap(p.head?.knee)
            XCTAssertTrue(reachesPillar(knee) || plan.branches.contains { simd_distance($0.high, knee) < 1e-6 && reachesPillar($0.low) })
        }
        XCTAssertGreaterThan(plan.pillars.filter(\.joined).count, plan.pillars.count / 2, "Most tips are on a tree")
        // Tree pillars stand only on grid spots (the finest grid holds them all), braced along rows and columns with
        // crossed braces at the same heights.
        let first = try XCTUnwrap(plan.trunks.first), fine = SupportBranches.gridLevels.last!
        for t in plan.trunks {
            XCTAssertEqual(((t.x - first.x) / fine).rounded() * fine, t.x - first.x, accuracy: 1e-6)
            XCTAssertEqual(((t.y - first.y) / fine).rounded() * fine, t.y - first.y, accuracy: 1e-6)
        }
        let starts = Set(plan.braces.map { ($0.low.z * 1000).rounded() })
        XCTAssertLessThan(starts.count, plan.braces.count / 2, "Braces start at a few shared heights")
        // Clear of the part, except the last bit of a rod where it meets a tip (the tip itself was checked by planning).
        let knees = plan.pillars.compactMap { $0.joined ? $0.head?.knee : nil }
        for b in plan.branches {
            var checked = b
            if knees.contains(where: { simd_distance($0, b.high) < 1e-6 }) {
                let length = simd_distance(b.low, b.high); checked.high -= (b.high - b.low) / length * min(0.6, length / 2)
            }
            XCTAssertTrue(world.isClear(checked, radius: b.radius ?? branched.braceRadius, lift: lift))
        }
        // Braces between the pillars rise at least as far as they run sideways.
        for brace in plan.braces {
            let run = hypot(brace.high.x - brace.low.x, brace.high.y - brace.low.y)
            XCTAssertGreaterThanOrEqual(brace.high.z - brace.low.z, run * tan(.pi / 6) - 1e-6)
        }
        XCTAssertNotNil(try plan.mesh())
    }
    func testRemovingBranchedTipsPrunesOnlyTheirRods() throws {
        var branched = s; branched.structure = .branched
        let plan = try SLASupports.plan([try box([40, 30, 3], at: [0, 0, 25])], settings: branched, thickness: 0.1)
        // One tip removed: only the rods that served it alone go.
        let knees = plan.pillars.compactMap { $0.joined ? $0.head?.knee : nil }
        let twig = try XCTUnwrap(plan.branches.first { b in knees.contains { simd_distance($0, b.high) < 1e-6 }
            && plan.branches.filter { simd_distance($0.low, b.low) < 1e-6 }.count > 1 })
        var edited = plan
        edited.pillars.removeAll { $0.joined && $0.head.map { simd_distance($0.knee, twig.high) < 1e-6 } == true }
        edited.pruneBranches()
        XCTAssertFalse(edited.branches.contains(twig))
        XCTAssertTrue(edited.branches.contains { simd_distance($0.high, twig.low) < 1e-6 } || edited.trunks.contains { abs($0.x - twig.low.x) < 1e-6 && abs($0.y - twig.low.y) < 1e-6 },
                      "The branch its siblings hang from stays")
        XCTAssertGreaterThanOrEqual(edited.branches.count, plan.branches.count - 2)
        XCTAssertEqual(edited.trunks.count, plan.trunks.count)
        // Every tip on one pillar removed: the pillar goes with its branches and the braces to it.
        let trunk = try XCTUnwrap(plan.trunks.first { t in plan.branches.contains { abs($0.low.x - t.x) < 1e-6 && abs($0.low.y - t.y) < 1e-6 } })
        func onTrunk(_ q: SIMD3<Double>) -> Bool { abs(q.x - trunk.x) < 1e-6 && abs(q.y - trunk.y) < 1e-6 }
        // Everything hanging from that pillar, rod by rod.
        var ends = plan.branches.filter { onTrunk($0.low) }.map(\.high), grew = true
        while grew {
            grew = false
            for b in plan.branches where ends.contains(where: { simd_distance($0, b.low) < 1e-6 }) && !ends.contains(where: { simd_distance($0, b.high) < 1e-6 }) {
                ends.append(b.high); grew = true
            }
        }
        edited = plan
        edited.pillars.removeAll { p in p.joined && (onTrunk(SIMD3(p.x, p.y, 0)) || ends.contains { simd_distance($0, p.head?.knee ?? .zero) < 1e-6 }) }
        edited.pruneBranches()
        XCTAssertFalse(edited.trunks.contains { onTrunk(SIMD3($0.x, $0.y, 0)) })
        XCTAssertFalse(edited.branches.contains { onTrunk($0.low) })
        XCTAssertFalse(edited.braces.contains { onTrunk($0.low) || onTrunk($0.high) })
        XCTAssertEqual(edited.trunks.count, plan.trunks.count - 1)
    }
    func testBranchedBracingReachesEverySide() {
        // A pillar with a crowd to one side: braced toward each side, not only to its nearest few (all one way).
        var branched = s; branched.structure = .branched
        let world = SupportGeometry([]), lift = s.padThickness + s.elevation
        let middle = SLASupports.Pillar(x: 0, y: 0, top: 40, bottom: s.padThickness, onPart: false)
        let ring = [(5.0, 0.0), (9.0, 0.5), (9.0, -0.5), (-9.0, 0.0), (0.0, 9.0), (0.0, -9.0)].map {
            SLASupports.Pillar(x: $0.0, y: $0.1, top: 40, bottom: s.padThickness, onPart: false)
        }
        let braces = SupportBranches.braces([middle] + ring, settings: branched, lift: lift, world: world)
        func toward(_ x: Double, _ y: Double) -> Bool {
            braces.contains { b in [b.low, b.high].contains { abs($0.x) < 1e-6 && abs($0.y) < 1e-6 } && [b.low, b.high].contains { abs($0.x - x) < 1e-6 && abs($0.y - y) < 1e-6 } }
        }
        XCTAssertTrue(toward(5, 0)); XCTAssertTrue(toward(-9, 0)); XCTAssertTrue(toward(0, 9)); XCTAssertTrue(toward(0, -9))
        XCTAssertFalse(toward(9, 0.5), "One neighbour per side: the nearer one on that side")
    }
    func testLatticeBracingSurvivesTranslationAcrossHalfCellTies() {
        var lattice = s; lattice.structure = .lattice; lattice.latticeSize = 5
        let world = SupportGeometry([]), lift = s.padThickness+s.elevation
        func braces(offset: Double) -> [SLASupports.Brace] {
            let trunks = [0.0, lattice.latticeSize].map {
                SLASupports.Pillar(x: $0+offset,y: 0,top: 30,bottom: s.padThickness,onPart: false)
            }
            return SupportLattice.braces(trunks,settings: lattice,lift: lift,world: world)
        }
        let original = braces(offset: 0)
        XCTAssertFalse(original.isEmpty)
        for offset in [-7.5, -2.5, 2.5, 1.234] {
            let moved = braces(offset: offset)
            XCTAssertEqual(moved.count,original.count,"Translation \(offset) lost braces")
            for (a,b) in zip(original,moved) {
                XCTAssertLessThan(simd_distance(a.low+SIMD3(offset,0,0),b.low),1e-8)
                XCTAssertLessThan(simd_distance(a.high+SIMD3(offset,0,0),b.high),1e-8)
            }
        }
    }

    func testRejectedLatticeGroupsKeepTheirShaftsAsObstacles() throws {
        var lattice = s; lattice.structure = .lattice; lattice.latticeSize = 5
        // Model bounds anchor grid nodes at 0, 5, 10. Empty collision world isolates
        // support-to-support routing: the protected anchor blocks the first node.
        let object = try box([20,10,1],at: [10,5,30])
        var anchor = SLASupports.Pillar(x: 0,y: 0,top: 20,bottom: s.padThickness,onPart: false)
        anchor.role = .anchor
        func leaning(shaft: Double, contact: Double) -> SLASupports.Pillar {
            var p = SLASupports.Pillar(x: shaft,y: 0,top: 20,bottom: s.padThickness,onPart: false)
            p.head = .init(knee: SIMD3(shaft,0,20),contact: SIMD3(contact,0,26),tip: SIMD3(contact,0,26.1))
            return p
        }
        // When node 0 is rejected its shaft at 4.5 stays, blocking node 5. That
        // rejection restores the shaft at 9.5, which must also block node 10.
        var inputs = [anchor,leaning(shaft: 4.5,contact: 1),leaning(shaft: 9.5,contact: 6),leaning(shaft: 12,contact: 11)]
        inputs[1].shaftRadius = 1.1
        let result = SupportLattice.build(inputs,keepAlone: [],objects: [object],settings: lattice,world: SupportGeometry([]))
        XCTAssertTrue(result.trunks.isEmpty,"A restored shaft must invalidate dependent lattice nodes")
        XCTAssertEqual(result.pillars,inputs,"Rejected branches must retain every original contact and shaft")
        let withoutAnchor = SupportLattice.build(Array(inputs.dropFirst()),keepAlone: [],objects: [object],settings: lattice,world: SupportGeometry([]))
        XCTAssertEqual(withoutAnchor.trunks.count,3,"The same branches are valid without the blocking anchor")
        XCTAssertEqual(withoutAnchor.trunks.first?.shaftRadius,1.1,"A shared trunk must not narrow a thicker branch")
        XCTAssertTrue(withoutAnchor.pillars.allSatisfy(\.joined))
        XCTAssertEqual(withoutAnchor.pillars.map(\.contactPoint),inputs.dropFirst().map(\.contactPoint))
    }

    func testSupportStandingOnAPartTapersAtBothEnds() throws {
        // Inside a hollow, supports stand on its floor: a tip at each end.
        var p = SLASupports.Pillar(x: 0, y: 0, top: 13.5, bottom: 7.5, onPart: true)
        p.tipRadius = 0.25; p.shaftRadius = 0.6
        let plan = SLASupports.Plan(settings: s, lift: 5.5, pillars: [p])
        XCTAssertEqual(plan.discs(at: p.top - 0.01).first?.r ?? 0, 0.25, accuracy: 0.01)
        XCTAssertEqual(plan.discs(at: p.bottom + 0.01).first?.r ?? 0, 0.25, accuracy: 0.01)
        XCTAssertEqual(plan.discs(at: (p.top + p.bottom) / 2).first?.r ?? 0, 0.6)
        XCTAssertNil(plan.discs(at: p.top + 0.5).first)
    }

    func testSupportedExportReadsBackWithPadPillarsAndPart() throws {
        let template = try PrinterProfile(template: PP1File(archive: ZipArchive(data: PP1WriterTests.template()))) // 1 mm pixels, 0.5 mm layers.
        var settings = s; settings.spacing = 6
        let file = try PP1File(archive: ZipArchive(data: PlateExport.exportWithSupports([try box([20, 12, 4])], printer: template,
                                                                                       settings: settings, antialias: false)))
        XCTAssertEqual(file.layers.count, 18) // (4 mm part + 5.0 mm lift) / 0.5 mm.
        let pad = try file.layer(0).litPixels, pillars = try file.layer(5).litPixels, part = try file.layer(15).litPixels
        XCTAssertGreaterThan(pad, 20 * 12)          // Pad discs reach past the part's footprint.
        XCTAssertGreaterThan(pillars, 0); XCTAssertLessThan(pillars, 20 * 12 / 2) // Thin pillars only.
        XCTAssertEqual(part, 20 * 12)               // Above the tips, just the part.
    }

    func testTiltedPartsUseTheOverhangAngle() throws {
        // Tilted 20°: the bottom face is flatter than 45°, so it is supported across its whole area.
        var shallow = try box([30, 20, 4]); shallow.transform.rotation.x = 20; shallow.dropToPlate()
        let a = try SLASupports.plan([shallow], settings: s, thickness: 0.05)
        XCTAssertGreaterThan(a.pillars.count, 40)
        // Tilted 60°: the bottom gets sparser attachment while its lowest edge retains a row of tips along X.
        var steep = try box([30, 20, 4]); steep.transform.rotation.x = 60; steep.dropToPlate()
        let b = try SLASupports.plan([steep], settings: s, thickness: 0.05)
        let low = b.pillars.filter { ($0.contactZ ?? $0.top) < b.lift + 0.1 }
        XCTAssertGreaterThanOrEqual(low.count, 10)
        XCTAssertLessThan(b.pillars.count, a.pillars.count)
        XCTAssertTrue(b.pillars.contains { $0.top > b.lift+5 }, "Steep undersides still need distributed attachment")
        XCTAssertEqual((low.map(\.x).max() ?? 0) - (low.map(\.x).min() ?? 0), 29, accuracy: 0.5) // Spans the whole edge.
    }
}

final class SupportPreviewTests: XCTestCase {
    func testPresetsAndValidation() {
        XCTAssertEqual(SLASupports.Settings.classic(preset: .medium), SLASupports.Settings.classic())
        XCTAssertEqual(SLASupports.Settings.classic(preset: .heavy).preset, .heavy)
        var custom = SLASupports.Settings.classic(); custom.spacing = 3.3
        XCTAssertNil(custom.preset); XCTAssertTrue(custom.isValid)
        custom.tipRadius = 0.8 // Wider than the 0.75 mm pillar.
        XCTAssertFalse(custom.isValid)
        XCTAssertTrue(SLASupports.Settings.Preset.allCases.allSatisfy { SLASupports.Settings.classic(preset: $0).isValid })
        let light = SLASupports.Settings.classic(preset: .light), medium = SLASupports.Settings.classic(preset: .medium), heavy = SLASupports.Settings.classic(preset: .heavy)
        XCTAssertLessThan(light.tipRadius, medium.tipRadius)
        XCTAssertLessThan(medium.tipRadius, heavy.tipRadius)
        XCTAssertLessThan(light.pillarRadius, medium.pillarRadius)
        XCTAssertLessThan(medium.pillarRadius, heavy.pillarRadius)
        XCTAssertGreaterThan(light.spacing, medium.spacing)
        XCTAssertGreaterThan(medium.spacing, heavy.spacing)
        XCTAssertLessThan(light.braceRadius, heavy.braceRadius)
    }

    func testPreviewMeshSitsBelowThePartInPlateSpace() throws {
        let cap = SceneObject(name: "cap", mesh: .calibrationBlock()) // 30 × 20 × 40, resting on the plate.
        let plan = try SLASupports.plan([cap], settings: .classic(), thickness: 0.05)
        let mesh = try XCTUnwrap(try plan.mesh())
        XCTAssertEqual(mesh.bounds.minimum.z, Float(-plan.lift), accuracy: 1e-4) // Pad bottom at the lowered plate.
        XCTAssertEqual(mesh.bounds.maximum.z, Float(plan.settings.tipDepth), accuracy: 0.01) // Tips run into the underside.
        XCTAssertGreaterThan(SLASupports.volume(plan), 0)
        XCTAssertNil(try SLASupports.Plan(settings: .classic(), lift: 6, pillars: []).mesh())
    }

    func testShortPillarsStillMakeAValidMesh() throws {
        let s = SLASupports.Settings.classic()
        let plan = SLASupports.Plan(settings: s, lift: 6, pillars: [
            .init(x: 0, y: 0, top: 1.5, bottom: 1, onPart: false),        // Shorter than a tip.
            .init(x: 5, y: 0, top: 8.2, bottom: 7, onPart: true),         // Exactly one tip length.
            .init(x: 10, y: 0, top: 9, bottom: 7, onPart: true)])         // Two tips, no shaft.
        XCTAssertNoThrow(try plan.mesh())
    }

    func testPlanningIsDeterministic() throws {
        var tilted = SceneObject(name: "t", mesh: .calibrationBlock()); tilted.transform.rotation = SIMD3(25, 10, 5); tilted.dropToPlate()
        let first = try SLASupports.plan([tilted], settings: .classic(), thickness: 0.05)
        for _ in 0..<3 { XCTAssertEqual(try SLASupports.plan([tilted], settings: .classic(), thickness: 0.05).pillars, first.pillars) }
    }
}

final class BracingTests: XCTestCase {
    private func box(_ size: SIMD3<Float>, at offset: SIMD3<Float> = .zero) throws -> SceneObject {
        let unit = Mesh.calibrationBlock()
        let positions = unit.positions.map { p in SIMD3(p.x / 30 * size.x, p.y / 20 * size.y, p.z / 40 * size.z) + offset }
        return SceneObject(name: "box", mesh: try Mesh(positions: positions, indices: unit.indices))
    }

    func testTallPillarsAreBracedAt45Degrees() throws {
        let plan = try SLASupports.plan([try box([20, 20, 2], at: [0, 0, 20])], settings: .classic(), thickness: 0.1)
        XCTAssertFalse(plan.braces.isEmpty)
        let s = plan.settings, positions = Set(plan.shafts.map { SIMD2($0.x, $0.y) })
        for b in plan.braces {
            XCTAssertEqual(b.high.z - b.low.z, hypot(b.high.x - b.low.x, b.high.y - b.low.y), accuracy: 1e-9) // 45°.
            XCTAssertTrue(positions.contains(SIMD2(b.low.x, b.low.y)) && positions.contains(SIMD2(b.high.x, b.high.y)))
            XCTAssertGreaterThanOrEqual(b.low.z, s.padThickness + 0.5)
            // Stays below the top of both shafts it connects (trunks carry branches from their top, not a tip cone).
            let ends = plan.shafts.filter { ($0.x == b.low.x && $0.y == b.low.y) || ($0.x == b.high.x && $0.y == b.high.y) }
            let ceiling = ends.map { $0.isTrunk ? $0.top - s.braceRadius : $0.top - s.tipLength - 1 }.min()!
            XCTAssertLessThanOrEqual(b.high.z, ceiling + 1e-9)
        }
        XCTAssertNoThrow(try plan.mesh())
        let b = plan.braces[0]
        XCTAssertEqual(plan.discs(at: (b.low.z + b.high.z) / 2).count, plan.shafts.count + 3 * plan.braces.filter { $0.low.z <= (b.low.z + b.high.z) / 2 && $0.high.z >= (b.low.z + b.high.z) / 2 }.count)
    }

    func testClassicHexTrunksBraceEachOtherAndAvoidFlatFins() throws {
        // 30 × 30 floating plate produces multiple 9 mm hex trunks plus an edge perimeter.
        let plan = try SLASupports.plan([try box([30, 30, 2], at: [0, 0, 22])], settings: .classic(), thickness: 0.1)
        let s = plan.settings
        XCTAssertGreaterThanOrEqual(plan.trunks.count, 2)
        XCTAssertFalse(plan.branches.isEmpty, "Classic bundled tips should connect via full-diameter branch rods")
        // Neighboring 9 mm hex trunks must brace directly to each other even though 9 mm > braceSpan (6 mm).
        let trunkSet = Set(plan.trunks.map { SIMD2($0.x, $0.y) })
        let trunkToTrunk = plan.braces.filter {
            trunkSet.contains(SIMD2($0.low.x, $0.low.y)) && trunkSet.contains(SIMD2($0.high.x, $0.high.y))
        }
        XCTAssertFalse(trunkToTrunk.isEmpty, "Bundled 9 mm hex trunks should brace to neighboring trunks")
        XCTAssertTrue(trunkToTrunk.contains { hypot($0.high.x - $0.low.x, $0.high.y - $0.low.y) > s.braceSpan })
        // Synthetic edge row + interior pillar: edge pillar must brace inward (non-collinear) rather than only along X.
        let row = [
            SLASupports.Pillar(x: 0, y: 0, top: 20, bottom: 1, onPart: false),
            SLASupports.Pillar(x: 3, y: 0, top: 20, bottom: 1, onPart: false),
            SLASupports.Pillar(x: 6, y: 0, top: 20, bottom: 1, onPart: false),
            SLASupports.Pillar(x: 3, y: 4, top: 20, bottom: 1, onPart: false),
        ]
        let rowBraces = SLASupports.braces(for: row, settings: s, lift: 5.5, world: SupportGeometry([]))
        XCTAssertTrue(rowBraces.contains { abs($0.high.y - $0.low.y) > 3 }, "Middle edge pillar should tie inward in Y")
        // Slender 13 mm tall pillars (with 3 mm flexible base zone + top tip gap) still receive stabilizing braces.
        let mediumHeight = [
            SLASupports.Pillar(x: 0, y: 0, top: 14, bottom: 1, onPart: false),
            SLASupports.Pillar(x: 3, y: 0, top: 14, bottom: 1, onPart: false),
        ]
        XCTAssertFalse(SLASupports.braces(for: mediumHeight, settings: s, lift: 5.5, world: SupportGeometry([])).isEmpty)
    }

    func testShortPillarsAndDisabledBracingHaveNoBraces() throws {
        XCTAssertTrue(try SLASupports.plan([try box([20, 20, 2])], settings: .classic(), thickness: 0.1).braces.isEmpty)
        var off = SLASupports.Settings.classic(); off.bracing = false
        XCTAssertTrue(try SLASupports.plan([try box([20, 20, 2], at: [0, 0, 20])], settings: off, thickness: 0.1).braces.isEmpty)
    }

    func testBracesKeepClearOfThePart() throws {
        let plan = try SLASupports.plan([try box([4, 4, 20]), try box([20, 20, 2], at: [0, 0, 20])], settings: .classic(), thickness: 0.1)
        XCTAssertFalse(plan.braces.isEmpty)
        let reach = 2 + plan.settings.braceRadius
        for b in plan.braces { for i in 0...20 {
            let p = b.low + (b.high - b.low) * (Double(i) / 20)
            XCTAssertFalse(abs(p.x) < reach && abs(p.y) < reach && p.z - plan.lift < 20, "brace passes through the stem at \(p)")
        } }
    }

    func testOlderSavedSettingsStillLoad() throws {
        let saved = #"{"elevation":7,"padThickness":1,"padMargin":2,"pillarRadius":0.5,"tipRadius":0.2,"tipLength":1.2,"spacing":3.5,"overhangAngle":45}"#
        let settings = try JSONDecoder().decode(SLASupports.Settings.self, from: Data(saved.utf8))
        XCTAssertEqual(settings.spacing, 3.5); XCTAssertEqual(settings.elevation, 7)
        XCTAssertTrue(settings.bracing); XCTAssertEqual(settings.braceRadius, SLASupports.Settings.classic().braceRadius); XCTAssertTrue(settings.isValid)
    }
}

final class SupportLoadTests: XCTestCase {
    private func box(_ size: SIMD3<Float>) throws -> SceneObject {
        let unit = Mesh.calibrationBlock()
        let mesh = try Mesh(positions: unit.positions.map { SIMD3($0.x / 30 * size.x, $0.y / 20 * size.y, $0.z / 40 * size.z) }, indices: unit.indices)
        return SceneObject(name: "box", mesh: mesh)
    }
    private func contactArea(_ plan: SLASupports.Plan) -> Double {
        plan.pillars.filter { !$0.onPart }.reduce(0) { $0 + .pi * pow($1.tipRadius ?? plan.settings.tipRadius, 2) }
    }

    func testALowestEdgeGetsAStraightEvenRowRightUnderIt() throws {
        var object = SceneObject(name: "Block", mesh: .calibrationBlock())
        object.transform.rotation = SIMD3(45, 0, 0); object.centerOnPlate()
        let plan = try SLASupports.plan([object], settings: .classic(preset: .medium), thickness: 0.05)
        let low = (object.worldBounds.minimum.z, plan.lift)
        let row = plan.pillars.filter { abs($0.contactPoint.z - Double(low.0) - low.1) < 0.01 }.sorted { $0.x < $1.x }
        XCTAssertGreaterThanOrEqual(row.count, 13)
        XCTAssertTrue(row.allSatisfy { $0.head == nil }, "Every tip goes straight up")
        XCTAssertEqual(Set(row.map { ($0.y * 1000).rounded() }).count, 1, "All on the same line")
        let gaps = zip(row, row.dropFirst()).map { $1.x - $0.x }
        XCTAssertEqual(gaps.max()!, gaps.min()!, accuracy: 0.01, "Evenly spaced")
        let lowest = Double(low.0) + low.1
        let beside = plan.pillars.filter { $0.contactPoint.z > lowest + 0.01 && $0.contactPoint.z < lowest + 2.5 }
        XCTAssertGreaterThanOrEqual(beside.count, 2 * row.count - 6, "A row up each side")
        XCTAssertFalse(plan.pillars.contains { $0.contactPoint.z > lowest + 0.01 && $0.contactPoint.z < lowest + 1 }, "Nothing crowding the edge")
    }

    func testEdgeRowFollowsTheSpacingSetting() throws {
        let block = try box([30, 30, 10])
        func side(_ spacing: Double) throws -> (count: Int, gap: Double) {
            var settings = SLASupports.Settings.classic(preset: .medium); settings.spacing = spacing
            let plan = try SLASupports.plan([block], settings: settings, thickness: 0.05)
            let ys = plan.pillars.filter { $0.ownPillar && $0.contactPoint.x < Double(block.worldBounds.minimum.x) + 2 }.map(\.contactPoint.y).sorted()
            let gaps = zip(ys, ys.dropFirst()).map { $1 - $0 }
            XCTAssertLessThan(gaps.max()! - gaps.min()!, 0.05, "Evenly spaced at \(spacing) mm")
            return (ys.count, gaps[0])
        }
        let usual = try side(3), wide = try side(6), tight = try side(2)
        XCTAssertEqual(usual.count, 15)
        XCTAssertEqual(usual.gap, 2, accuracy: 0.1, "Two thirds of 3 mm")
        XCTAssertEqual(wide.gap, 4, accuracy: 0.2, "Two thirds of 6 mm")
        XCTAssertGreaterThan(tight.count, usual.count, "Closer spacing gives more edge tips")
        XCTAssertGreaterThanOrEqual(tight.gap, 2 * 0.75 + 0.3 - 0.01, "But never closer than the pillars can stand")
    }

    func testPresetsUseTheSizesKnownToWorkOnThePrinter() throws {
        let block = try box([30, 20, 40]) // 600 mm² flat underside.
        let expected: [SLASupports.Settings.Preset: (tip: Double, depth: Double, pillar: Double, spacing: Double, brace: Double)] = [
            .light: (0.3, 0.2, 1.2, 3.2, 0.6),
            .medium: (0.35, 0.25, 1.5, 3.0, 0.65),
            .heavy: (0.45, 0.35, 1.6, 2.5, 0.8),
        ]
        for preset in SLASupports.Settings.Preset.allCases {
            let settings = SLASupports.Settings.classic(preset: preset), want = try XCTUnwrap(expected[preset])
            XCTAssertEqual(settings.tipRadius * 2, want.tip, accuracy: 1e-9)
            XCTAssertEqual(settings.tipDepth, want.depth, accuracy: 1e-9)
            XCTAssertEqual(settings.pillarRadius * 2, want.pillar, accuracy: 1e-9)
            XCTAssertEqual(settings.spacing, want.spacing, accuracy: 1e-9)
            XCTAssertEqual(settings.braceRadius * 2, want.brace, accuracy: 1e-9)
            XCTAssertEqual(settings.edgeOffset, 0.5, accuracy: 1e-9)
            let plan = try SLASupports.plan([block], settings: settings, thickness: 0.05)
            XCTAssertEqual(plan.settings, settings) // The chosen level is preserved for the panel and caches.
            XCTAssertEqual(plan.diagnostics?.largestFlatStep ?? 0, 600, accuracy: 40)
            XCTAssertTrue(plan.pillars.contains { $0.role == .reinforcement }, "a large flat start keeps its spread of contacts")
        }
    }

    func testEveryCopyOfAFlatPartIsReported() throws {
        // Three separate blocks, each with a 600 mm² flat start: each one is a "large area starts at once", not just the first.
        let blocks = try [-50, 0, 50].map { x in
            var block = try box([30, 20, 40]); block.transform.position.x = Float(x); return block
        }
        let plan = try SLASupports.plan(blocks, settings: SLASupports.Settings.classic(), thickness: 0.05)
        let points = try XCTUnwrap(plan.diagnostics?.largeFlatPoints)
        XCTAssertEqual(points.count, 3)
        XCTAssertEqual(Set(points.map { Int(($0.x / 50).rounded()) }), [-1, 0, 1])
    }

    func testSeparatePartsKeepTheirOwnPadsWhenSliced() throws {
        // Two blocks close together but planned as separate groups: slicing prints each group's own pad, as the
        // preview shows them, rather than one pad laid out again that joins them.
        let settings = SLASupports.Settings.classic()
        let blocks = try [-25.0, 25.0].map { x in
            var block = try box([30, 20, 40]); block.transform.position.x = Float(x); return block
        }
        let groups = SupportPreviewCache.groups(blocks, settings: settings)
        XCTAssertEqual(groups.count, 2)
        let plate = try SLASupports.plan(blocks, settings: settings, thickness: 0.05)
        let own = try groups.map { try SLASupports.plan($0, settings: settings, thickness: 0.05) }
        let z = settings.padThickness / 2
        XCTAssertEqual(plate.discs(at: z).count, own.reduce(0) { $0 + $1.discs(at: z).count })
        XCTAssertEqual(Set(plate.discs(at: z).map { [$0.x, $0.y, $0.r] }), Set(own.flatMap { $0.discs(at: z) }.map { [$0.x, $0.y, $0.r] }))
    }

    func testATipStaysAtItsContactWidthThroughThePart() throws {
        let plan = try SLASupports.plan([try box([20, 20, 10])], settings: .classic(preset: .light), thickness: 0.05)
        let pillar = try XCTUnwrap(plan.pillars.first { $0.head == nil && $0.role != .anchor })
        let surface = try XCTUnwrap(pillar.contactZ)
        XCTAssertEqual(pillar.top - surface, plan.settings.tipDepth, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(pillar.radius(at: surface, settings: plan.settings)), 0.15, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(pillar.radius(at: pillar.top, settings: plan.settings)), 0.15, accuracy: 1e-9)
        // Below the surface, the tip tapers gently from its slimmed shoulder (~0.83× shaft) over tipLength.
        let shoulderZ = surface - plan.settings.tipLength
        XCTAssertEqual(try XCTUnwrap(pillar.radius(at: shoulderZ, settings: plan.settings)), pillar.tipShoulderRadius(settings: plan.settings), accuracy: 1e-9)
        XCTAssertLessThan(pillar.tipShoulderRadius(settings: plan.settings), pillar.shaftRadius ?? plan.settings.pillarRadius)
    }

    func testSmallPartsAreNotInflatedAndTiltingReducesTheFlatStep() throws {
        let small = try SLASupports.plan([try box([5, 5, 5])], settings: .classic(preset: .light), thickness: 0.05)
        XCTAssertLessThan(small.pillars.count, 15)
        XCTAssertFalse(small.pillars.contains { $0.role == .reinforcement })
        var tilted = try box([30, 20, 40]); tilted.transform.rotation.x = 35; tilted.dropToPlate()
        let plan = try SLASupports.plan([tilted], settings: .classic(), thickness: 0.05)
        XCTAssertLessThan(plan.diagnostics?.largestFlatStep ?? 1000, 50)
    }

    func testPadGapsAreClosedButOutlineIsKept() throws {
        // Three discs just touching around a central gap.
        let r = 2.7, d = 2 * r * 0.98
        let ring = [SIMD2(0, 0), SIMD2(d, 0), SIMD2(d / 2, d * 0.866)]
        let pad = try SupportRaft.layout(centers: ring, radius: r, height: 1, pillarRadius: 0.5, beveled: true)
        XCTAssertEqual(pad.pieces.count, 1)
        let discs = pad.pieces[0].centers
        XCTAssertTrue(discs.contains { simd_distance($0, SIMD2(d / 2, d * 0.2887)) <= r }, "The gap in the middle is covered")
        XCTAssertTrue(ring.allSatisfy { discs.contains($0) }, "Every pillar keeps a disc of its own")
        XCTAssertFalse(discs.contains { simd_distance($0, SIMD2(d / 2, -2 * r)) <= r }, "Nothing grows well past the pillars")
    }

    func testAutomaticPillarsNeverTouchOnAFlatFace() throws {
        let block = try box([30, 30, 10])
        for preset in SLASupports.Settings.Preset.allCases {
            let settings = SLASupports.Settings.classic(preset: preset)
            let plan = try SLASupports.plan([block], settings: settings, thickness: 0.05)
            let shafts = plan.pillars.filter { !$0.joined }
            for (i, a) in shafts.enumerated() { for b in shafts[(i+1)...] {
                let gap = simd_distance(SIMD2(a.x, a.y), SIMD2(b.x, b.y)) - (a.shaftRadius ?? settings.pillarRadius) - (b.shaftRadius ?? settings.pillarRadius)
                XCTAssertGreaterThan(gap, 0, "\(preset.rawValue) pillars touch")
            } }
            XCTAssertEqual(plan.diagnostics?.unresolvedSurfaceRegions, 0, preset.rawValue)
        }
    }
    func testTiltedCubeIsFullyReached() throws {
        for preset in SLASupports.Settings.Preset.allCases { for angle: Float in [20, 30, 45, 60] {
            var cube = SceneObject(name: "Cube", mesh: try box([30, 30, 30]).mesh)
            cube.transform.rotation = SIMD3(angle, 0, 0); cube.centerOnPlate(); cube.dropToPlate()
            let plan = try SLASupports.plan([cube], settings: .classic(preset: preset), thickness: 0.05)
            XCTAssertEqual(plan.diagnostics?.unresolvedSurfaceRegions, 0, "\(preset.rawValue) at \(angle)°")
            XCTAssertEqual(plan.diagnostics?.unresolvedStarts, 0, "\(preset.rawValue) at \(angle)°")
        } }
    }
    func testSlightlyTiltedCubeHasNoIslands() throws {
        for preset in SLASupports.Settings.Preset.allCases { for rotation: SIMD3<Float> in [[8, 3, 0], [3, 8, 0], [10, 0, 0], [6, 6, 0]] {
            let settings = SLASupports.Settings.classic(preset: preset)
            var cube = SceneObject(name: "Cube", mesh: try box([30, 30, 30]).mesh)
            cube.transform.rotation = rotation; cube.centerOnPlate(); cube.dropToPlate()
            cube.supports = ObjectSupports(enabled: true, settings: settings)
            let slice = try PlateSlice(objects: [cube], thickness: 0.05, supports: settings)
            var previous: LayerRaster?
            for layer in 0..<min(slice.count, 200) {
                let raster = try slice.layer(layer)
                XCTAssertEqual(try IslandAnalysis.inspect(raster, previous: previous).count, 0, "\(preset.rawValue) \(rotation) layer \(layer)")
                previous = raster
            }
        } }
    }
    func testInteriorTipsOnAFlatFaceAreSpreadOut() throws {
        let block = try box([30, 30, 10])
        for preset in SLASupports.Settings.Preset.allCases {
            let settings = SLASupports.Settings.classic(preset: preset)
            let plan = try SLASupports.plan([block], settings: settings, thickness: 0.05)
            let inner = plan.pillars.filter { $0.role == .overhang || $0.role == .reinforcement }
            XCTAssertFalse(inner.isEmpty, preset.rawValue)
            for (i, a) in inner.enumerated() { for b in inner[(i+1)...] {
                XCTAssertGreaterThanOrEqual(simd_distance(a.contactPoint, b.contactPoint), min(settings.spacing * 2 / 3, max(settings.spacing * 0.9, 2 * settings.pillarRadius + 0.3) * 0.85) - 1e-6, preset.rawValue)
            } }
        }
    }
    func testFlatFaceGetsAnEvenRowOfTipsAlongItsEdge() throws {
        let block = try box([30, 30, 10])
        let plan = try SLASupports.plan([block], settings: .classic(preset: .light), thickness: 0.05)
        let b = block.worldBounds
        func edge(_ p: SIMD3<Double>) -> Double {
            min(p.x - Double(b.minimum.x), Double(b.maximum.x) - p.x, p.y - Double(b.minimum.y), Double(b.maximum.y) - p.y)
        }
        let row = plan.pillars.filter { !$0.isTrunk && edge($0.contactPoint) < 1.2 }
        XCTAssertGreaterThanOrEqual(row.count, 34, "About 116 mm of ring at 3 mm spacing")
        XCTAssertTrue(row.allSatisfy { $0.ownPillar && !$0.joined }, "Each edge tip keeps its own pillar, so the pillars follow the edge too")
        XCTAssertFalse(plan.pillars.contains { $0.ownPillar && edge($0.contactPoint) > 3 }, "No edge row out in the middle of the face")
        // Along one side, neighbours are evenly spaced.
        let side = row.filter { $0.contactPoint.y - Double(b.minimum.y) < 1.2 }.map(\.contactPoint.x).sorted()
        let gaps = zip(side, side.dropFirst()).map { $1 - $0 }
        XCTAssertLessThan(gaps.max()! - gaps.min()!, 1, "Evenly spaced: \(gaps)")
        // A tip in each corner, so the base stays square.
        for corner in [SIMD2(b.minimum.x, b.minimum.y), SIMD2(b.maximum.x, b.minimum.y), SIMD2(b.minimum.x, b.maximum.y), SIMD2(b.maximum.x, b.maximum.y)] {
            XCTAssertTrue(row.contains { simd_distance(SIMD2($0.contactPoint.x, $0.contactPoint.y), SIMD2<Double>(corner)) < 2 }, "\(corner)")
        }
    }
    func testStartsGetLargerTipsAndLowestPointsGetMoreTips() throws {
        let block = try box([30, 20, 40])
        for preset in SLASupports.Settings.Preset.allCases {
            let settings = SLASupports.Settings.classic(preset: preset)
            let plan = try SLASupports.plan([block], settings: settings, thickness: 0.05)
            XCTAssertEqual(Set(plan.pillars.compactMap(\.shaftRadius)), [settings.pillarRadius], "\(preset)")
            XCTAssertEqual(Set(plan.pillars.filter { $0.role != .anchor }.compactMap(\.tipRadius)), [settings.tipRadius], "\(preset)")
            XCTAssertEqual(Set(plan.pillars.filter { $0.role == .anchor }.compactMap(\.tipRadius)),
                           [settings.tipRadius * AdaptiveSupportPlanner.startTipScale], "\(preset): a start's tip is a size larger")
            let anchor = try XCTUnwrap(plan.pillars.first { $0.role == .anchor })
            let around = plan.pillars.filter {
                let distance = simd_distance($0.contactPoint, anchor.contactPoint)
                return distance > 0 && distance <= 2.2
            }
            XCTAssertEqual(around.count, 6, "\(preset) gets a ring of tips at its lowest point")
        }
    }
}

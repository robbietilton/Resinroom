import XCTest
import simd
@testable import ResinroomCore

final class SupportPadEdgeTests: XCTestCase {
    private func layout(_ centers: [SIMD2<Double>] = [.zero],radius: Double = 3,height: Double = 1,pillar: Double = 0.5,beveled: Bool = true,perforated: Bool = false) throws -> SupportRaft.Layout {
        try SupportRaft.layout(centers: centers,radius: radius,height: height,pillarRadius: pillar,beveled: beveled,perforated: perforated)
    }
    func testTaperHasSmallerBottomAndSharedPreviewSliceProfile() throws {
        let pad = try layout([[-1.5,0],[1.5,0]])
        XCTAssertEqual(pad.pieces.count,1)
        XCTAssertGreaterThan(pad.pieces[0].inset,0)
        XCTAssertLessThan(pad.discs(at: 0)[0].r,pad.discs(at: 0.99)[0].r)
        let mesh = try XCTUnwrap(pad.mesh(bottom: 0))
        let slicer = try MeshSlicer(objects: [SceneObject(name: "Pad",mesh: mesh)])
        let raster = PlateRaster(width: 256,height: 256,pitchX: 0.05,pitchY: 0.05)
        for index in [0,4,9] {
            let z = (Double(index)+0.5)*0.1
            let preview = slicer.layer(index,thickness: 0.1,raster: raster)
            let printLayer = MeshSlicer.rasterize([],discs: pad.discs(at: z),raster: raster,subrows: 1)
            // Preview uses a tessellated boundary; print masks use analytic circles.
            XCTAssertLessThan(abs(Double(preview.litPixels)-Double(printLayer.litPixels))/Double(printLayer.litPixels),0.015)
        }
    }
    private func rectFootprint(halfX: Double, halfY: Double) throws -> SupportRaft.Footprint {
        let c: [SIMD3<Double>] = [SIMD3(-halfX,-halfY,5),SIMD3(halfX,-halfY,5),SIMD3(halfX,halfY,5),SIMD3(-halfX,halfY,5)]
        return try XCTUnwrap(SupportRaft.footprint(of: [(c[0],c[1],c[2]),(c[0],c[2],c[3])]))
    }
    func testUniformBevelInsetsLongAndShortEdgesEqually() throws {
        // A wide 80 x 16 mm rectangular raft: both X and Y edges must inset by the full ~40° bevel (~0.6 mm at 0.5 mm height).
        let centers = [SIMD2(-40.0,-8.0),SIMD2(40,-8),SIMD2(40,8),SIMD2(-40,8),SIMD2(0,0)]
        let footprint = try rectFootprint(halfX: 40, halfY: 8)
        let pad = try SupportRaft.layout(centers: centers,radius: 2.75,height: 0.5,pillarRadius: 0.75,beveled: true,perforated: false,footprints: [footprint])
        XCTAssertEqual(pad.pieces.count,1)
        let piece = pad.pieces[0]
        XCTAssertEqual(piece.inset,0.6,accuracy: 1e-6)
        let topXs = piece.edges.flatMap { [$0.a.x,$0.b.x] }, botXs = piece.bottomEdges.flatMap { [$0.a.x,$0.b.x] }
        let topYs = piece.edges.flatMap { [$0.a.y,$0.b.y] }, botYs = piece.bottomEdges.flatMap { [$0.a.y,$0.b.y] }
        XCTAssertEqual(topXs.max()!-botXs.max()!,0.6,accuracy: 0.05,"Short end insets by full 0.6 mm")
        XCTAssertEqual(topYs.max()!-botYs.max()!,0.6,accuracy: 0.05,"Long side also insets by full 0.6 mm")
    }
    func testCircularPerforationsPreserveRimPillarCollarsAndMatchPreviewSlice() throws {
        let pillars = [SIMD2(-18.0,-12.0),SIMD2(18,-12),SIMD2(18,12),SIMD2(-18,12),SIMD2(0,0)]
        let footprint = try rectFootprint(halfX: 18, halfY: 12)
        let solid = try SupportRaft.layout(centers: pillars,radius: 2.75,height: 0.5,pillarRadius: 0.75,beveled: true,perforated: false,footprints: [footprint])
        let perf = try SupportRaft.layout(centers: pillars,radius: 2.75,height: 0.5,pillarRadius: 0.75,beveled: true,perforated: true,footprints: [footprint])
        let piece = try XCTUnwrap(perf.pieces.first)
        XCTAssertEqual(perf.pieces.count,1)
        XCTAssertGreaterThan(piece.holes.count,25,"Open interior should get a dense hex honeycomb")
        XCTAssertEqual(piece.holeRadius,2.0,accuracy: 1e-6)
        XCTAssertLessThan(perf.volume,solid.volume*0.60,"Hex honeycomb should remove at least 40% of raft volume")
        // Localized pillar feet keep solid resin directly under every pillar and never float detached inside a hex hole.
        XCTAssertEqual(piece.feet.count,pillars.count)
        let inradius = piece.holeRadius * sqrt(3) / 2
        for hole in piece.holes {
            for f in piece.feet {
                let dx = abs(f.center.x - hole.x), dy = abs(f.center.y - hole.y)
                let proj = max(dx, 0.5 * dx + sqrt(3) / 2 * dy)
                XCTAssertLessThanOrEqual(inradius - proj, f.radius - 0.29, "Pillar foot must solidly connect to hex web instead of floating inside a hole")
            }
        }
        let discsAtMid = perf.discs(at: 0.25)
        for p in pillars {
            XCTAssertTrue(discsAtMid.contains { $0.foot && !$0.cuts && simd_distance(SIMD2($0.x,$0.y),p) < 1e-6 && $0.r >= 0.75 + 0.25 })
        }
        // Preview 3D mesh and analytic slicer agree on perforated layers (both pixel and PWSZ outline).
        let mesh = try XCTUnwrap(perf.mesh(bottom: 0))
        let slicer = try MeshSlicer(objects: [SceneObject(name: "PerfPad",mesh: mesh)])
        let raster = PlateRaster(width: 512,height: 512,pitchX: 0.1,pitchY: 0.1)
        let preview = slicer.layer(2,thickness: 0.1,raster: raster)
        let sliced = MeshSlicer.rasterize([],discs: discsAtMid,raster: raster,subrows: 1)
        XCTAssertLessThan(abs(Double(preview.litPixels)-Double(sliced.litPixels))/Double(sliced.litPixels),0.025)
        let pwsz = MeshSlicer.outline([],discs: discsAtMid,raster: raster)
        let decoded = try PWSZ.rasterize(PWSZ.encode(pwsz.edges,loops: pwsz.loops),on: raster)
        XCTAssertLessThan(abs(Double(decoded.litPixels)-Double(sliced.litPixels))/Double(sliced.litPixels),0.02)

        // Dense lattice pillars still preserve high-openness honeycomb around localized pillar feet.
        let latticePillars = (0...4).flatMap { ix in (0...3).map { iy in SIMD2(Double(ix)*7, Double(iy)*7) } }
        let latticePad = try SupportRaft.layout(centers: latticePillars,radius: 2.75,height: 0.5,pillarRadius: 0.75,beveled: true,
                                                perforated: true,latticeOrigin: .zero,latticePitch: 7.0)
        XCTAssertGreaterThanOrEqual(latticePad.pieces[0].holes.count, 20, "Lattice base should stay richly perforated")
        XCTAssertEqual(latticePad.pieces[0].holeRadius, 2.0, accuracy: 1e-6)
        XCTAssertGreaterThan(latticePad.pieces[0].cutArea / latticePad.pieces[0].bottomArea, 0.35)
    }
    func testCompoundTiltedLeadingEdgeGetsTighterSupportThanTrailingEdge() throws {
        // A 22 x 16 x 2 mm tile tilted 35° X and 15° Y (projected area ~278 mm²): BOTH leading edges
        // meeting at the lowest corner (~15° and ~35° climb) must get dense, unbroken support hugging
        // the geometric edge, with no wide middle gap, while upper trailing edges stay sparse.
        let base = Mesh.calibrationBlock()
        let mesh = try Mesh(positions: base.positions.map { SIMD3($0.x * (22.0 / 30.0), $0.y * (16.0 / 20.0), $0.z * (2.0 / 40.0)) }, indices: base.indices)
        var tile = SceneObject(name: "Tile", mesh: mesh)
        tile.transform.rotation = SIMD3(35, 15, 0)
        tile.dropToPlate()
        let plan = try SLASupports.plan([tile], settings: .init(preset: .light), thickness: 0.05)
        let inv = tile.transform.matrix.inverse
        let localContacts: [SIMD3<Double>] = plan.pillars.map { p in
            let w = p.contactPoint - SIMD3(0, 0, plan.lift)
            let v = inv * SIMD4<Float>(Float(w.x), Float(w.y), Float(w.z), 1)
            return SIMD3(Double(v.x), Double(v.y), Double(v.z))
        }
        // Under rotation (35° X, 15° Y), +Y rises steeply (~35°) and -X rises gently (~15°), so the
        // lowest corner is (+11, -8) and the two leading edges are y = -8 (15° climb) and x = +11 (35° climb).
        let sideWalls = localContacts.filter { $0.z > 0.2 }
        XCTAssertTrue(sideWalls.isEmpty, "Thin 55°/75° self-supporting side walls should receive zero automatic supports (got \(sideWalls.count))")

        let underside = localContacts.filter { abs($0.z) < 0.3 }
        let lead15 = underside.filter { $0.y <= -8 + 1.2 }.sorted { $0.x < $1.x }
        let lead35 = underside.filter { $0.x >= 11 - 1.2 }.sorted { $0.y < $1.y }
        let trailY = underside.filter { $0.y >= 8 - 1.2 }
        let trailX = underside.filter { $0.x <= -11 + 1.2 }

        XCTAssertGreaterThanOrEqual(lead15.count, 9, "15° leading edge needs dense support along its 22 mm span")
        XCTAssertGreaterThanOrEqual(lead35.count, 4, "35° leading edge needs moderate support along its 16 mm span")
        XCTAssertLessThanOrEqual(lead35.count, 6, "35° leading edge should stay sparser than the shallow 15° edge")
        XCTAssertGreaterThan(lead15.count, trailY.count, "15° leading edge should be denser than opposite trailing edge")
        XCTAssertGreaterThan(lead35.count, trailX.count, "35° leading edge should be denser than opposite trailing edge")

        // Shallow 15° edge has no wide gap; 35° edge keeps moderate spacing without a 7 mm middle gap.
        let maxGap15 = zip(lead15, lead15.dropFirst()).map { $1.x - $0.x }.max() ?? .infinity
        let maxGap35 = zip(lead35, lead35.dropFirst()).map { $1.y - $0.y }.max() ?? .infinity
        XCTAssertLessThanOrEqual(maxGap15, 2.8, "15° leading edge should have no wide gap (got \(maxGap15) mm)")
        XCTAssertLessThanOrEqual(maxGap35, 5.2, "35° leading edge should have no huge middle gap (got \(maxGap35) mm)")

        // Shallow 15° leading edge hugs the 90° crease (~0.10 mm); steeper 35° edge stays inset on the underside (~0.5 mm).
        let inset15 = lead15.map { $0.y - (-8) }.sorted()[lead15.count / 2]
        let nonAnchor35 = lead35.filter { $0.y > -7.5 }
        let inset35 = nonAnchor35.map { 11 - $0.x }.sorted()[nonAnchor35.count / 2]
        XCTAssertLessThanOrEqual(inset15, 0.22, "15° leading edge tips should sit on the edge crease (median inset \(inset15) mm)")
        XCTAssertGreaterThanOrEqual(inset35, 0.35, "35° leading edge tips should stay inset on the underside (median inset \(inset35) mm)")
    }
    func testDisconnectedPadsTaperAroundTheirOwnCenters() throws {
        let pad = try layout([[-20,0],[20,0]])
        XCTAssertEqual(pad.pieces.count,2)
        XCTAssertEqual(pad.discs(at: 0).map(\.x),[-20,20])
        XCTAssertEqual(pad.discs(at: 1).map(\.x),[-20,20])
        XCTAssertEqual(try layout([.zero,.zero]).volume,try layout().volume,accuracy: 1e-9)
    }
    func testTaperRetainsSolidVerticalFootingUnderEveryPillar() throws {
        let centers: [SIMD2<Double>] = [[0,0],[1,0],[1,1],[0,1]]
        let pad = try layout(centers,radius: 0.75,pillar: 0.2)
        let discs = pad.discs(at: 0)
        for center in centers {
            XCTAssertTrue(discs.contains { !$0.cuts && $0.r-simd_distance(SIMD2($0.x,$0.y),center) >= 0.2+0.399 })
        }
    }
    func testVolumeIncludesMergedPadAndRespondsToEdgeToggle() throws {
        let tapered = try layout(), straight = try layout(beveled: false)
        XCTAssertLessThan(tapered.volume,straight.volume)
        let r0 = 3.0 - tapered.pieces[0].inset, r1 = 3.0
        let expected = Double.pi*(r1*r1+r1*r0+r0*r0)/3
        XCTAssertEqual(tapered.volume,expected,accuracy: expected*0.015)
        let settings = SLASupports.Settings()
        XCTAssertEqual(settings.padThickness,0.5)
        XCTAssertEqual(SLASupports.Settings(preset: .light).padThickness,0.5)
        XCTAssertEqual(SLASupports.Settings(preset: .heavy).padThickness,0.8)
        let plan = try SLASupports.plan([SceneObject(name: "Block",mesh: .calibrationBlock())],settings: settings,thickness: 0.05)
        XCTAssertGreaterThan(SLASupports.volume(plan),(plan.pad?.volume ?? 0)/1000)
    }
    func testEdgeSettingPersistsAndDoesNotChangeDensityPreset() throws {
        let decoded = try JSONDecoder().decode(SLASupports.Settings.self,from: Data("{}".utf8))
        XCTAssertTrue(decoded.padBevel)
        XCTAssertTrue(decoded.padPerforated)
        var settings = SLASupports.Settings(preset: .light); settings.padBevel = false; settings.padPerforated = false
        XCTAssertEqual(settings.preset,.light)
        let roundTrip = try JSONDecoder().decode(SLASupports.Settings.self,from: JSONEncoder().encode(settings))
        XCTAssertFalse(roundTrip.padBevel)
        XCTAssertFalse(roundTrip.padPerforated)
    }
    func testSliceEngineUsesTaperWithoutChangingSupportContacts() throws {
        let objects = [SceneObject(name: "Block",mesh: .calibrationBlock())]
        let taperedSettings = SLASupports.Settings.classic()
        var straightSettings = taperedSettings; straightSettings.padBevel = false
        let tapered = try SLASupports.plan(objects,settings: taperedSettings,thickness: 0.05)
        let straight = try SLASupports.plan(objects,settings: straightSettings,thickness: 0.05)
        XCTAssertEqual(tapered.pillars,straight.pillars)
        XCTAssertLessThan(SLASupports.volume(tapered),SLASupports.volume(straight))
        let slice = try PlateSlice(objects: objects,thickness: 0.05,supports: taperedSettings,width: 512,height: 256)
        let topPadLayer = max(1,Int((taperedSettings.padThickness/0.05).rounded())-1)
        let low = try slice.layer(0), high = try slice.layer(topPadLayer)
        XCTAssertLessThan(low.pixels.filter { $0 > 0 }.count,high.pixels.filter { $0 > 0 }.count)
        XCTAssertFalse(tapered.discs(at: -0.01).contains { $0.r > 0 })
    }
    func testWallClearanceRejectsNarrowSlotsAndGroundBracesStartAboveFlexibleZone() throws {
        // Two parallel vertical walls forming a 1.6 mm narrow slot (x in -0.8...0.8) beneath a ceiling at z = 10.
        let unit = Mesh.calibrationBlock()
        func box(_ size: SIMD3<Float>, at center: SIMD3<Float>) throws -> SceneObject {
            let mesh = try Mesh(positions: unit.positions.map { p in
                SIMD3(p.x / 30 * size.x, p.y / 20 * size.y, p.z / 40 * size.z) + SIMD3(center.x, center.y, center.z - size.z / 2)
            }, indices: unit.indices)
            return SceneObject(name: "wall", mesh: mesh)
        }
        let leftWall = try box([4, 20, 10], at: [-2.8, 0, 5])
        let rightWall = try box([4, 20, 10], at: [2.8, 0, 5])
        let ceiling = try box([10, 20, 2], at: [0, 0, 11])
        let world = SupportGeometry([leftWall, rightWall, ceiling])
        let light = SLASupports.Settings(preset: .light)
        let lift = light.padThickness + light.elevation
        // Straight pillar centered inside the 1.6 mm slot (0.6 mm shaft + 0.5 mm clearance > 0.8 mm half-slot) must be rejected.
        var inSlot = SLASupports.Pillar(x: 0, y: 0, top: 10 + lift, bottom: light.padThickness, onPart: false)
        inSlot.shaftRadius = light.pillarRadius; inSlot.tipRadius = light.tipRadius
        XCTAssertFalse(world.isClear(inSlot, settings: light, lift: lift, lowerContact: light.padThickness - lift, upperContact: 10))
        // Straight pillar 0.25 mm away from the outer wall (x = 4.8 + 0.6 + 0.25 = 5.65) must also be rejected,
        // while one with >= 0.6 mm gap (x = 4.8 + 0.6 + 0.65 = 6.05) passes.
        var hugging = SLASupports.Pillar(x: 5.65, y: 0, top: 10 + lift, bottom: light.padThickness, onPart: false)
        hugging.shaftRadius = light.pillarRadius; hugging.tipRadius = light.tipRadius
        XCTAssertFalse(world.isClear(hugging, settings: light, lift: lift, lowerContact: light.padThickness - lift, upperContact: 10))
        var clear = SLASupports.Pillar(x: 6.05, y: 0, top: 10 + lift, bottom: light.padThickness, onPart: false)
        clear.shaftRadius = light.pillarRadius; clear.tipRadius = light.tipRadius
        XCTAssertTrue(world.isClear(clear, settings: light, lift: lift, lowerContact: light.padThickness - lift, upperContact: 10))
        // Ground braces must start at least 3.0 mm above the pad so the raft can flex when scraped.
        let tall = [
            SLASupports.Pillar(x: 0, y: 0, top: 25, bottom: light.padThickness, onPart: false),
            SLASupports.Pillar(x: 6, y: 0, top: 25, bottom: light.padThickness, onPart: false),
        ]
        let braces = SLASupports.braces(between: tall[0], tall[1], settings: light, lift: lift, world: SupportGeometry([]), minimumHeight: 4)
        XCTAssertFalse(braces.isEmpty)
        XCTAssertTrue(braces.allSatisfy { $0.low.z >= light.padThickness + 3.0 })
    }
    private func box(_ size: SIMD3<Float>, at center: SIMD3<Float>) throws -> SceneObject {
        let unit = Mesh.calibrationBlock()
        let mesh = try Mesh(positions: unit.positions.map { p in
            SIMD3(p.x / 30 * size.x, p.y / 20 * size.y, p.z / 40 * size.z) + SIMD3(center.x, center.y, center.z - size.z / 2)
        }, indices: unit.indices)
        return SceneObject(name: "part", mesh: mesh)
    }
    func testConcaveInsideWallInsetKeepsRecessedCeilingTipsClearAndStraight() throws {
        // An inverted U-channel casing: flat underside ceiling at z = 10 spanning x in -14...14, flanked by
        // descending 10 mm vertical walls at x <= -12 and x >= 12 (inner wall faces at x = ±12).
        let leftWall = try box([2, 24, 10], at: [-13, 0, 5])
        let rightWall = try box([2, 24, 10], at: [13, 0, 5])
        let ceiling = try box([28, 24, 2], at: [0, 0, 11])
        let light = SLASupports.Settings(preset: .light)
        let plan = try SLASupports.plan([leftWall, rightWall, ceiling], settings: light, thickness: 0.05)
        let ceilingTips = plan.pillars.filter {
            let c = $0.contactPoint - SIMD3(0, 0, plan.lift)
            return c.z > 9.5 && abs(c.x) < 12.0 && $0.role != .anchor
        }
        XCTAssertGreaterThan(ceilingTips.count, 10)
        // Automatic ceiling tips should pull >= 1.1 mm inward from the descending inner walls at x = ±12
        // instead of jamming 45° oblique tips right into the tight 90° corner.
        for tip in ceilingTips {
            let c = tip.contactPoint - SIMD3(0, 0, plan.lift)
            XCTAssertLessThanOrEqual(abs(c.x), 12.0 - 1.1, "Ceiling tip at x=\(c.x) sits too close to descending inner wall at ±12")
        }
    }

    func testBlockedAnchorFallsBackToLeaningSupportBesideWall() throws {
        // A vertical side wall (x = -12..-10, z = 0..14) with a small hanging lug (x = -9.6..-8.4, z = 12..14)
        // protruding inward beside it. Straight down from the lug's center (x = -9.0) is only 1.0 mm from the
        // wall (< pillarRadius 0.6 + wallClearance 0.5 = 1.1 mm), so a straight vertical anchor is blocked,
        // while leaning in +X into open air catches the island cleanly with zero unsupported islands.
        let wall = try box([2, 16, 14], at: [-11, 0, 7])
        let roof = try box([24, 16, 2], at: [0, 0, 15])
        let lug = try box([1.2, 4, 2], at: [-9.0, 0, 13])
        let light = SLASupports.Settings(preset: .light)
        let plan = try SLASupports.plan([wall, roof, lug], settings: light, thickness: 0.05)
        XCTAssertEqual(plan.diagnostics?.unresolvedStarts, 0)
        // Verify at least one support touches the bottom of the lug (z ≈ 12) and leans away from the wall (+X).
        let lugTips = plan.pillars.filter {
            let c = $0.contactPoint - SIMD3(0, 0, plan.lift)
            return c.x >= -9.7 && c.x <= -8.3 && abs(c.y) <= 2.2 && abs(c.z - 12.0) < 0.25
        }
        XCTAssertFalse(lugTips.isEmpty, "Hanging lug beside wall must receive a leaning anchor support")
        XCTAssertTrue(lugTips.contains { $0.head != nil && $0.x > $0.contactPoint.x + 0.3 },
                      "Lug anchor should lean in +X away from the blocking wall")
    }
}

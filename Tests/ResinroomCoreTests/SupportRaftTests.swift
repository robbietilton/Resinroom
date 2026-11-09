import XCTest
import simd
@testable import ResinroomCore

final class SupportRaftTests: XCTestCase {
    private func raft(_ centers: [SIMD2<Double>]) throws -> Mesh {
        try XCTUnwrap(SupportRaft.mesh(centers: centers,radius: 2,bottom: 0,top: 1,sides: 32))
    }
    private func topArea(_ mesh: Mesh) -> Double {
        var area = 0.0
        for i in stride(from: 0,to: mesh.indices.count,by: 3) {
            let p = (0..<3).map { mesh.positions[Int(mesh.indices[i+$0])] }
            if p.allSatisfy({ abs($0.z-1) < 1e-6 }) {
                area += Double(simd_length(simd_cross(p[1]-p[0],p[2]-p[0])))/2
            }
        }
        return area
    }
    private func topHits(_ mesh: Mesh, _ point: SIMD2<Float>) -> Int {
        var hits = 0
        func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x*b.y-a.y*b.x }
        for i in stride(from: 0,to: mesh.indices.count,by: 3) {
            let p = (0..<3).map { mesh.positions[Int(mesh.indices[i+$0])] }
            guard p.allSatisfy({ abs($0.z-1) < 1e-6 }) else { continue }
            let a = SIMD2(p[0].x,p[0].y), b = SIMD2(p[1].x,p[1].y), c = SIMD2(p[2].x,p[2].y)
            if cross(b-a,point-a) > 1e-6 && cross(c-b,point-b) > 1e-6 && cross(a-c,point-c) > 1e-6 { hits += 1 }
        }
        return hits
    }
    private func covered(_ point: SIMD2<Double>, by centers: [SIMD2<Double>], radius: Double) -> Bool {
        centers.contains { simd_distance($0,point) <= radius }
    }
    private func pad(_ centers: [SIMD2<Double>]) throws -> SupportRaft.Layout {
        try SupportRaft.layout(centers: centers,radius: 3,height: 1,pillarRadius: 0.5,beveled: true)
    }
    private func loops(_ piece: SupportRaft.Piece) -> Int {
        1+zip(piece.edges,piece.edges.dropFirst()).filter { simd_distance($0.b,$1.a) > 1e-6 }.count
    }
    func testAStraightRowOfPillarsGetsAStraightEdge() throws {
        let row = (0..<6).map { SIMD2(Double($0)*5,0) }
        XCTAssertFalse(covered(SIMD2(2.5,2.9),by: row,radius: 3),"Plain discs leave a notch between them")
        let discs = try pad(row).pieces[0].centers
        for x in stride(from: 0.0,through: 25,by: 0.25) {
            XCTAssertTrue(covered(SIMD2(x,2.9),by: discs,radius: 3),"\(x)")
            XCTAssertFalse(covered(SIMD2(x,4.2),by: discs,radius: 3),"The edge stays close to where the pillars' margins reach")
        }
    }
    func testPadFollowsAnLShapeInsteadOfFillingIt() throws {
        var centers: [SIMD2<Double>] = []
        for x in stride(from: 0.0,through: 60,by: 5) { for y in stride(from: 0.0,through: 60,by: 5) where x <= 15 || y <= 15 { centers.append(SIMD2(x,y)) } }
        let layout = try pad(centers)
        XCTAssertEqual(layout.pieces.count,1)
        let discs = layout.pieces[0].centers
        XCTAssertFalse(covered(SIMD2(45,45),by: discs,radius: 3),"A wide notch stays open")
        XCTAssertLessThan(discs.map { max($0.x,$0.y) }.max()!,61,"Nothing grows past the part")
        XCTAssertEqual(loops(layout.pieces[0]),1)
    }
    func testPadHasNoPinholes() throws {
        // Three discs that almost meet in the middle leave a tiny gap between them.
        let side = 5.25
        let layout = try pad([SIMD2(0,0),SIMD2(side,0),SIMD2(side/2,side*sqrt(3)/2)])
        XCTAssertEqual(layout.pieces.count,1)
        XCTAssertEqual(loops(layout.pieces[0]),1)
    }
    func testAnOpeningIsFilledAndGetsCutouts() throws {
        let ring = (0..<60).map { SIMD2(30*cos(Double($0) * .pi/30),30*sin(Double($0) * .pi/30)) }
        let layout = try pad(ring)
        XCTAssertEqual(layout.pieces.count,1,"One base right across the opening")
        let piece = layout.pieces[0]
        XCTAssertGreaterThan(loops(piece),3,"An outside edge and several cutouts")
        XCTAssertFalse(piece.web.isEmpty,"Strips of base between the cutouts")
        // No cutout reaches a pillar's footing: full-size discs still stand under every pillar.
        for pillar in ring { XCTAssertTrue(piece.centers.contains(pillar)) }
        let solid = try pad((0..<12).flatMap { x in (0..<12).map { y in SIMD2(Double(x)*3,Double(y)*3) } })
        XCTAssertEqual(loops(solid.pieces[0]),1,"No cutouts where pillars stand close together")
        XCTAssertLessThan(piece.area,Double.pi*33*33*0.8,"Cutouts save resin")
    }
    func testBaseEdgeFollowsThePartNotThePillars() throws {
        // A 40 x 20 part with three pillars scattered under it.
        let corners: [SIMD3<Double>] = [SIMD3(0,0,5),SIMD3(40,0,5),SIMD3(40,20,5),SIMD3(0,20,5)]
        let footprint = try XCTUnwrap(SupportRaft.footprint(of: [(corners[0],corners[1],corners[2]),(corners[0],corners[2],corners[3])]))
        XCTAssertTrue(footprint.covers(SIMD2(20,10)))
        XCTAssertFalse(footprint.covers(SIMD2(45,10)))
        let layout = try SupportRaft.layout(centers: [SIMD2(6,5),SIMD2(21,13),SIMD2(33,7)],radius: 3,height: 1,pillarRadius: 0.5,beveled: true,footprints: [footprint])
        XCTAssertEqual(layout.pieces.count,1)
        let discs = layout.pieces[0].centers
        // The base reaches every edge of the part plus the margin, and no further.
        for point in [SIMD2(0.0,10.0),SIMD2(40,10),SIMD2(20,0),SIMD2(20,20),SIMD2(1,1),SIMD2(39,19)] {
            XCTAssertTrue(covered(point,by: discs,radius: 3),"\(point)")
        }
        XCTAssertTrue(covered(SIMD2(20,-2),by: discs,radius: 3))
        XCTAssertFalse(covered(SIMD2(20,-4.5),by: discs,radius: 3))
        XCTAssertFalse(covered(SIMD2(45,10),by: discs,radius: 3))
    }
    func testALonePillarStandsOnARoundFoot() throws {
        XCTAssertEqual(try pad([SIMD2(4.3,-1.7)]).pieces[0].centers,[SIMD2(4.3,-1.7)])
    }
    func testDuplicatePadsAreOneSurfaceAndDisconnectedPadsStaySeparate() throws {
        let single = try raft([.zero])
        XCTAssertEqual(try topArea(raft([.zero,.zero])),topArea(single),accuracy: 0.0001)
        XCTAssertEqual(try topArea(raft([.zero,SIMD2(10,0)])),2*topArea(single),accuracy: 0.001)
    }
    func testOverlapHasExactlyOneTopSurface() throws {
        let singleArea = try topArea(raft([.zero]))
        let merged = try raft([.zero,SIMD2(1,0)])
        XCTAssertGreaterThan(topArea(merged),singleArea)
        XCTAssertLessThan(topArea(merged),2*singleArea)
        XCTAssertEqual(topHits(merged,SIMD2(0.42,0.17)),1)
    }
    func testRingOfPadsKeepsCentralHole() throws {
        let centers = (0..<6).map { k in SIMD2(3*cos(Double(k)*Double.pi/3),3*sin(Double(k)*Double.pi/3)) }
        let ring = try raft(centers)
        XCTAssertEqual(topHits(ring,SIMD2(0.13,0.09)),0)
        XCTAssertEqual(topHits(ring,SIMD2(3.12,0.17)),1)
    }
    func testDuplicateAndOverlappingDiscsDoNotDoubleExpose() throws {
        let slicer = try MeshSlicer(objects: [SceneObject(name: "Block",mesh: .calibrationBlock())])
        let raster = PlateRaster(width: 200,height: 200,pitchX: 0.1,pitchY: 0.1)
        let disc = MeshSlicer.Disc(x: 0,y: 0,r: 2)
        let one = slicer.layer(0,thickness: 0.1,raster: raster,lift: 100,discs: [disc])
        let duplicate = slicer.layer(0,thickness: 0.1,raster: raster,lift: 100,discs: [disc,disc])
        XCTAssertEqual(one.image,duplicate.image)
        let merged = slicer.layer(0,thickness: 0.1,raster: raster,lift: 100,discs: [disc,.init(x: 1,y: 0,r: 2)])
        XCTAssertGreaterThan(merged.litPixels,one.litPixels)
        XCTAssertLessThan(merged.litPixels,2*one.litPixels)
    }
}

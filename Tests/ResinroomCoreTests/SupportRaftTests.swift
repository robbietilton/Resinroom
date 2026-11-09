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
    func testSmoothingFillsScallopsAlongAStraightEdge() {
        let row = (0..<6).map { SIMD2(Double($0)*5,0) }
        XCTAssertFalse(covered(SIMD2(2.5,2.9),by: row,radius: 3),"Plain discs leave a notch between them")
        let smooth = SupportRaft.smoothed(row,radius: 3)
        for x in stride(from: 0.0,through: 25,by: 0.25) {
            XCTAssertTrue(covered(SIMD2(x,2.9),by: smooth,radius: 3),"\(x)")
            XCTAssertFalse(covered(SIMD2(x,3.1),by: smooth,radius: 3),"The edge stays where the discs reached")
        }
    }
    func testSmoothingFollowsAnLShapeInsteadOfFillingIt() {
        var centers: [SIMD2<Double>] = []
        for x in stride(from: 0.0,through: 60,by: 5) { for y in stride(from: 0.0,through: 60,by: 5) where x <= 15 || y <= 15 { centers.append(SIMD2(x,y)) } }
        let smooth = SupportRaft.smoothed(centers,radius: 3)
        XCTAssertFalse(covered(SIMD2(45,45),by: smooth,radius: 3),"A wide notch stays open")
        XCTAssertLessThan(smooth.map { max($0.x,$0.y) }.max()!,60.001,"Nothing grows past the part")
    }
    func testPadHasNoPinholes() throws {
        // Three discs that almost meet in the middle leave a gap far smaller than the hole-closing grid.
        let side = 5.25, radius = 3.0
        let centers = [SIMD2(0,0),SIMD2(side,0),SIMD2(side/2,side*sqrt(3)/2)]
        let pad = try SupportRaft.layout(centers: centers,radius: radius,height: 1,pillarRadius: 0.5,beveled: true)
        XCTAssertEqual(pad.pieces.count,1)
        XCTAssertTrue(SupportRaft.innerLoopCentres(pad.pieces[0].edges).isEmpty)
    }
    func testSmoothingLeavesTinyPadsAlone() {
        XCTAssertEqual(SupportRaft.smoothed([.zero],radius: 3),[.zero])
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

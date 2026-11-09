import XCTest
import simd
@testable import ResinroomCore

final class SupportPadEdgeTests: XCTestCase {
    private func layout(_ centers: [SIMD2<Double>] = [.zero],radius: Double = 3,pillar: Double = 0.5,beveled: Bool = true) throws -> SupportRaft.Layout {
        try SupportRaft.layout(centers: centers,radius: radius,height: 1,pillarRadius: pillar,beveled: beveled)
    }
    func testTaperHasSmallerBottomAndSharedPreviewSliceProfile() throws {
        let pad = try layout([[-1.5,0],[1.5,0]])
        XCTAssertEqual(pad.pieces.count,1)
        XCTAssertLessThan(pad.pieces[0].bottomScale,1)
        XCTAssertLessThan(pad.discs(at: 0)[0].r,pad.discs(at: 0.99)[0].r)
        let mesh = try XCTUnwrap(pad.mesh(bottom: 0))
        let slicer = try MeshSlicer(objects: [SceneObject(name: "Pad",mesh: mesh)])
        let raster = PlateRaster(width: 256,height: 256,pitchX: 0.05,pitchY: 0.05)
        for index in [0,4,9] {
            let z = (Double(index)+0.5)*0.1
            let preview = slicer.layer(index,thickness: 0.1,raster: raster)
            let printLayer = MeshSlicer.rasterize([],discs: pad.discs(at: z),raster: raster,subrows: 1)
            // Preview uses a 32-sided circular tessellation; print masks use analytic circles.
            XCTAssertLessThan(abs(Double(preview.litPixels)-Double(printLayer.litPixels))/Double(printLayer.litPixels),0.015)
        }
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
            XCTAssertTrue(discs.contains { $0.r-simd_distance(SIMD2($0.x,$0.y),center) >= 0.2+0.399 })
        }
    }
    func testVolumeIncludesMergedPadAndRespondsToEdgeToggle() throws {
        let tapered = try layout(), straight = try layout(beveled: false)
        XCTAssertLessThan(tapered.volume,straight.volume)
        let scale = tapered.pieces[0].bottomScale
        let expected = Double.pi*9*(1+scale+scale*scale)/3
        XCTAssertEqual(tapered.volume,expected,accuracy: expected*0.01)
        let settings = SLASupports.Settings()
        let plan = try SLASupports.plan([SceneObject(name: "Block",mesh: .calibrationBlock())],settings: settings,thickness: 0.05)
        XCTAssertGreaterThan(SLASupports.volume(plan),(plan.pad?.volume ?? 0)/1000)
    }
    func testEdgeSettingPersistsAndDoesNotChangeDensityPreset() throws {
        XCTAssertTrue(try JSONDecoder().decode(SLASupports.Settings.self,from: Data("{}".utf8)).padBevel)
        var settings = SLASupports.Settings(preset: .light); settings.padBevel = false
        XCTAssertEqual(settings.preset,.light)
        XCTAssertFalse(try JSONDecoder().decode(SLASupports.Settings.self,from: JSONEncoder().encode(settings)).padBevel)
    }
    func testSliceEngineUsesTaperWithoutChangingSupportContacts() throws {
        let objects = [SceneObject(name: "Block",mesh: .calibrationBlock())]
        let taperedSettings = SLASupports.Settings()
        var straightSettings = taperedSettings; straightSettings.padBevel = false
        let tapered = try SLASupports.plan(objects,settings: taperedSettings,thickness: 0.05)
        let straight = try SLASupports.plan(objects,settings: straightSettings,thickness: 0.05)
        XCTAssertEqual(tapered.pillars,straight.pillars)
        XCTAssertLessThan(SLASupports.volume(tapered),SLASupports.volume(straight))
        let slice = try PlateSlice(objects: objects,thickness: 0.05,supports: taperedSettings,width: 512,height: 256)
        let low = try slice.layer(0), high = try slice.layer(10) // Both inside the 0.6 mm base.
        XCTAssertLessThan(low.pixels.filter { $0 > 0 }.count,high.pixels.filter { $0 > 0 }.count)
        XCTAssertFalse(tapered.discs(at: -0.01).contains { $0.r > 0 })
    }
}

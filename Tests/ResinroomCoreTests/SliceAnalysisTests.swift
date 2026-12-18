import XCTest
@testable import ResinroomCore

final class SliceAnalysisTests: XCTestCase {
    private func raster(_ indices: [Int]) -> LayerRaster {
        var pixels = [UInt8](repeating: 0,count: 25)
        for i in indices { pixels[i] = 255 }
        return LayerRaster(width: 5,height: 5,pixels: pixels)
    }
    func testDetachedRegionIsHighlightedButAttachedGrowthIsNot() throws {
        let previous = raster([6])
        let current = raster([6,7,8,23,24])
        let analysis = try IslandAnalysis.inspect(current,previous: previous)
        XCTAssertEqual(analysis.count,1)
        XCTAssertEqual(analysis.mask[23],255)
        XCTAssertEqual(analysis.mask[24],255)
        XCTAssertEqual(analysis.mask[8],0)
        let region = try XCTUnwrap(analysis.regions.first)
        XCTAssertEqual(region.minX,3); XCTAssertEqual(region.maxX,4)
        XCTAssertEqual(region.minY,4); XCTAssertEqual(region.maxY,4)
        XCTAssertEqual(region.pixels,2)
    }
    func testPlateAnchorsFirstLayerAndEmptyGapCreatesAnIsland() throws {
        XCTAssertEqual(try IslandAnalysis.inspect(raster([6,7]),previous: nil).count,0)
        XCTAssertEqual(try IslandAnalysis.inspect(raster([6,7]),previous: raster([])).count,1)
    }
    func testDiagonalConnectivityAndSeparateRegions() throws {
        let attached = try IslandAnalysis.inspect(raster([0,6,12]),previous: raster([0]))
        XCTAssertEqual(attached.count,0)
        let islands = try IslandAnalysis.inspect(raster([0,24]),previous: raster([]))
        XCTAssertEqual(islands.count,2)
        XCTAssertEqual(islands.regions.count,2)
        XCTAssertTrue(islands.regions.allSatisfy { $0.pixels == 1 })
    }
    func testSameLayerIslandsKeepSeparateMarkAndRepairLocations() throws {
        let layer = raster([0, 1, 24])
        let analysis = try IslandAnalysis.inspect(layer, previous: raster([]))
        let points = analysis.locations(in: layer)
        XCTAssertEqual(points.count, 2)
        XCTAssertEqual(points.map(\.y), [0.1, 0.9])
        XCTAssertEqual(analysis.locations(in: layer, limit: 1), Array(points.prefix(1)))
        XCTAssertTrue(analysis.locations(in: layer, limit: 0).isEmpty)
    }
    func testIslandLocationLandsOnExposedPixelsForHollowRegion() throws {
        let ring = (0..<25).filter { $0 % 5 == 0 || $0 % 5 == 4 || $0 / 5 == 0 || $0 / 5 == 4 }
        let analysis = try IslandAnalysis.inspect(raster(ring), previous: raster([]))
        let region = try XCTUnwrap(analysis.regions.first)
        XCTAssertEqual(analysis.mask[region.sampleY * 5 + region.sampleX], 255)
        XCTAssertFalse(region.sampleX == 2 && region.sampleY == 2)
    }

    func testDimensionsMustMatch() {
        XCTAssertThrowsError(try IslandAnalysis.inspect(raster([0]),previous: LayerRaster(width: 1,height: 1,pixels: [0])))
    }
    func testVolumeAndUserPriceUnits() {
        XCTAssertEqual(PrintEstimate.millilitres(raster([6,7]),pitchX: 2,pitchY: 3,thickness: 0.5),0.006,accuracy: 0.000001)
        // 50 mL at 1.1 g/mL is 55 g, at $20 per kg.
        XCTAssertEqual(PrintEstimate.cost(millilitres: 50,pricePerKilogram: 20)!,1.1,accuracy: 1e-9)
        XCTAssertNil(PrintEstimate.cost(millilitres: 50,pricePerKilogram: 0))
        XCTAssertNil(PrintEstimate.cost(millilitres: 50,pricePerKilogram: -.infinity))
    }
    func testQuickResinEstimateAccountsForScaleAndVisibility() throws {
        let block = Mesh.calibrationBlock()
        let original = SceneObject(name: "Original", mesh: block)
        var scaled = SceneObject(name: "Scaled copy", mesh: block)
        scaled.transform.position = [60, 0, 25]
        scaled.transform.scale = 0.5
        var hidden = SceneObject(name: "Hidden", mesh: block)
        hidden.isVisible = false

        XCTAssertEqual(try PrintEstimate.modelMillilitres([original, scaled, hidden]), 27, accuracy: 0.00001)
    }

    func testTimingHasBottomExposureAndScalesWithLayers() {
        XCTAssertEqual(PrintEstimate.seconds(layers: 0,material: nil),0)
        XCTAssertGreaterThan(PrintEstimate.seconds(layers: 1,material: nil),25)
        XCTAssertGreaterThan(PrintEstimate.seconds(layers: 100,material: nil),PrintEstimate.seconds(layers: 10,material: nil))
    }
    func testEveryP1ResinHasAStorePrice() throws {
        let url = URL(fileURLWithPath: "/Applications/AnycubicPhotonWorkshop.app/Contents/MacOS/machines/type/Anycubic Photon P1.pwsp")
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("Photon Workshop is not installed") }
        let resins = Set(try WorkshopProfiles.read(Data(contentsOf: url), version: "test").map(\.resin))
        XCTAssertEqual(resins.subtracting(ResinPrices.perKilogram.keys), [], "Every P1 resin needs a price")
    }

    /// A faint speck (a surface grazing pixel edges for one layer) isn't reported, but a layer resting only on it is.
    func testFaintSpecksAreSkippedButNotTrustedAsSupport() throws {
        var faint = [UInt8](repeating: 0, count: 25); faint[12] = 40; faint[13] = 60 // Under one pixel's worth.
        let speck = try IslandAnalysis.inspect(LayerRaster(width: 5, height: 5, pixels: faint), previous: raster([]))
        XCTAssertEqual(speck.count, 0); XCTAssertEqual(speck.floating[12], 255)
        let next = try IslandAnalysis.inspect(raster([12, 13]), previous: LayerRaster(width: 5, height: 5, pixels: faint),
                                              previousFloating: speck.floating)
        XCTAssertEqual(next.count, 1, "Resting only on a skipped speck is still unsupported")
        XCTAssertEqual(try IslandAnalysis.inspect(raster([12, 13]), previous: raster([12])).count, 0)
    }
}

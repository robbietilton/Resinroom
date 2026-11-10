import XCTest
@testable import ResinroomCore

final class CustomResinTests: XCTestCase {
    func testSaturnPresetDrivesGooSettings() throws {
        let profile = PrinterProfile.saturn4Ultra16K
        XCTAssertEqual(try profile.materials(version: "").map(\.id), [MaterialProfile.saturnDefault.id])
        let resin = MaterialProfile.custom(name: "Water Wash", printer: MaterialProfile.saturn4Ultra16K, layerHeight: 0.03,
                                           exposure: 2.6, bottomExposure: 30, bottomLayers: 4, transitionLayers: 6, base: nil)
        XCTAssertEqual(try PP1Writer.LayerSettings(preset: resin).thickness, 0.03, accuracy: 1e-9)
        let raster = PlateRaster(machine: profile.machine)
        let layer = EncodedLayer.rasterize([PlateRect(x0: 0, y0: 0, x1: 2, y1: 2)], on: raster, contours: 1)
        let data = try profile.write(PP1Writer.Job(modelName: "m", layers: [layer], preview: [], material: resin))
        let read = try PrintFileSettings.goo(data)
        XCTAssertEqual(read.printer, MaterialProfile.saturn4Ultra16K); XCTAssertEqual(read.resinName, "Water Wash · Custom")
        XCTAssertEqual(read.layerHeight, 0.03, accuracy: 1e-6); XCTAssertEqual(read.exposure, 2.6, accuracy: 1e-6)
        XCTAssertEqual(read.bottomExposure, 30, accuracy: 1e-6); XCTAssertEqual(read.bottomLayers, 4); XCTAssertEqual(read.transitionLayers, 6)
    }

    func testCustomP1ResinKeepsItsBasePresetInTheFile() throws {
        let p1 = PrinterProfile.photonP1
        let base = try XCTUnwrap(try p1.materials(version: "x").first { $0.id == p1.activeResin })
        let resin = MaterialProfile.custom(name: "My ABS", printer: MaterialProfile.photonP1, layerHeight: 0.05, exposure: 1.9,
                                           bottomExposure: 28, bottomLayers: 4, transitionLayers: 0, base: base)
        XCTAssertEqual(resin.baseID, base.id); XCTAssertTrue(resin.isCustom)
        let s = try PP1Writer.LayerSettings(preset: resin), b = try PP1Writer.LayerSettings(preset: base)
        XCTAssertEqual(s.exposure, 1.9); XCTAssertEqual(s.bottomLayers, 4); XCTAssertEqual(s.liftHeight, b.liftHeight) // Motion kept.
        let job = CalibrationPattern.job(raster: PlateRaster(machine: p1.machine), thickness: 0.05)
        let file = try PP1File(archive: ZipArchive(data: p1.write(PP1Writer.Job(modelName: "m", layers: job.layers, preview: [], material: resin))))
        XCTAssertEqual(file.activeResin, base.id)
        XCTAssertEqual(file.layers.map(\.exposure), job.layers.indices.map { $0 < 4 ? 28 : Double(Float(1.9)) }) // Stored as float32.
        let read = try PrintFileSettings.pp1(file)
        XCTAssertEqual(read.bottomLayers, 4); XCTAssertEqual(read.exposure, 1.9, accuracy: 1e-6)
    }

    func testResinForAnotherPrinterIsRefused() {
        let job = PP1Writer.Job(modelName: "m", layers: [], preview: [], material: .saturnDefault)
        XCTAssertThrowsError(try PrinterProfile.photonP1.write(job))
    }

    func testOlderSavedResinsAreP1Resins() throws {
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(MaterialProfile.saturnDefault)) as? [String: Any])
        json["printer"] = nil; json["transitionLayers"] = nil; json["baseID"] = nil
        let decoded = try JSONDecoder().decode(MaterialProfile.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded.printer, MaterialProfile.photonP1); XCTAssertEqual(decoded.transitionLayers, 0)
    }
}

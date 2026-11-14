import XCTest
@testable import ResinroomCore

final class CustomResinTests: XCTestCase {
    func testSaturnPresetDrivesGooSettings() throws {
        let profile = PrinterProfile.saturn4Ultra16K
        let elegoo = try profile.materials(version: "")
        XCTAssertEqual(elegoo.count, 26); XCTAssertEqual(Set(elegoo.map(\.id)).count, 26)
        XCTAssertTrue(elegoo.allSatisfy { $0.printer == MaterialProfile.saturn4Ultra16K && $0.layerHeight == 0.05 && $0.transitionLayers == 10 })
        // Elegoo's ranges, middle used: most are 27–32 s / 2.3–2.8 s; ABS-Like 1.0 Clear is 35–40 s / 6–8 s.
        let standard = try XCTUnwrap(elegoo.first { $0.resin == "Standard Resin 2.0" })
        XCTAssertEqual(standard.bottomExposure, 29.5); XCTAssertEqual(standard.exposure, 2.55, accuracy: 1e-9)
        let clear = try XCTUnwrap(elegoo.first { $0.resin == "ABS-Like Resin 1.0" && $0.variant == "Clear" })
        XCTAssertEqual(clear.bottomExposure, 37.5); XCTAssertEqual(clear.exposure, 7)
        XCTAssertTrue(elegoo.allSatisfy { (try? PP1Writer.LayerSettings(preset: $0)) != nil })
        // Every Elegoo resin sold on its US store has a price; the rest are the ones it doesn't sell.
        let unpriced = Set(elegoo.map(\.priceKey)).subtracting(ResinPrices.perKilogram.keys)
        XCTAssertEqual(unpriced, ["Elegoo Thermochromic Resin", "Elegoo ABS-Like Plant-based Photopolymer Resin", "Elegoo Dental Castable UV Resin",
                                  "Elegoo Dental Orthodontic UV Resin", "Elegoo Dental Model UV Resin"])
        let resin = MaterialProfile.custom(name: "Water Wash", printer: MaterialProfile.saturn4Ultra16K, layerHeight: 0.03,
                                           exposure: 2.6, bottomExposure: 30, bottomLayers: 4, transitionLayers: 6, base: nil)
        XCTAssertEqual(try PP1Writer.LayerSettings(preset: resin).thickness, 0.03, accuracy: 1e-9)
        let raster = PlateRaster(machine: profile.machine)
        let layer = EncodedLayer.rasterize([PlateRect(x0: 0, y0: 0, x1: 2, y1: 2)], on: raster, contours: 1)
        let data = try profile.write(PP1Writer.Job(modelName: "m", layers: [layer], preview: [], material: resin))
        // The header CHITUBOX reads: profile name, layer height, exposures, bottom and transition layers.
        let bytes = [UInt8](data)
        func text(_ at: Int, _ n: Int) -> String { String(decoding: bytes[at..<at + n].prefix { $0 != 0 }, as: UTF8.self) }
        func u32(_ at: Int) -> Int { bytes[at..<at + 4].reduce(0) { $0 << 8 | Int($1) } }
        func float(_ at: Int) -> Double { Double(Float(bitPattern: UInt32(u32(at)))) }
        let settings = 0xC2 + 2 * 116 * 116 + 2 + 2 * 290 * 290 + 2
        XCTAssertEqual(text(0x9C, 32), "Water Wash · Custom")
        XCTAssertEqual(float(settings + 22), 0.03, accuracy: 1e-6); XCTAssertEqual(float(settings + 26), 2.6, accuracy: 1e-6)
        XCTAssertEqual(float(settings + 59), 30, accuracy: 1e-6); XCTAssertEqual(u32(settings + 63), 4)
        XCTAssertEqual(Int(bytes[settings + 165]) << 8 | Int(bytes[settings + 166]), 6)
    }

    func testCustomSaturnResinCanStartFromAnElegooResin() throws {
        let profile = PrinterProfile.saturn4Ultra16K
        let base = try XCTUnwrap(try profile.materials(version: "").first { $0.resin == "Standard Resin 2.0" })
        // The sheet fills in the base's settings; the user changes the normal exposure.
        let resin = MaterialProfile.custom(name: "My grey", printer: MaterialProfile.saturn4Ultra16K, layerHeight: base.layerHeight,
                                           exposure: 3.1, bottomExposure: base.bottomExposure, bottomLayers: base.bottomLayers,
                                           transitionLayers: base.transitionLayers, base: base)
        XCTAssertTrue(resin.isValid)
        XCTAssertEqual(resin.baseID, base.id)
        let settings = try PP1Writer.LayerSettings(preset: resin)
        XCTAssertEqual(settings.exposure, 3.1, accuracy: 1e-9); XCTAssertEqual(settings.bottomExposure, base.bottomExposure, accuracy: 1e-9)
        let raster = PlateRaster(machine: profile.machine)
        let layer = EncodedLayer.rasterize([PlateRect(x0: 0, y0: 0, x1: 2, y1: 2)], on: raster, contours: 1)
        XCTAssertNoThrow(try profile.write(PP1Writer.Job(modelName: "m", layers: [layer], preview: [], material: resin)))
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
    }

    func testResinForAnotherPrinterIsRefused() {
        let job = PP1Writer.Job(modelName: "m", layers: [], preview: [], material: ElegooResins.saturn4Ultra16K[0])
        XCTAssertThrowsError(try PrinterProfile.photonP1.write(job))
    }
}

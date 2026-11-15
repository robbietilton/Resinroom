import XCTest
import ResinroomCore

final class PrinterDefinitionTests: XCTestCase {
    /// Every shipped folder reads, makes a profile, and has resins named for it.
    func testEveryShippedPrinterLoads() throws {
        let all = PrinterDefinition.all
        XCTAssertEqual(all.map(\.name), ["Anycubic Photon Mono 4", "Anycubic Photon Mono 4 Ultra", "Anycubic Photon Mono M5",
                                          "Anycubic Photon Mono M5s", "Anycubic Photon Mono M5s Pro", "Anycubic Photon Mono M7",
                                          "Anycubic Photon Mono M7 Max", "Anycubic Photon Mono M7 Pro", "Anycubic Photon P1",
                                          "Anycubic Photon P1 Max", "Elegoo Saturn 4 Ultra 16K"])
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        for definition in all {
            let profile = try PrinterProfile.of(definition)
            let resins = try profile.materials()
            XCTAssertFalse(resins.isEmpty, definition.name)
            XCTAssertTrue(resins.allSatisfy { $0.printer == definition.name }, definition.name)
            XCTAssertEqual(profile.fileExtension, definition.file.extension)
            XCTAssertNotEqual(definition.connection.kind == .none, definition.connection.discovery != nil, definition.name)
        }
        XCTAssertEqual(PrinterDefinition.photonP1.plate, SIMD3(223, 126, 230))
        XCTAssertEqual(BuildPlate.size, PrinterDefinition.photonP1.plate)
    }

    /// The P1 Max: its own screen and resins from a Photon Workshop 4.2.1 .pp1m export, files that read back at its resolution.
    func testPhotonP1MaxWritesItsOwnFiles() throws {
        let definition = try XCTUnwrap(PrinterDefinition.named("Anycubic Photon P1 Max"))
        XCTAssertEqual(definition.plate, SIMD3(285.5, 214, 300))
        XCTAssertEqual(definition.file.extension, "pp1m")
        let max = try PrinterProfile.of(definition)
        XCTAssertEqual(max.machine.name, "Anycubic Photon P1 Max")
        XCTAssertEqual(max.machine.resolutionX, 11520); XCTAssertEqual(max.machine.resolutionY, 8640)
        XCTAssertEqual(max.machine.pixelX, 24.8, accuracy: 1e-6); XCTAssertEqual(max.machine.pixelY, 24.8, accuracy: 1e-6)
        let resins = try max.materials()
        XCTAssertEqual(resins.count, 44)
        XCTAssertNotNil(resins.first { $0.id == max.activeResin })
        let library = try XCTUnwrap(try JSONSerialization.jsonObject(with: max.entry("anycubic_photon_resins.pwsp")) as? [String: Any])
        XCTAssertEqual(((library["machine_extern"] as? [String: Any])?["user_resins"] as? [Any])?.count, 0)
        // As a Workshop export carries it (version 3), not the older copy in Workshop's own folder.
        XCTAssertEqual((library["machine_extern"] as? [String: Any])?["version"] as? String, "3")
        // A P1 resin isn't offered for it, and its files are its own.
        XCTAssertFalse(resins.contains { $0.printer == "Anycubic Photon P1" })
        let job = CalibrationPattern.job(raster: PlateRaster(machine: max.machine), thickness: 0.05)
        let file = try PP1File(archive: ZipArchive(data: max.write(job)))
        XCTAssertEqual(file.machine.name, "Anycubic Photon P1 Max")
        XCTAssertEqual(file.machine.resolutionX, 11520); XCTAssertEqual(file.machine.resolutionY, 8640)
        XCTAssertEqual(file.layers.count, job.layers.count)
        XCTAssertEqual(try file.layer(0).litPixels, job.layers[0].litPixels)
        XCTAssertEqual(file.activeResin, max.activeResin)
    }
}

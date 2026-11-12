import XCTest
import ResinroomCore

final class PrinterDefinitionTests: XCTestCase {
    /// Every shipped folder reads, makes a profile, and has resins named for it.
    func testEveryShippedPrinterLoads() throws {
        let all = PrinterDefinition.all
        XCTAssertEqual(all.map(\.name), ["Anycubic Photon P1", "Elegoo Saturn 4 Ultra 16K"])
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
        XCTAssertEqual(BuildPlate.size, PrinterDefinition.all[0].plate)
    }

    /// A print file says which known printer it's for.
    func testPrintFilesNameTheirPrinter() throws {
        let p1 = PrinterProfile.photonP1
        let job = CalibrationPattern.job(raster: PlateRaster(machine: p1.machine), thickness: 0.05)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rr-\(UUID()).pp1")
        defer { try? FileManager.default.removeItem(at: url) }
        try p1.write(job).write(to: url)
        XCTAssertEqual(try PrintFileSettings.read(url).printer, "Anycubic Photon P1")
    }
}

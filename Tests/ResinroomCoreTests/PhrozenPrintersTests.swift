import XCTest
@testable import ResinroomCore

/// Phrozen printers: unencrypted CHITUBOX version 4 `.ctb` files, and the ChiTu network protocol's pieces.
final class PhrozenPrintersTests: XCTestCase {
    private func part() throws -> SceneObject {
        let unit = Mesh.calibrationBlock()
        let positions = unit.positions.map { p in SIMD3(p.x / 30 * 8 + 10, p.y / 20 * 4 + 5, p.z / 40 * 2) }
        return SceneObject(name: "Box", mesh: try Mesh(positions: positions, indices: unit.indices))
    }
    private func u32(_ d: Data, _ o: Int) -> UInt32 { (0..<4).reduce(UInt32(0)) { $0 | UInt32(d[d.startIndex + o + $1]) << (8 * $1) } }
    private func f32(_ d: Data, _ o: Int) -> Float { Float(bitPattern: u32(d, o)) }

    func testFilesReadBack() throws {
        for (name, mirror) in [("Phrozen Sonic Mighty 8K", true), ("Phrozen Sonic Mega 8K", false)] {
            let profile = try PrinterProfile.named(name)
            guard case .ctb(let printer, let settings) = profile.format else { return XCTFail(name) }
            XCTAssertGreaterThan(try profile.materials().count, 20, name)
            let data = try PlateExport.export([part()], printer: profile)
            XCTAssertEqual(try CTBWriter.verify(data, printer: printer), 40, name)
            // Header: unencrypted version 4, this screen, the mirror setting, no layer key.
            XCTAssertEqual(u32(data, 0), 0x12FD_0106); XCTAssertEqual(u32(data, 4), 4)
            XCTAssertEqual([u32(data, 0x34), u32(data, 0x38)], [7680, 4320], name)
            XCTAssertEqual(u32(data, 0x50), mirror ? 1 : 0, name); XCTAssertEqual(u32(data, 0x64), 0)
            XCTAssertEqual(f32(data, 8), printer.size.x)
            let contents = try CTBWriter.read(data)
            XCTAssertEqual(contents.model, name)
            // Bottom layers, then transition layers stepping down, then the normal exposure.
            let exposures = contents.table.map { f32($0, 4) }
            XCTAssertEqual(exposures[0], Float(settings.bottomExposure))
            XCTAssertEqual(exposures[39], Float(settings.exposure))
            XCTAssertTrue(exposures[settings.bottomLayers] < exposures[0] && exposures[settings.bottomLayers] > exposures[39], name)
            // Each layer's own settings: bottom lift first, normal lift later, the rest before exposure.
            XCTAssertEqual(f32(contents.layerSettings[0], 40), Float(settings.bottomLiftHeight))
            XCTAssertEqual(f32(contents.layerSettings[39], 40), Float(settings.liftHeight))
            XCTAssertEqual(f32(contents.layerSettings[39], 76), Float(settings.restAfterRetract))
        }
    }

    func testOrientation() throws {
        for mirror in [false, true] {
            let printer = CTBWriter.Printer(model: "T", resolutionX: 40, resolutionY: 20, size: [4, 2, 5], mirrorX: mirror, topRowIsBack: true)
            var pixels = [UInt8](repeating: 0, count: 40 * 20); pixels[0] = 255 // Front left.
            let layer = EncodedLayer(image: PW0.encode(pixels), litPixels: 1, bounds: nil, contours: 0)
            let data = try CTBWriter.write(layers: [layer], preview: [], printer: printer, settings: .init())
            let image = try CXDLPWriter.pixels(CTBWriter.read(data).layers[0], printer: printer.cxdlp)
            XCTAssertEqual(image[19 * 40 + (mirror ? 39 : 0)], 255)
        }
    }

    func testNetworkPieces() {
        let part = ChituNetwork.part(Data([1, 2, 3]), offset: 1280)
        XCTAssertEqual([UInt8](part), [1, 2, 3, 0x00, 0x05, 0x00, 0x00, 1 ^ 2 ^ 3 ^ 5, 0x83])
        XCTAssertEqual(ChituNetwork.printFields("ok B:186/0 E1:186/0 X:0.400 Y:0.000 Z:0.150 F:256/256 D:2500/10000/0 T:120\r\n"),
                       ["state": "printing", "progress": "25.0", "print_time": "2.0"])
        XCTAssertEqual(ChituNetwork.printFields("ok B:0/0 D:2500/10000/1 T:120")?["state"], "paused")
        XCTAssertEqual(ChituNetwork.printFields("ok B:0/0 D:0/0/0 T:0"), ["state": "idle"])
        XCTAssertNil(ChituNetwork.printFields("ok N:0"))
        XCTAssertEqual(ChituNetwork.selectedName("ok ':a.ctb'\r\n"), "a.ctb")
        XCTAssertEqual(ChituNetwork.discovered("ok MAC:00:e0:4c:35:02:15 IP:10.0.0.9 VER:V1.4.1 ID:15,00 NAME:CBD\r\n"),
                       ChituNetwork.Found(host: "10.0.0.9", name: "CBD"))
        XCTAssertEqual(ChituNetwork.printFileName("Case test 1", extension: "ctb"), "Case_test_1.ctb")
    }
}

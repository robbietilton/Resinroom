import XCTest
@testable import ResinroomCore

final class GooWriterTests: XCTestCase {
    func testRunLengthsRoundTrip() throws {
        let runs: [(UInt8, Int)] = [(0, 3), (255, 15), (0, 16), (136, 4095), (255, 4096), (0, 1 << 20), (17, (1 << 20) - 1), (255, 1)]
        var body = Data()
        for (v, n) in runs { GooWriter.chunk(v, n, into: &body) }
        let sum = body.reduce(UInt8(0)) { $0 &+ $1 }
        let decoded = try GooWriter.runs(Data([0x55]) + body + Data([~sum]))
        XCTAssertEqual(decoded.map(\.value), runs.map(\.0)); XCTAssertEqual(decoded.map(\.count), runs.map(\.1))
        // The spec's own example: value 0xaa for 0xbbcc155 pixels.
        XCTAssertEqual(try GooWriter.runs(Data([0x55, 0x75, 0xaa, 0xbb, 0xcc, 0x15, ~(UInt8(0x75) &+ 0xaa &+ 0xbb &+ 0xcc &+ 0x15)])).first?.count, 0xbbcc155)
        XCTAssertThrowsError(try GooWriter.runs(Data([0x55, 0x01, 0x00])))
    }

    func testTransitionExposureMatchesChitubox() {
        let s = GooWriter.Settings() // CHITUBOX's export: 32 s × 5, then 29.3, 26.6 … 5.0, then 2.3.
        XCTAssertEqual((0..<17).map { (s.exposure(layer: $0) * 10).rounded() / 10 },
                       [32, 32, 32, 32, 32, 29.3, 26.6, 23.9, 21.2, 18.5, 15.8, 13.1, 10.4, 7.7, 5.0, 2.3, 2.3])
    }

    func testFileLayoutAndImageOrientation() throws {
        let printer = GooWriter.Printer(name: "ELEGOO Test", resolutionX: 20, resolutionY: 10, size: SIMD3(20, 10, 50),
                                        mirrorX: true, topRowIsBack: true)
        let raster = PlateRaster(machine: printer.machine) // 1 mm pixels.
        // A 1 × 1 mm square at the front-left corner of the plate.
        let corner = EncodedLayer.rasterize([PlateRect(x0: -10, y0: -5, x1: -9, y1: -4)], on: raster, contours: 1)
        let data = try GooWriter.write(layers: [corner, corner], preview: [], printer: printer, settings: .init())
        let bytes = [UInt8](data)
        func u32(_ at: Int) -> Int { bytes[at..<at + 4].reduce(0) { $0 << 8 | Int($1) } }
        XCTAssertEqual(Array(bytes[0..<12]), Array("V3.0".utf8) + Array(GooWriter.magic))
        XCTAssertEqual(Array(bytes.suffix(11)), Array(GooWriter.ending))
        let previews = 0xC2 + 2 * 116 * 116 + 2 + 2 * 290 * 290 + 2
        XCTAssertEqual(u32(previews), 2) // Layer count.
        XCTAssertEqual(bytes[previews + 8], 1) // Mirrored in X.
        // Header: fixed fields up to the layer-content offset, then the grey flag and transition count.
        let offsetField = previews + 4 + 2 + 2 + 1 + 1 + 5 * 4 + 1 + 8 * 4 + 4 + 16 * 4 + 2 + 2 + 1 + 4 + 3 * 4 + 8
        XCTAssertEqual(u32(offsetField), offsetField + 7)
        // First layer: definition (2 + 15 × 4 + 2), delimiter, data size, data, delimiter.
        var at = offsetField + 7 + 2 + 15 * 4 + 2
        XCTAssertEqual(Array(bytes[at..<at + 2]), [0x0D, 0x0A]); at += 2
        let size = u32(at); at += 4
        let runs = try GooWriter.runs(Data(bytes[at..<at + size]))
        XCTAssertEqual(Array(bytes[at + size..<at + size + 2]), [0x0D, 0x0A])
        // Front-left on the plate is the bottom row of the image (top row is the back), at its right end (mirrored).
        var pixels = [UInt8](); for run in runs { pixels += Array(repeating: run.value, count: run.count) }
        XCTAssertEqual(pixels.count, 200)
        XCTAssertEqual(pixels.indices.filter { pixels[$0] == 255 }, [9 * 20 + 19])
        XCTAssertEqual(try GooWriter.verify(data, printer: printer), 2)
        var damaged = data; damaged[at + 1] ^= 0xFF
        XCTAssertThrowsError(try GooWriter.verify(damaged, printer: printer))
    }

    func testSaturnProfileExportsGoo() throws {
        let profile = PrinterProfile.saturn4Ultra16K
        XCTAssertEqual(profile.fileExtension, "goo"); XCTAssertEqual(profile.machine.resolutionX, 15120)
        XCTAssertEqual(profile.machine.pixelX, 14, accuracy: 1e-6); XCTAssertEqual(profile.machine.pixelY, 19, accuracy: 1e-6)
        XCTAssertEqual(profile.layers.last?.exposure ?? 0, 2.3, accuracy: 1e-9)
        XCTAssertEqual(try profile.materials(version: "").count, ElegooResins.saturn4Ultra16K.count)
    }
}

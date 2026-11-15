import XCTest
import simd
@testable import ResinroomCore

/// The Photon Mono 4 Ultra's outline layers (see `PWSZ`).
final class AnycubicFormatsTests: XCTestCase {
    func testOutlineRoundTrip() throws {
        // A 10 × 4 mm rectangle drawn counter-clockwise, plus a disc that overlaps it.
        let a = SIMD2(0.0, 0.0), b = SIMD2(10.0, 0.0), c = SIMD2(10.0, 4.0), d = SIMD2(0.0, 4.0)
        let edges = [PWSZ.Edge(a, b), PWSZ.Edge(b, c), PWSZ.Edge(c, d), PWSZ.Edge(d, a)] + PWSZ.circle(.init(x: 10, y: 2, r: 1))
        let data = PWSZ.encode(edges, loops: 2)
        let layer = try PWSZ.decode(data)
        XCTAssertEqual(layer.loops, 2)
        XCTAssertEqual(Set(layer.edges.map { [$0.p.x, $0.p.y, $0.q.x, $0.q.y].map { Float($0) } }),
                       Set(edges.map { [$0.p.x, $0.p.y, $0.q.x, $0.q.y].map { Float($0) } }), "Each edge keeps its direction")
        // Twice the area as Workshop writes it: overlaps counted twice, as its own files do.
        XCTAssertEqual(Double(layer.twiceArea), 2 * (40 + .pi), accuracy: 0.05)
        // Stored rising and sorted by their lower end.
        let bytes = [UInt8](data)
        let lows = (0..<edges.count).map { i -> Float in
            let o = 48 + 17 * i
            return Float(bitPattern: UInt32(bytes[o + 4]) | UInt32(bytes[o + 5]) << 8 | UInt32(bytes[o + 6]) << 16 | UInt32(bytes[o + 7]) << 24)
        }
        XCTAssertEqual(lows, lows.sorted())
        // Filled by nonzero winding: the overlap is solid, so the union is 40 mm² plus the half disc outside.
        // Read back in the plate's frame (half a turn from Workshop's), so it's at x −11…0, y −4…0.
        let raster = PlateRaster(width: 300, height: 120, pitchX: 0.05, pitchY: 0.05, centerX: -5, centerY: -2)
        let filled = try PWSZ.rasterize(data, on: raster)
        XCTAssertEqual(Double(filled.litPixels) * 0.0025, 40 + .pi / 2, accuracy: 0.6)
    }

    /// Workshop's own exports, when they're on this Mac: our reader fills each outline to the area Workshop recorded.
    func testReadsWorkshopOutlines() throws {
        let url = URL(fileURLWithPath: NSHomeDirectory() + "/Downloads/anycubic-printers-to-add/anycubic-photon-mono-4-ultra.pm4u")
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("No Workshop Mono 4 Ultra export here") }
        let file = try PP1File(archive: ZipArchive(data: Data(contentsOf: url)))
        let scene = try file.entry("scene.slice"), pixel = file.machine.pixelX * file.machine.pixelY / 1e6
        for i in [0, 100, 200, file.layers.count - 1] {
            let recorded = Double(Float(bitPattern: scene.u32(0x18c + 64 * i + 4)))
            XCTAssertEqual(Double(try file.layer(i).litPixels) * pixel, recorded, accuracy: recorded * 0.005, "layer \(i)")
        }
    }

    /// A box off to the right (+x) and back (+y) of the plate centre, sliced for `printer`.
    private func export(_ printer: String) throws -> (data: Data, profile: PrinterProfile) {
        let profile = try PrinterProfile.named(printer)
        // 8 × 4 × 2 mm, standing on the plate, centred at x 20, y 10.
        let unit = Mesh.calibrationBlock() // 30 × 20 × 40, centred in XY, z from 0.
        let positions = unit.positions.map { p in SIMD3(p.x / 30 * 8 + 20, p.y / 20 * 4 + 10, p.z / 40 * 2) }
        let part = SceneObject(name: "Box", mesh: try Mesh(positions: positions, indices: unit.indices))
        return (try PlateExport.export([part], printer: profile), profile)
    }

    func testOutlinePrinterWritesTurnedOutlines() throws {
        let (data, profile) = try export("Anycubic Photon Mono 4 Ultra")
        XCTAssertEqual(profile.layerForm, .outlines)
        let file = try PP1File(archive: ZipArchive(data: data))
        XCTAssertTrue(file.entryNames.filter { $0.hasPrefix("layer_images/") }.allSatisfy { $0.hasSuffix(".pwszImg") })
        let layer = try PWSZ.decode(file.entry("layer_images/layer_5.pwszImg"))
        // Workshop's frame is half a turn from the plate: the box shows up left (−x) and front (−y).
        XCTAssertEqual(layer.box.minX, -24, accuracy: 0.01); XCTAssertEqual(layer.box.maxX, -16, accuracy: 0.01)
        XCTAssertEqual(layer.box.minY, -12, accuracy: 0.01); XCTAssertEqual(layer.box.maxY, -8, accuracy: 0.01)
        XCTAssertEqual(Double(layer.twiceArea) / 2, 32, accuracy: 0.01)
        // Read back in the plate's frame, it's where the box is.
        let filled = try file.layer(5), raster = PlateRaster(machine: file.machine)
        let box = try XCTUnwrap(filled.litBounds)
        XCTAssertEqual(raster.x(column: box.minX), 16, accuracy: 0.05); XCTAssertEqual(raster.y(row: box.minY), 8, accuracy: 0.05)
    }
}

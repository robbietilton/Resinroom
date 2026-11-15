import XCTest
import simd
@testable import ResinroomCore

/// The Anycubic printers beyond the P1: outline layers (M7, M7 Pro, Mono 4 Ultra), turned pixel layers, and the older
/// single-file format (Mono 4, M5, M5s, M5s Pro).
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
        let url = URL(fileURLWithPath: NSHomeDirectory() + "/Downloads/anycubic-printers-to-add/anycubic-photon-mono-m7.pm7")
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("No Workshop M7 export here") }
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
        let (data, profile) = try export("Anycubic Photon Mono M7")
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

    func testPixelPrintersTurnUnlessWorkshopDoes() throws {
        // The M7 Max's screen is turned by Workshop (rotate_z 180), as the P1's: pixels as on the plate.
        let max = try export("Anycubic Photon Mono M7 Max")
        XCTAssertEqual(max.profile.layerForm, .pixels)
        let file = try PP1File(archive: ZipArchive(data: max.data))
        let box = try XCTUnwrap(try file.layer(5).litBounds), raster = PlateRaster(machine: file.machine)
        XCTAssertEqual(raster.x(column: box.minX), 16, accuracy: 0.1)
    }

    func testOlderFormatPrinters() throws {
        for name in ["Anycubic Photon Mono 4", "Anycubic Photon Mono M5", "Anycubic Photon Mono M5s", "Anycubic Photon Mono M5s Pro"] {
            let (data, profile) = try export(name)
            XCTAssertEqual(profile.layerForm, .turnedPixels, name)
            let ours = try PWSWriter.Template(data), template = try PWSWriter.Template(profile.entry("printer.pws"))
            XCTAssertEqual(ours.version, template.version, name)
            // The printer's own parts are kept byte for byte: software, colour table, extra, machine.
            for k in [1, 3, 5, 6] { XCTAssertEqual(ours.region(k), template.region(k), "\(name) section \(k)") }
            // HEADER: only this print's volume, price and time differ from the export (its default resin is the export's).
            let header = ours.region(0), original = template.region(0)
            let changed = stride(from: 16, to: header.count, by: 4).filter { header.u32($0) != original.u32($0) }.map { $0 - 16 }
            XCTAssertEqual(Set(changed).subtracting([36, 56, 68]), [], name)
            // The layer table points at each layer image in turn, which run to the end of the file.
            let table = ours.region(4), count = Int(table.u32(16))
            var at = ours.offsets[7]
            for i in 0..<count {
                XCTAssertEqual(Int(table.u32(20 + 32 * i)), at, "\(name) layer \(i)")
                at += Int(table.u32(20 + 32 * i + 4))
            }
            XCTAssertEqual(at, data.count, name)
            // Workshop doesn't turn these printers' screens: the box is half a turn round, left (−x) and front (−y).
            let image = data.subdata(in: Int(table.u32(20 + 32 * 5))..<Int(table.u32(20 + 32 * 6)))
            let raster = PlateRaster(machine: profile.machine)
            let box = try XCTUnwrap(try PW0.decode(image, width: raster.width, height: raster.height).litBounds)
            XCTAssertEqual(raster.x(column: box.maxX + 1), -16, accuracy: 0.1, name)
            XCTAssertEqual(raster.y(row: box.maxY + 1), -8, accuracy: 0.1, name)
            if ours.offsets.count > 9 {
                let sub = ours.region(9)
                XCTAssertEqual(Int(sub.u32(16)), count, name)
                XCTAssertEqual(Int(sub.u32(24)), ours.offsets[7], name)
            }
        }
    }
}

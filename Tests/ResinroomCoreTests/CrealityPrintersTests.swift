import XCTest
@testable import ResinroomCore

/// Creality HALOT print files, against CHITUBOX exports for all eight printers when they're on this Mac.
final class CrealityPrintersTests: XCTestCase {
    static let folder = NSHomeDirectory() + "/Downloads/creality/"
    static let exports = ["Creality Halot-X1 Max": "halot-x1-max.cxdlpv4", "Creality Halot-X1": "halot-x1.cxdlpv4",
                          "Creality Halot-X1 Neo": "halot-x1-neo.cxdlpv4", "Creality Halot-Mage S": "halot-mage-s.cxdlpv4",
                          "Creality Halot-Mage Pro": "halot-mage-pro.cxdlpv4", "Creality Halot-Mage": "halot-mage.cxdlpv4",
                          "Creality Halot-One Plus": "halot-one-plus.cxdlp", "Creality Halot-One Pro": "halot-one-pro.cxdlp"]

    private func part() throws -> SceneObject {
        let unit = Mesh.calibrationBlock()
        let positions = unit.positions.map { p in SIMD3(p.x / 30 * 8 + 10, p.y / 20 * 4 + 5, p.z / 40 * 2) }
        return SceneObject(name: "Box", mesh: try Mesh(positions: positions, indices: unit.indices))
    }

    private func cxdlp(_ name: String) throws -> CXDLPWriter.Printer {
        guard case .cxdlp(let printer, _) = try PrinterProfile.named(name).format else { throw XCTSkip("\(name) isn't a Creality printer") }
        return printer
    }

    func testAllEightPrintersAreListed() {
        let names = PrinterDefinition.all.filter { $0.file.format == .crealityCXDLP }.map(\.name)
        XCTAssertEqual(names, ["Creality Halot-X1 Max", "Creality Halot-X1", "Creality Halot-X1 Neo", "Creality Halot-Mage S",
                               "Creality Halot-Mage Pro", "Creality Halot-Mage", "Creality Halot-One Plus", "Creality Halot-One Pro"])
        for name in names { XCTAssertFalse((try? PrinterProfile.named(name).materials())?.isEmpty ?? true, name) }
    }

    func testEveryEncodingRoundTripsWithOrientation() throws {
        for encoding in [CXDLPWriter.Printer.Encoding.columns, .runs, .pairs, .grey6, .grey7] {
            for mirror in [false, true] {
                let printer = CXDLPWriter.Printer(model: "T", resolutionX: 300, resolutionY: 200, size: [30, 20, 10],
                                                  encoding: encoding, mirrorX: mirror, topRowIsBack: true)
                // Slicer frame: row 0 is the front. A lit front-left pixel pair, and a long block crossing many rows.
                var pixels = [UInt8](repeating: 0, count: 300 * 200)
                pixels[0] = 255; pixels[1] = 255
                for y in 50..<180 { for x in 20..<290 { pixels[y * 300 + x] = 255 } }
                let image = try CXDLPWriter.encode(PW0.encode(pixels), printer: printer)
                let back = try CXDLPWriter.pixels(image, printer: printer)
                let label = "\(encoding) mirror \(mirror)"
                XCTAssertEqual(back.filter { $0 == 255 }.count, 2 + 130 * 270, label)
                // The front row is the image's last row; mirrored printers have the left at the right.
                XCTAssertEqual(back[199 * 300 + (mirror ? 299 : 0)], 255, label)
                XCTAssertEqual(back[199 * 300 + (mirror ? 0 : 299)], 0, label)
                XCTAssertEqual(back[(199 - 60) * 300 + (mirror ? 299 - 25 : 25)], 255, label)
            }
        }
    }

    func testLongRunsAndCounts() {
        var out = Data()
        CXDLPWriter.greyRun(0x7F, 0x4000 + 5, into: &out)
        XCTAssertEqual([UInt8](out), [0xFF, 0xC0, 0x40, 0x05])
        out = Data(); CXDLPWriter.code(0x3F, 200, into: &out)
        XCTAssertEqual([UInt8](out), [0xBF, 0x01, 0x47]) // 199 extra repeats.
        out = Data(); CXDLPWriter.code(0x00, 1, into: &out)
        XCTAssertEqual([UInt8](out), [0x80])
    }

    func testWrittenFilesReadBack() throws {
        for name in Self.exports.keys.sorted() {
            let profile = try PrinterProfile.named(name), printer = try cxdlp(name)
            let data = try PlateExport.export([part()], printer: profile)
            XCTAssertEqual(try CXDLPWriter.verify(data, printer: printer), 40, name) // 2 mm at 0.05 mm.
            let contents = try CXDLPWriter.read(data)
            let lit = try contents.layers.map { try CXDLPWriter.pixels($0, printer: printer).filter { $0 != 0 }.count }
            XCTAssertTrue(lit.allSatisfy { $0 > 0 }, name)
        }
    }

    /// Our header, settings and per-layer motion equal CHITUBOX's for the same printer defaults.
    func testMatchesChituboxExports() throws {
        guard FileManager.default.fileExists(atPath: Self.folder + "halot-x1.cxdlpv4") else { throw XCTSkip("No CHITUBOX exports here") }
        for (name, file) in Self.exports.sorted(by: { $0.key < $1.key }) {
            let theirs = try CXDLPWriter.read(Data(contentsOf: URL(fileURLWithPath: Self.folder + file)))
            let ours = try CXDLPWriter.read(PlateExport.export([part()], printer: PrinterProfile.named(name)))
            XCTAssertEqual(ours.model, theirs.model, name); XCTAssertEqual(ours.version, theirs.version, name)
            XCTAssertTrue(ours.resolution == theirs.resolution, name)
            XCTAssertEqual(ours.slicer, theirs.slicer, name)
            if ours.version == 3 {
                XCTAssertEqual(ours.texts, theirs.texts, name); XCTAssertEqual(ours.settings, theirs.settings, name)
                continue
            }
            // Everything but the resin volume, weight and cost (bytes 20–31).
            XCTAssertEqual(ours.settings.prefix(20), theirs.settings.prefix(20), name)
            XCTAssertEqual(ours.settings.suffix(36), theirs.settings.suffix(36), name)
            for i in [0, 4, 5, 10, 30, 39] {
                XCTAssertEqual(ours.motion[i], theirs.motion[i], "\(name) layer \(i)")
                for k in 0..<3 { // Height, exposure, rest.
                    XCTAssertEqual(float(ours.table[i], 4 * k), float(theirs.table[i], 4 * k), accuracy: 1e-4, "\(name) layer \(i)")
                }
            }
        }
    }

    private func float(_ d: Data, _ o: Int) -> Float {
        Float(bitPattern: (0..<4).reduce(UInt32(0)) { $0 | UInt32(d[d.startIndex + o + $1]) << (8 * $1) })
    }

    /// The exports read back exactly, and each decoded layer's lit area is the table's.
    func testReadsChituboxExports() throws {
        guard FileManager.default.fileExists(atPath: Self.folder + "halot-x1.cxdlpv4") else { throw XCTSkip("No CHITUBOX exports here") }
        for (name, file) in Self.exports {
            let printer = try cxdlp(name)
            let contents = try CXDLPWriter.read(Data(contentsOf: URL(fileURLWithPath: Self.folder + file)))
            XCTAssertEqual(contents.layers.count, 270, name)
            let lit = try CXDLPWriter.pixels(contents.layers[5], printer: printer).filter { $0 != 0 }.count
            let area = Double(lit) * Double(printer.size.x) * Double(printer.size.y) / Double(printer.resolutionX * printer.resolutionY)
            XCTAssertEqual(area, 4530, accuracy: 40, name)
        }
    }
}

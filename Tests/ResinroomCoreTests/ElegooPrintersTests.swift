import XCTest
@testable import ResinroomCore

/// The Elegoo printers beyond the Saturn 4 Ultra 16K, against CHITUBOX `.goo` exports for each when they're on this Mac.
final class ElegooPrintersTests: XCTestCase {
    /// Offset of the header's resolution, after the previews.
    static let facts = 12 + 32 + 24 + 24 + 32 + 32 + 32 + 6 + 116 * 116 * 2 + 2 + 290 * 290 * 2 + 2 + 4

    private func header(_ data: Data) -> (res: [UInt16], mirror: UInt8, size: [Float], motion: [Float], name: String) {
        let b = [UInt8](data)
        func be16(_ o: Int) -> UInt16 { UInt16(b[o]) << 8 | UInt16(b[o + 1]) }
        func beF(_ o: Int) -> Float { Float(bitPattern: UInt32(b[o]) << 24 | UInt32(b[o + 1]) << 16 | UInt32(b[o + 2]) << 8 | UInt32(b[o + 3])) }
        let o = Self.facts
        let name = String(decoding: b[(12 + 32 + 24 + 24)..<(12 + 32 + 24 + 24 + 32)].prefix { $0 != 0 }, as: UTF8.self)
        let motionAt = o + 4 + 2 + 20 + 1 + 32 + 4
        return ([be16(o), be16(o + 2)], b[o + 4], (0..<3).map { beF(o + 6 + 4 * $0) }, (0..<16).map { beF(motionAt + 4 * $0) }, name)
    }

    private func part() throws -> SceneObject {
        let unit = Mesh.calibrationBlock()
        let positions = unit.positions.map { p in SIMD3(p.x / 30 * 8 + 10, p.y / 20 * 4 + 5, p.z / 40 * 2) }
        return SceneObject(name: "Box", mesh: try Mesh(positions: positions, indices: unit.indices))
    }

    func testTwoStageLiftIsWritten() throws {
        let printer = try PrinterProfile.named("Elegoo Mars 4 Ultra")
        let data = try PlateExport.export([part()], printer: printer)
        // Lift 2 mm at 75, then 3 mm at 230; retract 3 mm at 230, then 2 mm at 75 (as CHITUBOX writes it).
        XCTAssertEqual(header(data).motion, [2, 75, 2, 75, 3, 230, 3, 230, 3, 230, 3, 230, 2, 75, 2, 75])
        // And on every layer.
        let bytes = [UInt8](data), at = Self.facts + 4 + 2 + 20 + 1 + 32 + 4 + 64 + 4 + 1 + 16 + 8
        let start = bytes[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }
        let first = Array(bytes[start...])
        func beF(_ o: Int) -> Float { Float(bitPattern: UInt32(first[o]) << 24 | UInt32(first[o + 1]) << 16 | UInt32(first[o + 2]) << 8 | UInt32(first[o + 3])) }
        XCTAssertEqual((0..<8).map { beF(2 + 4 * (7 + $0)) }, [2, 75, 3, 230, 3, 230, 2, 75])
        // A tilting printer has no second stage.
        let tilting = try PlateExport.export([part()], printer: PrinterProfile.named("Elegoo Mars 5 Ultra"))
        XCTAssertEqual(Array(header(tilting).motion.suffix(8)), Array(repeating: 0, count: 8))
    }

    func testMatchesChituboxExports() throws {
        let folder = NSHomeDirectory() + "/Downloads/elegoo-printers/"
        let exports = ["Elegoo Mars 4 Ultra": "elegoo-mars4-ultra.goo", "Elegoo Mars 5 Ultra": "elegoo-mars5-ultra.goo",
                       "Elegoo Saturn 3 Ultra": "elegoo-saturn3-ultra.goo", "Elegoo Saturn 4 Ultra": "elegoo-saturn4-ultra.goo"]
        guard FileManager.default.fileExists(atPath: folder + exports.values.first!) else { throw XCTSkip("No CHITUBOX exports here") }
        for (name, file) in exports {
            let theirs = header(try Data(contentsOf: URL(fileURLWithPath: folder + file)))
            let ours = header(try PlateExport.export([part()], printer: PrinterProfile.named(name)))
            XCTAssertEqual(ours.name, theirs.name, name)
            XCTAssertEqual(ours.res, theirs.res, name); XCTAssertEqual(ours.mirror, theirs.mirror, name)
            XCTAssertEqual(ours.size, theirs.size, name); XCTAssertEqual(ours.motion, theirs.motion, name)
        }
    }
}

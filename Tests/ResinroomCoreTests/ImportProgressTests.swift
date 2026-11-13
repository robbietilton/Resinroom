import XCTest
import Foundation
@testable import ResinroomCore

final class ImportProgressTests: XCTestCase {
    private final class Fractions: @unchecked Sendable {
        private var values: [Double] = [], lock = NSLock()
        func add(_ v: Double) { lock.lock(); values.append(v); lock.unlock() }
        var all: [Double] { lock.lock(); defer { lock.unlock() }; return values }
    }
    /// A grid of quads, big enough for reading to report several times.
    private func grid(_ n: Int) -> String {
        var text = ""
        for y in 0...n { for x in 0...n { text += "v \(x) \(y) 0\n" } }
        for y in 0..<n { for x in 0..<n {
            let a = y*(n+1)+x+1
            text += "f \(a) \(a+1) \(a+n+2) \(a+n+1)\n"
        } }
        return text
    }
    func testOBJAndSTLReadingReportRisingProgress() throws {
        let obj = Fractions()
        let mesh = try MeshImporter.load(data: Data(grid(150).utf8), fileExtension: "obj") { obj.add($0) }
        XCTAssertEqual(mesh.triangleCount, 150*150*2)
        XCTAssertGreaterThan(obj.all.count, 3)
        XCTAssertEqual(obj.all, obj.all.sorted())
        XCTAssertTrue(obj.all.allSatisfy { $0 >= 0 && $0 <= 0.9 })

        // Binary STL with 20,000 triangles.
        var data = Data(count: 80); var count = UInt32(20_000).littleEndian; data.append(Data(bytes: &count, count: 4))
        for i in 0..<20_000 {
            var record = [Float](repeating: 0, count: 12)
            record[3] = Float(i); record[6] = Float(i) + 1; record[10] = 1
            record.withUnsafeBytes { data.append(contentsOf: $0) }; data.append(contentsOf: [0, 0])
        }
        let stl = Fractions()
        _ = try MeshImporter.load(data: data, fileExtension: "stl") { stl.add($0) }
        XCTAssertGreaterThan(stl.all.count, 3)
        XCTAssertEqual(stl.all, stl.all.sorted())
    }
}

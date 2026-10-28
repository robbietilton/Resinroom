import XCTest
import CoreGraphics
import ImageIO
@testable import ResinroomCore

final class SupportsTests: XCTestCase {
    private let raster = PlateRaster(width: 40, height: 20, pitchX: 1, pitchY: 1)

    func testSTLUsesBedCornerOrigin() throws {
        var block = SceneObject(name: "b", mesh: .calibrationBlock()); block.transform.position = SIMD3(1, 2, 0)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rr-\(UUID()).stl")
        try PrusaSupports.stl(block, raster: raster).write(to: url); defer { try? FileManager.default.removeItem(at: url) }
        let mesh = try MeshImporter.load(url: url, unit: .millimeters)
        XCTAssertEqual(mesh.triangleCount, 12)
        XCTAssertEqual(mesh.bounds.minimum, SIMD3(-15 + 1 + 20, -10 + 2 + 10, 0)) // Plate centre (20, 10) on a 40 × 20 bed.
    }

    func testSL1LayersAreRotated180AndQuantized() throws {
        // PNG row 0 / column 0 is the +Y, +X corner of the plate.
        var png = [UInt8](repeating: 0, count: 40 * 20); png[0] = 255; png[1] = 128
        let file = try Self.sl1(layers: [png, [UInt8](repeating: 0, count: 800)], width: 40, height: 20)
        let archive = try SL1Archive(archive: ZipArchive(data: file))
        XCTAssertEqual(archive.layerNames, ["job00000.png", "job00001.png"])
        let layer = try archive.layer(0, raster: raster)
        let pixels = try PW0.decode(layer.image, width: 40, height: 20).pixels
        XCTAssertEqual(pixels[19 * 40 + 39], 255) // Last row, last column in Resinroom's raster.
        XCTAssertEqual(pixels[19 * 40 + 38], 136) // 128 → level 8 × 17.
        XCTAssertEqual(layer.litPixels, 2)
        XCTAssertEqual(layer.bounds, PlateRect(x0: 18, y0: 9, x1: 20, y1: 10))
        XCTAssertEqual(try archive.layer(1, raster: raster).litPixels, 0)
        XCTAssertThrowsError(try archive.layer(0, raster: PlateRaster(width: 10, height: 10, pitchX: 1, pitchY: 1)))
    }

    /// Set RESINROOM_PRUSASLICER to a built prusa-slicer binary to run the real support engine end to end.
    func testRealEngineIfAvailable() throws {
        guard let path = ProcessInfo.processInfo.environment["RESINROOM_PRUSASLICER"] else { throw XCTSkip("RESINROOM_PRUSASLICER not set") }
        let template = try PP1File(archive: ZipArchive(data: PP1WriterTests.template())) // 100 × 60 mm, 1 mm pixels, 0.5 mm layers.
        var part = SceneObject(name: "block", mesh: .calibrationBlock()); part.transform.scale = 0.5 // 15 × 10 × 20 mm.
        let file = try PP1File(archive: ZipArchive(data: PlateExport.exportWithSupports([part], template: template, prusaSlicer: URL(fileURLWithPath: path))))
        XCTAssertGreaterThan(file.layers.count, 40) // 20 mm part + 5 mm elevation + pad, at 0.5 mm.
        XCTAssertGreaterThan(try file.layer(0).litPixels, 15 * 10) // The pad is wider than the part.
        let top = try file.layer(file.layers.count - 3)
        XCTAssertEqual(Double(top.litPixels), 15 * 10, accuracy: 40) // Near the top only the part remains.
        let b = try XCTUnwrap(top.litBounds) // Centred on pixel (50, 30): the block stays where it was placed.
        XCTAssertEqual(Double(b.minX + b.maxX + 1) / 2, 50, accuracy: 1.5); XCTAssertEqual(Double(b.minY + b.maxY + 1) / 2, 30, accuracy: 1.5)
    }

    static func sl1(layers: [[UInt8]], width: Int, height: Int) throws -> Data {
        var zip = ZipWriter()
        try zip.add("config.ini", Data("jobDir = job\nnumFast = \(layers.count)\nnumSlow = 0\nlayerHeight = 0.05\n".utf8))
        for (i, pixels) in layers.enumerated() {
            let provider = CGDataProvider(data: Data(pixels) as CFData)!
            let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
                                decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
            let data = NSMutableData()
            let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, image, nil); CGImageDestinationFinalize(destination)
            try zip.add(String(format: "job%05d.png", i), data as Data)
        }
        return zip.finish()
    }
}

import XCTest
import Compression
@testable import ResinroomCore

final class PP1FileTests: XCTestCase {
    func testPW0RoundTripAndRunLimits() throws {
        // 5000-pixel black run exceeds one 12-bit run; a 20-pixel grey run exceeds one 4-bit run.
        let pixels = [UInt8](repeating: 0, count: 5000) + [UInt8](repeating: 136, count: 20) + [UInt8](repeating: 255, count: 100)
        let encoded = PW0.encode(pixels)
        XCTAssertEqual(try PW0.decode(encoded, width: 5120, height: 1).pixels, pixels)
        XCTAssertEqual(Array(encoded.prefix(4)), [0x0f, 0xff, 0x03, 0x89]) // 4095 black, then 905 black.
        XCTAssertThrowsError(try PW0.decode(encoded, width: 5000, height: 1))   // Too many pixels.
        XCTAssertThrowsError(try PW0.decode(encoded, width: 6000, height: 1))   // Too few pixels.
        XCTAssertThrowsError(try PW0.decode(Data([0xf0]), width: 1, height: 1)) // Truncated two-byte run.
    }

    func testDownsamplingKeepsSinglePixelFeatures() {
        var pixels = [UInt8](repeating: 0, count: 10 * 3); pixels[1 * 10 + 9] = 51 // Lone dim pixel in a partial block.
        let small = LayerRaster(width: 10, height: 3, pixels: pixels).downsampled(factor: 4)
        XCTAssertEqual(small.width, 3); XCTAssertEqual(small.height, 1)
        XCTAssertEqual(small.pixels, [0, 0, 51])
    }

    func testSyntheticPP1ReadsMetadataAndLayers() throws {
        let width = 64, height = 8
        var layer = [UInt8](repeating: 0, count: width * height)
        for x in 10...20 { layer[3 * width + x] = 255 }; layer[5 * width + 40] = 119
        let profile = #"{"machine_type":{"name":"Anycubic Photon P1","res_x":64,"res_y":8,"xy_pixel":16.8,"xy_pixel_y":24.8,"print_xsize":1.0752,"print_ysize":0.1984,"print_zsize":230,"rotate_z":180},"machine_extern":{"active_resins":["Anycubic@abs@NFEP@normal"]}}"#
        let controller = #"{"count":2,"paras":[{"exposure_time":25,"layer_index":0,"layer_minheight":0,"layer_thickness":0.05,"zup_height":9,"zup_speed":6},{"exposure_time":2,"layer_index":1,"layer_minheight":0.05,"layer_thickness":0.05,"zup_height":9,"zup_speed":6}]}"#
        let zip = Self.zip([("anycubic_photon_resins.pwsp", Data(profile.utf8), true),
                            ("layers_controller.conf", Data(controller.utf8), true),
                            ("print_info.json", Data(#"{"print_time":60,"volume":1.5,"weight":1.8}"#.utf8), false),
                            ("layer_images/layer_0.pw0Img", PW0.encode(layer), true),
                            ("layer_images/layer_1.pw0Img", PW0.encode([UInt8](repeating: 0, count: width * height)), false)])
        let file = try PP1File(archive: ZipArchive(data: zip))
        XCTAssertEqual(file.layers.map(\.exposure), [25, 2])
        XCTAssertEqual(file.machine.pixelY, 24.8)
        XCTAssertEqual(file.activeResin, "Anycubic@abs@NFEP@normal")
        XCTAssertEqual(file.summary?.printTime, 60)
        let raster = try file.layer(0)
        XCTAssertEqual(raster.litPixels, 12)
        XCTAssertEqual(raster.litBounds?.minX, 10); XCTAssertEqual(raster.litBounds?.maxX, 40)
        XCTAssertEqual(raster.litBounds?.minY, 3); XCTAssertEqual(raster.litBounds?.maxY, 5)
        XCTAssertNil(try file.layer(1).litBounds)
        XCTAssertThrowsError(try file.layer(2))

        var corrupt = zip; corrupt[60] ^= 0xff // Inside the first entry’s compressed bytes (header 30 + name 27).
        XCTAssertThrowsError(try PP1File(archive: ZipArchive(data: corrupt)))
    }

    /// Set RESINROOM_PP1_SAMPLE to a known-good Workshop export to check the reader against real data.
    func testKnownGoodWorkshopExportIfAvailable() throws {
        guard let path = ProcessInfo.processInfo.environment["RESINROOM_PP1_SAMPLE"] else {
            throw XCTSkip("RESINROOM_PP1_SAMPLE not set")
        }
        let file = try PP1File(url: URL(fileURLWithPath: path))
        XCTAssertEqual(file.machine.resolutionX, 13_312); XCTAssertEqual(file.machine.resolutionY, 5_120)
        XCTAssertEqual(file.layers.count, file.layers.last.map { $0.index + 1 })
        for index in [0, file.layers.count / 2, file.layers.count - 1] {
            let raster = try file.layer(index)
            XCTAssertGreaterThan(raster.litPixels, 0, "layer \(index)")
        }
    }

    /// Builds a ZIP with optional raw-DEFLATE entries and data-descriptor-style zero local sizes, like Workshop.
    static func zip(_ files: [(String, Data, Bool)]) -> Data {
        func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xff), UInt8(v >> 8 & 0xff)] }
        func le32(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8(v >> ($0 * 8) & 0xff) } }
        var out = Data(), central = Data()
        for (name, content, deflate) in files {
            var stored = content
            if deflate {
                var buffer = [UInt8](repeating: 0, count: content.count + 1024)
                let n = content.withUnsafeBytes { compression_encode_buffer(&buffer, buffer.count, $0.bindMemory(to: UInt8.self).baseAddress!, content.count, nil, COMPRESSION_ZLIB) }
                stored = Data(buffer.prefix(n))
            }
            let crc = CRC32.checksum(content), offset = UInt32(out.count), nameBytes = Array(name.utf8)
            let method = deflate ? 8 : 0
            out += le32(0x0403_4b50) + le16(20) + le16(0x0808) + le16(method) + le16(0) + le16(0)
            out += le32(0) + le32(0) + le32(0) + le16(nameBytes.count) + le16(0) + nameBytes
            out += stored
            central += le32(0x0201_4b50) + le16(20) + le16(20) + le16(0x0808) + le16(method) + le16(0) + le16(0)
            central += le32(crc) + le32(UInt32(stored.count)) + le32(UInt32(content.count))
            central += le16(nameBytes.count) + le16(0) + le16(0) + le16(0) + le16(0) + le32(0) + le32(offset) + nameBytes
        }
        let start = UInt32(out.count)
        out += central
        out += le32(0x0605_4b50) + le16(0) + le16(0) + le16(files.count) + le16(files.count)
        out += le32(UInt32(central.count)) + le32(start) + le16(0)
        return out
    }
}

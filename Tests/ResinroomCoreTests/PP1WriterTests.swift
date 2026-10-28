import XCTest
@testable import ResinroomCore

final class PP1WriterTests: XCTestCase {
    func testZipWriterRoundTrip() throws {
        var writer = ZipWriter()
        let repetitive = Data(repeating: 7, count: 10_000), tiny = Data("x".utf8)
        try writer.add("a.bin", repetitive); try writer.add("dir/b.txt", tiny); try writer.add("empty", Data())
        let archive = try ZipArchive(data: writer.finish())
        XCTAssertEqual(try archive.read("a.bin"), repetitive)
        XCTAssertLessThan(archive.entries["a.bin"]!.compressedSize, 200) // Deflated.
        XCTAssertEqual(try archive.read("dir/b.txt"), tiny)
        XCTAssertEqual(try archive.read("empty"), Data())
    }

    func testPixelCentreRule() {
        let raster = PlateRaster(width: 10, height: 4, pitchX: 1, pitchY: 2)
        XCTAssertEqual(raster.columns(0, 1), 5..<6)       // Column 5's centre is x = 0.5.
        XCTAssertEqual(raster.columns(-0.5, 0.5), 4..<5)  // Half-open: x = 0.5 is excluded.
        XCTAssertEqual(raster.columns(-100, 100), 0..<10) // Clamped to the screen.
        XCTAssertEqual(raster.rows(0, 2), 2..<3)
        let layer = EncodedLayer.rasterize([PlateRect(x0: 0, y0: 0, x1: 3, y1: 2), PlateRect(x0: 1, y0: 0, x1: 4, y1: 4)], on: raster, contours: 1)
        XCTAssertEqual(layer.litPixels, 4 + 3) // Overlap counted once: row 2 → columns 5–8, row 3 → columns 6–8.
        let decoded = try! PW0.decode(layer.image, width: 10, height: 4)
        XCTAssertEqual(Array(decoded.pixels[20..<30]), [0, 0, 0, 0, 0, 255, 255, 255, 255, 0])
        XCTAssertEqual(Array(decoded.pixels[30..<40]), [0, 0, 0, 0, 0, 0, 255, 255, 255, 0])
        XCTAssertEqual(layer.bounds, PlateRect(x0: 0, y0: 0, x1: 4, y1: 4))
    }

    func testCalibrationJobReadsBackThroughReader() throws {
        let template = try PP1File(archive: ZipArchive(data: Self.template()))
        let raster = PlateRaster(machine: template.machine)
        let job = CalibrationPattern.job(raster: raster, thickness: 0.5) // 4 base + 4 step layers.
        let file = try PP1File(archive: ZipArchive(data: PP1Writer.write(job, template: template)))

        XCTAssertEqual(file.layers.count, 8)
        XCTAssertEqual(file.layers.map(\.exposure), [25, 2, 2, 2, 2, 2, 2, 2]) // Template's bottom layer, then its last layer.
        XCTAssertEqual(file.layers[3].height, 1.5, accuracy: 1e-6)
        XCTAssertEqual(file.activeResin, template.activeResin)
        for i in [0, 7] { XCTAssertEqual(try file.layer(i).litPixels, job.layers[i].litPixels) }
        XCTAssertGreaterThan(job.layers[0].litPixels, job.layers[7].litPixels)

        let scene = try file.entry("scene.slice")
        XCTAssertEqual(scene.u32(0x64), 8); XCTAssertEqual(scene.u32(0x188), 8)
        XCTAssertEqual(scene.count, 0x18c + 64 * 8 + 4)
        let area = Float(bitPattern: scene.u32(0x18c + 4))
        XCTAssertEqual(Double(area), Double(job.layers[0].litPixels) * 1 * 1, accuracy: 0.01) // 1000 µm pixels.
        let volumes = try file.entry("calc_layer_volumes.data")
        XCTAssertEqual(volumes.u32(0), 0x2025_1024); XCTAssertEqual(volumes.count, 16 + 48 * Int(volumes.u32(12)))
        let lcd = try JSONSerialization.jsonObject(with: file.entry("lcd_function.json")) as? [String: Any]
        XCTAssertEqual(((lcd?["models_processed_info"] as? [String: Any])?["models"] as? [[String: Any]])?.first?["name"] as? String,
                       "resinroom-calibration-L.stl")
        XCTAssertEqual(file.previewNames.count, 3)
    }

    /// A tiny Workshop-shaped template: 100 × 60 screen of 1 mm pixels, two-layer table (bottom 25 s, normal 2 s).
    static func template() -> Data {
        let profile = #"{"machine_type":{"name":"Anycubic Photon P1","res_x":100,"res_y":60,"xy_pixel":1000,"xy_pixel_y":1000,"print_xsize":100,"print_ysize":60,"print_zsize":230,"rotate_z":180},"machine_extern":{"active_resins":["Anycubic@abs@NFEP@normal"]}}"#
        let controller = #"{"count":2,"paras":[{"exposure_time":25,"layer_index":0,"layer_minheight":0,"layer_thickness":0.5,"zup_height":9,"zup_speed":6},{"exposure_time":2,"layer_index":1,"layer_minheight":0.5,"layer_thickness":0.5,"zup_height":9,"zup_speed":6}]}"#
        var scene = Data("ANYCUBIC-PWSZ".utf8) + Data(count: 3) + Data("AnycubicPhotonWorkshop Exports".utf8)
        scene += Data(count: 0x184 - scene.count); scene += Data("<---".utf8) + Data(count: 4) + Data("--->".utf8)
        let empty = PW0.encode(runs: [(0, 6000)])
        return PP1FileTests.zip([("anycubic_photon_resins.pwsp", Data(profile.utf8), true),
                                 ("layers_controller.conf", Data(controller.utf8), true),
                                 ("print_info.json", Data(#"{"print_time":1,"volume":2,"weight":2.4,"cost":0.44,"currency":"$"}"#.utf8), false),
                                 ("lcd_function.json", Data(#"{"models_processed_info":{"models":[{"name":"old.obj","source_from":5}]}}"#.utf8), false),
                                 ("software_info.conf", Data(#"{"version":"4.2.0"}"#.utf8), false),
                                 ("scene.slice", scene, true),
                                 ("layer_images/layer_0.pw0Img", empty, false), ("layer_images/layer_1.pw0Img", empty, false)])
    }
}

final class WorkshopJSONTests: XCTestCase {
    func testMatchesWorkshopFormatting() throws {
        let parsed = try WorkshopJSON.parse(Data(#"{"b":[1,2.5],"a":25.0,"s":"q\"x","n":null,"t":true}"#.utf8))
        XCTAssertEqual(String(decoding: parsed.data, as: UTF8.self),
                       "{\n    \"a\": 25.0,\n    \"b\": [\n        1,\n        2.5\n    ],\n    \"n\": null,\n    \"s\": \"q\\\"x\",\n    \"t\": true\n}")
        XCTAssertEqual(String(decoding: WorkshopJSON.double(Double(Float(0.05))).data, as: UTF8.self), "0.05000000074505806")
    }
}

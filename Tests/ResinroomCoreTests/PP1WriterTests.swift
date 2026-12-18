import XCTest
import ImageIO
import CoreGraphics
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
        XCTAssertEqual(raster.rows(8, 9), 4..<4)
        XCTAssertEqual(raster.columns(6, 7), 10..<10)
        XCTAssertEqual(raster.columns(-7, -6), 0..<0)
        let layer = EncodedLayer.rasterize([PlateRect(x0: 0, y0: 0, x1: 3, y1: 2), PlateRect(x0: 1, y0: 0, x1: 4, y1: 4)], on: raster, contours: 1)
        XCTAssertEqual(layer.litPixels, 4 + 3) // Overlap counted once: row 2 → columns 5–8, row 3 → columns 6–8.
        let decoded = try! PW0.decode(layer.image, width: 10, height: 4)
        XCTAssertEqual(Array(decoded.pixels[20..<30]), [0, 0, 0, 0, 0, 255, 255, 255, 255, 0])
        XCTAssertEqual(Array(decoded.pixels[30..<40]), [0, 0, 0, 0, 0, 0, 255, 255, 255, 0])
        XCTAssertEqual(layer.bounds, PlateRect(x0: 0, y0: 0, x1: 4, y1: 4))
    }

    func testCalibrationJobReadsBackThroughReader() throws {
        let template = try PrinterProfile(template: PP1File(archive: ZipArchive(data: Self.template())))
        let raster = PlateRaster(machine: template.machine)
        let job = CalibrationPattern.job(raster: raster, thickness: 0.5) // 4 base + 4 step layers.
        let file = try PP1File(archive: ZipArchive(data: PP1Writer.write(job, printer: template)))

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

    func testARenderedPictureBecomesThePrintersPreview() throws {
        // An 8 × 6 red PNG stands in for the rendered parts; each preview size is that picture scaled, not the top view.
        let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1); context.fill(CGRect(x: 0, y: 0, width: 8, height: 6))
        let png = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil); XCTAssertTrue(CGImageDestinationFinalize(destination))
        let p1 = PrinterProfile.photonP1
        let job = CalibrationPattern.job(raster: PlateRaster(machine: p1.machine), thickness: 0.05)
        let file = try PP1File(archive: ZipArchive(data: p1.write(PP1Writer.Job(modelName: "m", layers: job.layers, preview: [], picture: png as Data))))
        for (name, size) in zip(file.previewNames.sorted(), [(224, 168), (336, 252), (800, 600)]) {
            let source = try XCTUnwrap(CGImageSourceCreateWithData(try file.preview(name) as CFData, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual(image.width, size.0); XCTAssertEqual(image.height, size.1)
            var pixel = [UInt8](repeating: 0, count: 4)
            let probe = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            probe.draw(image, in: CGRect(x: -Double(size.0) / 2, y: -Double(size.1) / 2, width: Double(size.0), height: Double(size.1)))
            XCTAssertGreaterThan(pixel[0], 200); XCTAssertLessThan(pixel[1], 50) // Red, so it's the picture.
        }
    }

    func testBuiltInPhotonP1Profile() throws {
        let p1 = PrinterProfile.photonP1
        XCTAssertEqual(p1.machine.name, "Anycubic Photon P1")
        XCTAssertEqual(p1.machine.resolutionX, 13312); XCTAssertEqual(p1.machine.resolutionY, 5120)
        XCTAssertEqual(p1.activeResin, "Anycubic@abs_like_resin_2.0@NFEP@normal_print")
        let materials = try p1.materials(version: "built-in")
        XCTAssertEqual(materials.count, 42)
        // With no resin chosen, layers follow the default resin's preset.
        let s = try PP1Writer.LayerSettings(preset: try XCTUnwrap(materials.first { $0.id == p1.activeResin }))
        XCTAssertEqual(p1.layers.count, s.bottomLayers + 1)
        XCTAssertEqual(p1.layers.first?.exposure, s.bottomExposure); XCTAssertEqual(p1.layers.last?.exposure, s.exposure)
        XCTAssertEqual(p1.layers.last?.thickness, s.thickness)
        // Ships only Anycubic's factory resins: no user resins, paths or network addresses.
        let resins = try XCTUnwrap(try JSONSerialization.jsonObject(with: p1.entry("anycubic_photon_resins.pwsp")) as? [String: Any])
        XCTAssertEqual(((resins["machine_extern"] as? [String: Any])?["user_resins"] as? [Any])?.count, 0)
        for name in p1.entryNames where name != "scene.slice" {
            let text = String(decoding: try p1.entry(name), as: UTF8.self)
            XCTAssertNil(text.range(of: #"\b\d{1,3}(\.\d{1,3}){3}\b"#, options: .regularExpression), name)
            XCTAssertNil(text.range(of: "/Users/"), name)
        }
        // A job written with it reads back with the P1's screen and every resin swap works.
        let job = CalibrationPattern.job(raster: PlateRaster(machine: p1.machine), thickness: s.thickness)
        let file = try PP1File(archive: ZipArchive(data: PP1Writer.write(job, printer: p1)))
        XCTAssertEqual(file.machine.resolutionX, 13312); XCTAssertEqual(file.activeResin, p1.activeResin)
        XCTAssertEqual(file.layers.map(\.exposure), job.layers.indices.map { $0 < s.bottomLayers ? s.bottomExposure : s.exposure })
        for material in materials { XCTAssertNoThrow(try PP1Writer.activating(material.id, in: p1.entry("anycubic_photon_resins.pwsp"))) }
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

final class MaterialExportTests: XCTestCase {
    static func preset(_ id: String, bottomLayers: Int = 2, transition: Int = 0) -> MaterialProfile {
        let json = #"{"property":{"name":"\#(id)"},"slicepara":{"bott_layers":\#(bottomLayers),"bott_time":30.0,"exposure_time":3.5,"zthick":0.5,"zup_height":7.0,"zup_speed":4.0,"use_indivi_layerpara":0},"slice_extpara":{"transition_type":\#(transition)}}"#
        return MaterialProfile(id: id, resin: "Test", variant: "Normal", film: "NFEP", layerHeight: 0.5, exposure: 3.5, bottomExposure: 30,
                               bottomLayers: bottomLayers, temperature: 25, sourceVersion: "t", sourceHash: "h", originalPreset: Data(json.utf8), printer: MaterialProfile.photonP1)
    }

    func testActiveResinSwapPreservesOtherBytes() throws {
        let text = "{\n    \"factory_resins\": [{\"name\": \"A@x\"}, {\"name\": \"B@y\"}],\n    \"active_resins\": [\n            \"B@y\"\n        ],\n    \"z\": 1\n}"
        let swapped = String(decoding: try PP1Writer.activating("A@x", in: Data(text.utf8)), as: UTF8.self)
        XCTAssertEqual(swapped, text.replacingOccurrences(of: "\"active_resins\": [\n            \"B@y\"", with: "\"active_resins\": [\n            \"A@x\""))
        XCTAssertEqual(try PP1Writer.activating("B@y", in: Data(text.utf8)), Data(text.utf8))
        XCTAssertThrowsError(try PP1Writer.activating("C@z", in: Data(text.utf8)))
    }

    func testMaterialDrivesLayersAndRejectsTransitionPresets() throws {
        let template = try PrinterProfile(template: PP1File(archive: ZipArchive(data: PP1WriterTests.template())))
        XCTAssertThrowsError(try PP1Writer.LayerSettings(preset: Self.preset("t", transition: 1)))
        // The synthetic template's profile doesn't list this preset, so the resin swap must refuse.
        let job = PP1Writer.Job(modelName: "m", layers: CalibrationPattern.job(raster: PlateRaster(machine: template.machine), thickness: 0.5).layers,
                                preview: [], material: Self.preset("Missing@preset"))
        XCTAssertThrowsError(try PP1Writer.write(job, printer: template))
    }

    /// With RESINROOM_PP1_SAMPLE and Photon Workshop installed: the preset rule must reproduce the export's own layer table.
    func testPresetRuleReproducesWorkshopExportIfAvailable() throws {
        let library = URL(fileURLWithPath: "/Applications/AnycubicPhotonWorkshop.app/Contents/MacOS/machines/type/Anycubic Photon P1.pwsp")
        guard let path = ProcessInfo.processInfo.environment["RESINROOM_PP1_SAMPLE"], FileManager.default.fileExists(atPath: library.path) else {
            throw XCTSkip("RESINROOM_PP1_SAMPLE or Photon Workshop not available")
        }
        let template = try PP1File(url: URL(fileURLWithPath: path))
        let preset = try XCTUnwrap(try WorkshopProfiles.read(Data(contentsOf: library), version: "installed").first { $0.id == template.activeResin })
        let s = try PP1Writer.LayerSettings(preset: preset)
        for layer in template.layers {
            XCTAssertEqual(layer.exposure, layer.index < s.bottomLayers ? s.bottomExposure : s.exposure, accuracy: 1e-6, "layer \(layer.index)")
            XCTAssertEqual(layer.thickness, s.thickness, accuracy: 1e-6); XCTAssertEqual(layer.liftHeight, s.liftHeight, accuracy: 1e-6)
            XCTAssertEqual(layer.liftSpeed, s.liftSpeed, accuracy: 1e-6)
        }
        let profile = try template.entry("anycubic_photon_resins.pwsp")
        XCTAssertEqual(try PP1Writer.activating(preset.id, in: profile), profile)
    }
}

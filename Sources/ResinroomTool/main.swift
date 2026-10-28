import Foundation
import ResinroomCore

/// Developer tool, using a known-good Workshop export as the template:
/// `calibration <template.pp1> <output.pp1>` writes the asymmetric L calibration job;
/// `slice <template.pp1> <output.pp1> <model.stl|obj> [mm|cm|in] [preset id]` centres one mesh on the plate and slices it
/// (no supports, antialiased like the app), optionally with a factory preset from the installed Photon Workshop library.
/// Both re-read and verify every written layer.
/// `supports <template.pp1> <output.pp1> <model.stl|obj>` adds Resinroom's own supports and a pad.
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "supports", arguments.count == 4 {
    do {
        let started = Date()
        let template = try PP1File(url: URL(fileURLWithPath: arguments[1])), output = URL(fileURLWithPath: arguments[2])
        var object = SceneObject(name: URL(fileURLWithPath: arguments[3]).lastPathComponent,
                                 mesh: try MeshImporter.load(url: URL(fileURLWithPath: arguments[3]), unit: .millimeters))
        object.centerOnPlate()
        let planStart = Date()
        let plan = try SLASupports.plan([object], settings: .init(), thickness: template.layers.last!.thickness)
        print("\(plan.pillars.count) pillars (\(plan.pillars.filter(\.onPart).count) on the part), \(plan.braces.count) braces, planned in \(String(format: "%.2f", Date().timeIntervalSince(planStart))) s")
        try PlateExport.exportWithSupports([object], template: template).write(to: output, options: .atomic)
        let exported = Date()
        let written = try PP1File(url: output)
        let pixel = template.machine.pixelX * template.machine.pixelY / 1_000_000
        var volume = 0.0
        for i in written.layers.indices { volume += try written.layer(i).coveredPixels * pixel * written.layers[i].thickness }
        print("\(written.layers.count) layers, \(String(format: "%.2f", volume / 1000)) ml incl. supports; export \(String(format: "%.1f", exported.timeIntervalSince(started))) s")
        print("verified: every layer decodes → \(output.path)")
        exit(0)
    } catch { print("error: \(error.localizedDescription)"); exit(1) }
}
if arguments.first == "slice", (4...6).contains(arguments.count) {
    do {
        let started = Date()
        let template = try PP1File(url: URL(fileURLWithPath: arguments[1])), output = URL(fileURLWithPath: arguments[2])
        let unit: ImportUnit = ["cm": .centimeters, "in": .inches][arguments.count >= 5 ? arguments[4] : "mm"] ?? .millimeters
        var material: MaterialProfile?
        if arguments.count == 6 {
            let library = URL(fileURLWithPath: "/Applications/AnycubicPhotonWorkshop.app/Contents/MacOS/machines/type/Anycubic Photon P1.pwsp")
            material = try WorkshopProfiles.read(Data(contentsOf: library), version: "installed").first { $0.id == arguments[5] }
            guard material != nil else { throw ModelError.invalid("Preset \(arguments[5]) is not in the installed library.") }
        }
        let model = URL(fileURLWithPath: arguments[3])
        guard output.standardizedFileURL != URL(fileURLWithPath: arguments[1]).standardizedFileURL else { throw ModelError.invalid("Refusing to overwrite the template.") }
        var object = SceneObject(name: model.lastPathComponent, mesh: try MeshImporter.load(url: model, unit: unit)); object.centerOnPlate()
        guard BuildPlate.contains(object.worldBounds) else { throw ModelError.invalid("The model does not fit the build volume.") }
        try PlateExport.export([object], template: template, material: material, antialias: true).write(to: output, options: .atomic)
        let sliced = Date()
        // Verify by decoding every layer of the written file.
        let written = try PP1File(url: output)
        let pixel = template.machine.pixelX * template.machine.pixelY / 1_000_000
        var volume = 0.0 // Grey-weighted, so antialiased edges count by coverage.
        for i in written.layers.indices { volume += try written.layer(i).coveredPixels * pixel * written.layers[i].thickness }
        print("\(object.mesh.triangleCount) triangles, \(written.layers.count) layers, \(String(format: "%.2f", volume / 1000)) ml; export \(String(format: "%.1f", sliced.timeIntervalSince(started))) s, total \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        print("active resin \(written.activeResin ?? "?"); exposures \(Set(written.layers.map(\.exposure)).sorted()) s; layer \(written.layers[0].thickness) mm")
        print("verified: every layer decodes → \(output.path)")
        exit(0)
    } catch { print("error: \(error.localizedDescription)"); exit(1) }
}
guard arguments.first == "calibration", arguments.count == 3 else {
    print("usage: ResinroomTool calibration <template.pp1> <output.pp1>\n       ResinroomTool slice <template.pp1> <output.pp1> <model.stl|obj> [mm|cm|in]"); exit(2)
}
let templateURL = URL(fileURLWithPath: arguments[1]), output = URL(fileURLWithPath: arguments[2])
do {
    guard output.standardizedFileURL != templateURL.standardizedFileURL else { throw ModelError.invalid("Refusing to overwrite the template.") }
    let template = try PP1File(url: templateURL)
    let thickness = template.layers.last!.thickness
    let job = CalibrationPattern.job(raster: PlateRaster(machine: template.machine), thickness: thickness)
    try PP1Writer.write(job, template: template).write(to: output, options: .atomic)

    let written = try PP1File(url: output)
    guard written.layers.count == job.layers.count else { throw ModelError.invalid("Layer count mismatch after writing.") }
    for i in written.layers.indices where try written.layer(i).litPixels != job.layers[i].litPixels {
        throw ModelError.invalid("Layer \(i) does not decode to the pixels that were written.")
    }
    let pixel = template.machine.pixelX * template.machine.pixelY / 1_000_000
    for (label, layer) in [("base", job.layers.first!), ("step", job.layers.last!)] {
        let b = layer.bounds!
        print("\(label): \(layer.litPixels) px = \(String(format: "%.2f", Double(layer.litPixels) * pixel)) mm², x \(String(format: "%.3f…%.3f", b.x0, b.x1)) mm, y \(String(format: "%.3f…%.3f", b.y0, b.y1)) mm")
    }
    let top = written.layers.last!
    print("layers \(written.layers.count) × \(thickness) mm → \(String(format: "%.2f", top.height + top.thickness)) mm; exposures \(Set(written.layers.map(\.exposure)).sorted()) s; resin \(written.activeResin ?? "?")")
    if let s = written.summary { print("estimate \(Int(s.printTime / 60)) min, \(String(format: "%.2f", s.volume)) ml") }
    print("entries: \(written.entryNames.filter { !$0.hasPrefix("layer_images/") }.joined(separator: ", ")) + \(written.layers.count) layer images")
    print("verified: all layers decode to the written pixel counts → \(output.path)")
} catch {
    print("error: \(error.localizedDescription)"); exit(1)
}

import Foundation
import ResinroomCore

/// Developer tool, using the built-in Photon P1 profile:
/// `calibration <output.pp1>` writes the asymmetric L calibration job;
/// `slice <output.pp1> <model.stl|obj> [mm|cm|in] [preset id]` centres one mesh on the plate and slices it
/// (no supports, antialiased like the app), optionally with one of the profile's resin presets.
/// Both re-read and verify every written layer.
/// `supports <output.pp1> <model.stl|obj>` adds Resinroom's own supports and a pad.
let arguments = Array(CommandLine.arguments.dropFirst())
guard let anycubic = PrinterDefinition.all.first(where: { $0.file.format == .anycubicPP1 }),
      let printer = try? PrinterProfile.of(anycubic) else { print("error: no Anycubic printer definition"); exit(1) }
if arguments.first == "supports", arguments.count == 3 {
    do {
        let started = Date()
        let output = URL(fileURLWithPath: arguments[1])
        var object = SceneObject(name: URL(fileURLWithPath: arguments[2]).lastPathComponent,
                                 mesh: try MeshImporter.load(url: URL(fileURLWithPath: arguments[2]), unit: .millimeters))
        object.centerOnPlate()
        let planStart = Date()
        let plan = try SLASupports.plan([object], settings: .init(), thickness: printer.layers.last!.thickness)
        print("\(plan.pillars.count) pillars (\(plan.pillars.filter(\.onPart).count) on the part), \(plan.braces.count) braces, planned in \(String(format: "%.2f", Date().timeIntervalSince(planStart))) s")
        try PlateExport.exportWithSupports([object], printer: printer).write(to: output, options: .atomic)
        let exported = Date()
        let written = try PP1File(url: output)
        let pixel = printer.machine.pixelX * printer.machine.pixelY / 1_000_000
        var volume = 0.0
        for i in written.layers.indices { volume += try written.layer(i).coveredPixels * pixel * written.layers[i].thickness }
        print("\(written.layers.count) layers, \(String(format: "%.2f", volume / 1000)) ml incl. supports; export \(String(format: "%.1f", exported.timeIntervalSince(started))) s")
        print("verified: every layer decodes → \(output.path)")
        exit(0)
    } catch { print("error: \(error.localizedDescription)"); exit(1) }
}
if arguments.first == "slice", (3...5).contains(arguments.count) {
    do {
        let started = Date()
        let output = URL(fileURLWithPath: arguments[1])
        let unit: ImportUnit = ["cm": .centimeters, "in": .inches][arguments.count >= 4 ? arguments[3] : "mm"] ?? .millimeters
        var material: MaterialProfile?
        if arguments.count == 5 {
            material = try printer.materials().first { $0.id == arguments[4] }
            guard material != nil else { throw ModelError.invalid("Preset \(arguments[4]) is not in the printer profile.") }
        }
        let model = URL(fileURLWithPath: arguments[2])
        var object = SceneObject(name: model.lastPathComponent, mesh: try MeshImporter.load(url: model, unit: unit)); object.centerOnPlate()
        guard BuildPlate.contains(object.worldBounds) else { throw ModelError.invalid("The model does not fit the build volume.") }
        try PlateExport.export([object], printer: printer, material: material, antialias: true).write(to: output, options: .atomic)
        let sliced = Date()
        // Verify by decoding every layer of the written file.
        let written = try PP1File(url: output)
        let pixel = printer.machine.pixelX * printer.machine.pixelY / 1_000_000
        var volume = 0.0 // Grey-weighted, so antialiased edges count by coverage.
        for i in written.layers.indices { volume += try written.layer(i).coveredPixels * pixel * written.layers[i].thickness }
        print("\(object.mesh.triangleCount) triangles, \(written.layers.count) layers, \(String(format: "%.2f", volume / 1000)) ml; export \(String(format: "%.1f", sliced.timeIntervalSince(started))) s, total \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        print("active resin \(written.activeResin ?? "?"); exposures \(Set(written.layers.map(\.exposure)).sorted()) s; layer \(written.layers[0].thickness) mm")
        print("verified: every layer decodes → \(output.path)")
        exit(0)
    } catch { print("error: \(error.localizedDescription)"); exit(1) }
}
guard arguments.first == "calibration", arguments.count == 2 else {
    print("usage: ResinroomTool calibration <output.pp1>\n       ResinroomTool slice <output.pp1> <model.stl|obj> [mm|cm|in] [preset id]\n       ResinroomTool supports <output.pp1> <model.stl|obj>"); exit(2)
}
let output = URL(fileURLWithPath: arguments[1])
do {
    let thickness = printer.layers.last!.thickness
    let job = CalibrationPattern.job(raster: PlateRaster(machine: printer.machine), thickness: thickness)
    try PP1Writer.write(job, printer: printer).write(to: output, options: .atomic)

    let written = try PP1File(url: output)
    guard written.layers.count == job.layers.count else { throw ModelError.invalid("Layer count mismatch after writing.") }
    for i in written.layers.indices where try written.layer(i).litPixels != job.layers[i].litPixels {
        throw ModelError.invalid("Layer \(i) does not decode to the pixels that were written.")
    }
    let pixel = printer.machine.pixelX * printer.machine.pixelY / 1_000_000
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

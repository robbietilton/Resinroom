import Foundation
import ResinroomCore

/// Developer tool, using a known-good Workshop export as the template:
/// `calibration <template.pp1> <output.pp1>` writes the asymmetric L calibration job;
/// `slice <template.pp1> <output.pp1> <model.stl|obj> [mm|cm|in]` centres one mesh on the plate and slices it (no supports).
/// Both re-read and verify every written layer.
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "slice", (4...5).contains(arguments.count) {
    do {
        let started = Date()
        let template = try PP1File(url: URL(fileURLWithPath: arguments[1])), output = URL(fileURLWithPath: arguments[2])
        let unit: ImportUnit = ["cm": .centimeters, "in": .inches][arguments.count == 5 ? arguments[4] : "mm"] ?? .millimeters
        let model = URL(fileURLWithPath: arguments[3])
        guard output.standardizedFileURL != URL(fileURLWithPath: arguments[1]).standardizedFileURL else { throw ModelError.invalid("Refusing to overwrite the template.") }
        var object = SceneObject(name: model.lastPathComponent, mesh: try MeshImporter.load(url: model, unit: unit)); object.centerOnPlate()
        guard BuildPlate.contains(object.worldBounds) else { throw ModelError.invalid("The model does not fit the build volume.") }
        let raster = PlateRaster(machine: template.machine), thickness = template.layers.last!.thickness
        let slicer = try MeshSlicer(objects: [object])
        let count = slicer.layerCount(thickness: thickness)
        let results = Results(count: count)
        DispatchQueue.concurrentPerform(iterations: count) { i in results.set(i, slicer.layer(i, thickness: thickness, raster: raster)) }
        let layers = results.layers.map { $0! }
        let sliced = Date()
        let b = object.worldBounds
        let preview = [PlateRect(x0: Double(b.minimum.x), y0: Double(b.minimum.y), x1: Double(b.maximum.x), y1: Double(b.maximum.y))]
        try PP1Writer.write(PP1Writer.Job(modelName: object.name, layers: layers, preview: preview), template: template).write(to: output, options: .atomic)
        let written = try PP1File(url: output)
        guard written.layers.count == count else { throw ModelError.invalid("Layer count mismatch after writing.") }
        for i in written.layers.indices where try written.layer(i).litPixels != layers[i].litPixels {
            throw ModelError.invalid("Layer \(i) does not decode to the pixels that were written.")
        }
        let pixel = template.machine.pixelX * template.machine.pixelY / 1_000_000
        let volume = layers.reduce(0.0) { $0 + Double($1.litPixels) * pixel * thickness } / 1000
        print("\(object.mesh.triangleCount) triangles, \(count) layers, \(String(format: "%.2f", volume)) ml; slice \(String(format: "%.1f", sliced.timeIntervalSince(started))) s, total \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        print("verified: all layers decode to the written pixel counts → \(output.path)")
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

/// Layer results filled from concurrent workers.
final class Results: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var layers: [EncodedLayer?]
    init(count: Int) { layers = Array(repeating: nil, count: count) }
    func set(_ index: Int, _ layer: EncodedLayer) { lock.lock(); layers[index] = layer; lock.unlock() }
}

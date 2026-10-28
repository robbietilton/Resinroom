import Foundation
import ResinroomCore

/// Developer tool. `calibration <template.pp1> <output.pp1>` writes the asymmetric L calibration job
/// using a known-good Workshop export as the template, then re-reads and verifies every layer.
let arguments = CommandLine.arguments.dropFirst()
guard arguments.first == "calibration", arguments.count == 3 else {
    print("usage: ResinroomTool calibration <template.pp1> <output.pp1>"); exit(2)
}
let templateURL = URL(fileURLWithPath: arguments[arguments.startIndex + 1]), output = URL(fileURLWithPath: arguments[arguments.startIndex + 2])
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

// Headless regression check of the actual resize model; no window or mouse injection.
import Foundation
let source = try String(contentsOfFile: "App/ResinroomApp.swift", encoding: .utf8)
let start = source.range(of: "struct SidebarResizeDrag {")!.lowerBound
// Just the model: it ends at its own closing brace, at the start of a line.
let end = source.range(of: "\n}\n", range: start..<source.endIndex)!.upperBound
let model = String(source[start..<end])
let checks = #"""
func close(_ value: Double, _ expected: Double) {
    precondition(abs(value - expected) < 0.00001, "\(value) differs from \(expected)")
}
for scale in [1.0, 2.0] {
    let left = SidebarResizeDrag(initialWidth: 280, initialPointerX: 700, range: 240...360, trailing: false, displayScale: scale)
    // Layout can move the divider after each sample; a fixed global pointer must never feed that movement back.
    for offset in -100...150 {
        let pointer = 700 + Double(offset)
        let expected = min(360.0, max(240.0, 280 + Double(offset)))
        for _ in 0..<20 { close(left.width(at: pointer), expected) }
    }
    for pointer in [740.0, 760, 900, 750, 700, 650, 500, 700] {
        close(left.width(at: pointer), min(360, max(240, 280 + pointer - 700)))
    }
    let right = SidebarResizeDrag(initialWidth: 220, initialPointerX: 900, range: 180...300, trailing: true, displayScale: scale)
    for offset in -150...100 { close(right.width(at: 900 + Double(offset)), min(300, max(180, 220 - Double(offset)))) }
    for i in -1000...1000 {
        let width = left.width(at: 700 + Double(i) / 100)
        close(width * scale, (width * scale).rounded())
        precondition((240...360).contains(width))
    }
}
let invalidPreference = SidebarResizeDrag(initialWidth: 500, initialPointerX: 100, range: 240...360, trailing: false, displayScale: 2)
close(invalidPreference.width(at: 100), 360)
close(invalidPreference.width(at: 90), 350)
let leftCollapse = SidebarResizeDrag(initialWidth: 280, initialPointerX: 700, range: 240...360, trailing: false, displayScale: 2)
precondition(!leftCollapse.shouldCollapse(at: 660)) // At minimum is still resizing.
precondition(!leftCollapse.shouldCollapse(at: 612)) // Threshold is deliberate, not a rounding accident.
precondition(leftCollapse.shouldCollapse(at: 611))
precondition(!leftCollapse.shouldCollapse(at: 680)) // Returning before release cancels the collapse intent.
close(leftCollapse.restoredWidth, 280)
let rightCollapse = SidebarResizeDrag(initialWidth: 220, initialPointerX: 900, range: 180...300, trailing: true, displayScale: 2)
precondition(!rightCollapse.shouldCollapse(at: 940))
precondition(rightCollapse.shouldCollapse(at: 989))
precondition(!rightCollapse.shouldCollapse(at: 930))
close(rightCollapse.restoredWidth, 220)
// Dragging a collapsed rail outward opens the panel, and its edge then follows the pointer.
for (trailing, pointer, out) in [(false, 10.0, 1.0), (true, 1000.0, -1.0)] {
    let rail = SidebarResizeDrag(initialWidth: 300, initialPointerX: pointer, range: 240...360, trailing: trailing, displayScale: 2, startedCollapsed: true)
    precondition(rail.shouldCollapse(at: pointer))
    precondition(rail.shouldCollapse(at: pointer + out * 23))    // Not far enough yet.
    precondition(rail.shouldCollapse(at: pointer - out * 50))    // Dragging further into the edge stays collapsed.
    precondition(!rail.shouldCollapse(at: pointer + out * 24))
    close(rail.width(at: pointer + out * 24), 240)               // Opens at the minimum until the pointer catches up.
    close(rail.width(at: pointer + out * 268), 300)              // 32 rail + 268 travel: the edge is under the pointer.
    close(rail.width(at: pointer + out * 900), 360)
    precondition(rail.shouldCollapse(at: pointer + out * 10))    // Reversing in one drag collapses it again.
    close(rail.restoredWidth, 300)                               // And keeps the remembered width.
}
print("PASS sidebar resizing: stable coordinates, directions, bounds, pixels, collapse thresholds, reversal, restored width and rail drags")
"""#
let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-sidebar-check-" + UUID().uuidString)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: directory) }
let main = directory.appendingPathComponent("main.swift"), binary = directory.appendingPathComponent("check")
try (model + "\n" + checks).write(to: main, atomically: true, encoding: .utf8)
let compiler = Process(); compiler.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
compiler.arguments = ["swiftc", "-O", main.path, "-o", binary.path]
try compiler.run(); compiler.waitUntilExit()
guard compiler.terminationStatus == 0 else { exit(compiler.terminationStatus) }
let process = Process(); process.executableURL = binary
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)

// Exercise the real delegate directly; no windows, input injection, or UI automation.
import Foundation
let source = try String(contentsOfFile: "App/WorkspaceView.swift",encoding: .utf8)
let start = source.range(of: "private struct CommitTransformField:")!.lowerBound
let end = source.range(of: "/// Persistent printer context",range: start..<source.endIndex)!.lowerBound
let theme = try String(contentsOfFile: "App/ResinroomApp.swift", encoding: .utf8)
let interfaceStart = theme.range(of: "enum InterfaceSize:")!.lowerBound
let interfaceEnd = theme.range(of: "private struct InterfaceFont:")!.lowerBound
let paletteStart = theme.range(of: "enum AppTheme {")!.lowerBound
let paletteEnd = theme.range(of: "/// Shared hover/press feedback")!.lowerBound
let helper = String(theme[interfaceStart..<interfaceEnd]) + String(theme[paletteStart..<paletteEnd])
    + String(source[start..<end])
let checks = #"""
MainActor.assumeIsolated {
    var values: [Float] = []
    var focused = false
    let coordinator = CommitTransformField.Coordinator(.init(value: 1.23456, commit: { values.append($0) },
                                                              focusChanged: { focused = $0 }))
    let field = NSTextField()
    let began = Notification(name: NSControl.textDidBeginEditingNotification, object: field)
    let ended = Notification(name: NSControl.textDidEndEditingNotification,object: field)
    let changed = Notification(name: NSControl.textDidChangeNotification,object: field)
    field.stringValue = "1.23"
    coordinator.controlTextDidBeginEditing(began)
    precondition(focused, "Beginning an edit must highlight the outer field")
    coordinator.controlTextDidEndEditing(ended)
    precondition(!focused, "Ending an edit must clear the outer focus outline")
    precondition(values.isEmpty,"Untouched rounded display must not change full precision")
    field.stringValue = "90"
    coordinator.controlTextDidChange(changed)
    coordinator.controlTextDidEndEditing(ended)
    precondition(values == [90],"Focus loss must commit without Enter")
    coordinator.submit(field)
    precondition(values == [90],"End editing and Enter must not double commit")
    field.stringValue = "-12.5"
    coordinator.controlTextDidChange(changed)
    coordinator.submit(field)
    coordinator.controlTextDidEndEditing(ended)
    precondition(values == [90,-12.5],"Enter must commit once")
    coordinator.controlTextDidBeginEditing(began)
    precondition(focused, "Committing must retain the focus callback")
    coordinator.controlTextDidEndEditing(ended)
    precondition(!focused, "Ending the next edit must still clear focus")
    for invalid in ["", "-", "not a number", "NaN", "infinity"] {
        field.stringValue = invalid
        coordinator.controlTextDidChange(changed)
        coordinator.controlTextDidEndEditing(ended)
    }
    precondition(values == [90,-12.5],"Invalid/nonfinite input must not reach model")
    field.stringValue = "75"
    coordinator.controlTextDidChange(changed)
    let cancelled = coordinator.control(field,textView: NSTextView(),doCommandBy: #selector(NSResponder.cancelOperation(_:)))
    coordinator.controlTextDidEndEditing(ended)
    precondition(cancelled && values == [90,-12.5],"Escape must discard edit")
}
print("PASS: focus notifications, focus-loss commit, Enter deduplication, full-precision preservation, invalid input, Escape (delegate only).")
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-transform-field-check-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at: file) }
try ("import AppKit\nimport SwiftUI\n"+helper+checks).write(to: file,atomically: true,encoding: .utf8)
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
process.arguments = [file.path]
try process.run(); process.waitUntilExit()
exit(process.terminationStatus)

// Test actual routing methods against inert event/window/modal adapters; no input injection or windows.
import Foundation
let viewport = try String(contentsOfFile:"App/MetalViewport.swift",encoding:.utf8)
let start = viewport.range(of:"    /// Tool selection is separate")!.lowerBound
let end = viewport.range(of:"    @discardableResult\n    private func beginModal",range:start..<viewport.endIndex)!.lowerBound
let workspace = try String(contentsOfFile:"App/Workspace.swift",encoding:.utf8)
let toolStart = workspace.range(of:"enum TransformTool:")!.lowerBound
let toolEnd = workspace.range(of:"\nfinal class CancelFlag",range:toolStart..<workspace.endIndex)!.lowerBound
let catalog = try String(contentsOfFile:"Sources/ResinroomCore/KeyboardShortcuts.swift",encoding:.utf8)
let adapters = #"""
struct NSEvent {
    struct ModifierFlags: OptionSet {
        let rawValue: Int
        static let command = Self(rawValue:1), control = Self(rawValue:2), option = Self(rawValue:4), shift = Self(rawValue:8)
    }
    static let pressedMouseButtons = 0
    var keyCode: Int = 0
    var charactersIgnoringModifiers: String?
    var modifierFlags: ModifierFlags = []
    var isARepeat = false
}
final class ShortcutSettings {
    static let shared = ShortcutSettings()
    var preferences = ShortcutPreferences()
    func matches(_ action:ShortcutAction,_ event:NSEvent) -> Bool {
        preferences.binding(action) == ShortcutBinding(event.charactersIgnoringModifiers ?? "",event.modifierFlags.rawValue)
    }
    func reverseCycle(_ event:NSEvent) -> Bool {
        guard var binding = preferences.binding(.cycleTool) else { return false }
        binding.modifiers ^= 8
        return binding == ShortcutBinding(event.charactersIgnoringModifiers ?? "",event.modifierFlags.rawValue)
    }
}
enum KeyboardTransform { enum Operation { case move, rotate, scale } }
final class Workspace {
    var busyMessage: String?
    var tool: TransformTool = .move, transformPanel: TransformTool?
    var transformHidden = false
    var selection: Set<Int> = [1]
    var selectedObjects: [Int] { Array(selection) }
    var xrayEnabled = false, gizmoLocal = false
    func cancelSupportEdits() {}
    func confirmSupportEdits() {}
}
final class FakeWindow { func makeFirstResponder(_ responder: Any) {} }
final class FakeRenderer { var highlightedAxis: Int? }
final class FakePicking { func cancel() {} }
final class Harness {
    var workspace: Workspace? = Workspace()
    var isSlicePreview = false, needsDisplay = false
    var drag: Int?, boxDrag: Int?
    var cameraDrag = (isActive:false, unused:0)
    var window: FakeWindow? = FakeWindow(), renderer: FakeRenderer? = FakeRenderer(), picking: FakePicking?
    var starts: [KeyboardTransform.Operation] = []
    var constraints: [(Int?,Bool)] = []
    func beginModal(_ operation: KeyboardTransform.Operation,axis: Int? = nil,excluding: Bool = false) -> Bool {
        starts.append(operation); constraints.append((axis,excluding)); return true
    }
    func finishModal(confirm: Bool) {}
    func cancelStroke() {}
    func key(_ text: String,repeatKey: Bool = false,mods: NSEvent.ModifierFlags = []) -> Bool {
        let event = NSEvent(keyCode:text == "escape" ? 53 : (text == "tab" ? 48 : 0),charactersIgnoringModifiers:text,modifierFlags:mods,isARepeat:repeatKey)
        return handleToolShortcut(event) || handleTransformShortcut(event)
    }
"""#
let checks = #"""
}
for (key,tool,operation) in [("g",TransformTool.move,KeyboardTransform.Operation.move),("r",.rotate,.rotate),("s",.scale,.scale)] {
    let h = Harness(); h.workspace!.tool = tool == .move ? .rotate : .move
    precondition(h.key(key) && h.workspace!.transformPanel == tool && h.workspace!.tool == tool && h.starts.isEmpty,"Another tool's key switches to it first")
    precondition(h.key(key,repeatKey:true) && h.starts.isEmpty,"Held key must not enter instant mode")
    precondition(h.key(key) && h.starts == [operation],"A press for the active tool enters instant mode")
    precondition(h.key("escape") && h.workspace!.transformPanel == nil && h.workspace!.tool == tool,"Escape must disarm the shortcut without changing the active tool")
    precondition(h.key("escape") && h.workspace!.tool == tool,"Repeated idle Escape keeps the tool active")
    h.starts = []
    precondition(h.key(key) && h.starts == [operation],"With the tool still active, one press starts again")
}
for key in ["g","r","s"] {
    for (axisKey,axis) in [("x",0),("y",1),("z",2)] {
        let h = Harness(); h.workspace!.tool = key == "g" ? .rotate : .move
        precondition(h.key(key) && h.starts.isEmpty)
        precondition(h.key(axisKey) && h.starts.count == 1 && h.constraints.last!.0 == axis)
        let shifted = Harness(); shifted.workspace!.tool = key == "g" ? .rotate : .move
        precondition(shifted.key(key) && shifted.key(axisKey,mods:.shift) && shifted.constraints.last!.1)
        let repeated = Harness(); repeated.workspace!.tool = key == "g" ? .rotate : .move
        precondition(repeated.key(key) && repeated.key(axisKey,repeatKey:true) && repeated.starts.isEmpty)
    }
}
for (tool,operation) in [(TransformTool.move,KeyboardTransform.Operation.move),(.rotate,.rotate),(.scale,.scale)] {
    let toolbar = Harness(); toolbar.workspace!.tool = tool
    precondition(toolbar.workspace!.transformPanel == nil)
    precondition(toolbar.key("x") && toolbar.starts == [operation] && toolbar.constraints.last!.0 == 0,
                 "Axis keys must work for toolbar-selected tools without an open panel")
}
let axes = Harness()
precondition(axes.key(",") && axes.workspace!.gizmoLocal && axes.starts.isEmpty)
precondition(axes.key(",") && !axes.workspace!.gizmoLocal && axes.starts.isEmpty)
let removed = Harness(); removed.workspace!.tool = .rotate
precondition(!removed.key("v") && removed.workspace!.tool == .rotate && removed.starts.isEmpty,"V must not select Move")
let idle = Harness(); idle.workspace!.tool = .select
precondition(!idle.key("x") && idle.starts.isEmpty,"Select tool must not start an axis transform")
let h = Harness(); h.workspace!.tool = .scale
precondition(h.key("g") && h.key("r") && h.starts.isEmpty && h.workspace!.transformPanel == .rotate)
for key in ["a","w","v"] {
    precondition(!h.key(key) && h.workspace!.tool == .rotate,"Removed selection/move bindings must do nothing")
}
precondition(TransformTool.allCases == [.move,.rotate,.scale])
precondition(h.key("tab") && h.workspace!.tool == .scale && h.workspace!.transformPanel == nil)
precondition(h.key("tab") && h.workspace!.tool == .move)
precondition(h.key("tab",mods:.shift) && h.workspace!.tool == .scale)
ShortcutSettings.shared.preferences.overrides["move"] = ShortcutBinding("t")
let remapped = Harness(); remapped.workspace!.tool = .scale
precondition(!remapped.key("g"))
precondition(remapped.key("t") && remapped.starts.isEmpty)
precondition(remapped.key("t") && remapped.starts == [.move])
ShortcutSettings.shared.preferences = .init()
h.workspace!.transformPanel = nil
precondition(!h.key("g",mods:.command) && h.workspace!.transformPanel == nil)
h.workspace!.selection = []
precondition(h.key("r") && h.workspace!.tool == .rotate && h.starts.isEmpty,"With nothing selected, a tool key picks the tool")
precondition(h.key("r") && h.starts.isEmpty,"and never starts a transform")
precondition(!h.key("x"),"Axis keys need a selection")
h.workspace!.tool = .move
h.workspace!.selection = [1]; h.workspace!.busyMessage = "Busy"
precondition(!h.key("g"))
h.workspace!.busyMessage = nil; h.isSlicePreview = true
precondition(!h.key("g"))
h.isSlicePreview = false; h.drag = 1
precondition(!h.key("g"))
print("PASS: G/R/S switch then start (one press for the active tool), direct axis/plane entry, repeat suppression, reopening, tool switches, Escape and routing guards (inert adapters).")
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-shortcut-check-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at:file) }
try (catalog+"\n"+String(workspace[toolStart..<toolEnd])+adapters+String(viewport[start..<end])+checks).write(to:file,atomically:true,encoding:.utf8)
let process = Process()
process.executableURL = URL(fileURLWithPath:"/usr/bin/swift"); process.arguments = [file.path]
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)

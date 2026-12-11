import Foundation

public struct ShortcutBinding: Codable, Equatable, Sendable {
    public var key: String
    /// Command=1, Control=2, Option=4, Shift=8.
    public var modifiers: Int
    public init(_ key: String,_ modifiers: Int = 0) { self.key = key.lowercased(); self.modifiers = modifiers }
    public var display: String {
        let names = ["tab":"⇥","left":"←","right":"→","up":"↑","down":"↓","delete":"⌫","forwarddelete":"⌦","space":"Space"]
        return (modifiers&2 != 0 ? "⌃" : "")+(modifiers&4 != 0 ? "⌥" : "")+(modifiers&8 != 0 ? "⇧" : "")+(modifiers&1 != 0 ? "⌘" : "")+(names[key] ?? key.uppercased())
    }
}
public enum ShortcutAction: String, Codable, CaseIterable, Sendable, Identifiable {
    case move, rotate, scale, cycleTool, gizmoAxes, frame, cameraFront, cameraRight, cameraTop, projection, xray
    case resetPosition, resetRotation, resetScale
    case duplicate, newFolder, deleteSelection, previousLayer, nextLayer, previousIssue, nextIssue, toggleIssueMarks
    case newProject, importModel, openProject, saveProject, saveAs, exportPrint, openPrint, undo, redo
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .move: "Move tool / instant move"; case .rotate: "Rotate tool / instant rotate"; case .scale: "Scale tool / instant scale"
        case .cycleTool: "Cycle transform tools"; case .gizmoAxes: "Global / local gizmo axes"; case .frame: "Focus selected objects"
        case .cameraFront: "Front view"; case .cameraRight: "Right view"; case .cameraTop: "Top view"; case .projection: "Perspective / orthographic"
        case .xray: "Toggle X-Ray"
        case .resetPosition: "Reset position (center and drop)"; case .resetRotation: "Reset rotation"; case .resetScale: "Reset scale"
        case .duplicate: "Duplicate selected"; case .newFolder: "New folder"; case .deleteSelection: "Delete selected"; case .previousLayer: "Layer down"; case .nextLayer: "Layer up"
        case .previousIssue: "Issue below"; case .nextIssue: "Issue above"; case .toggleIssueMarks: "Show / hide issue marks"
        case .newProject: "New project"; case .importModel: "Import model"; case .openProject: "Open project"; case .saveProject: "Save project"; case .saveAs: "Save project as"
        case .exportPrint: "Export print file"; case .openPrint: "Import print file"; case .undo: "Undo"; case .redo: "Redo"
        }
    }
    public var group: String {
        switch self {
        case .move,.rotate,.scale,.cycleTool,.gizmoAxes,.frame,.cameraFront,.cameraRight,.cameraTop,.projection,.xray: "Viewport"
        case .resetPosition,.resetRotation,.resetScale,.duplicate,.newFolder,.deleteSelection,.undo,.redo: "Editing"
        case .previousLayer,.nextLayer,.previousIssue,.nextIssue,.toggleIssueMarks: "Layers"
        default: "Files"
        }
    }
    public var defaultBinding: ShortcutBinding {
        switch self {
        case .move: .init("g"); case .rotate: .init("r"); case .scale: .init("s"); case .cycleTool: .init("tab"); case .gizmoAxes: .init(",") // As Blender's orientation key; neutral, since it flips both ways.
        case .frame: .init("."); case .cameraFront: .init("1"); case .cameraRight: .init("3"); case .cameraTop: .init("7"); case .projection: .init("5")
        case .xray: .init("z",4)
        // Option plus the tool's own key, as Blender's Alt+G/R/S clear location, rotation and scale.
        case .resetPosition: .init("g",4); case .resetRotation: .init("r",4); case .resetScale: .init("s",4)
        case .duplicate: .init("d",1); case .newFolder: .init("g",1); case .deleteSelection: .init("delete"); case .previousLayer: .init("down"); case .nextLayer: .init("up")
        case .previousIssue: .init("down",8); case .nextIssue: .init("up",8); case .toggleIssueMarks: .init("h")
        case .newProject: .init("n",1); case .importModel: .init("i",1); case .openProject: .init("o",1); case .saveProject: .init("s",1); case .saveAs: .init("s",9)
        case .exportPrint: .init("e",1); case .openPrint: .init("o",9); case .undo: .init("z",1); case .redo: .init("z",9)
        }
    }
}
public struct ShortcutPreferences: Codable, Sendable {
    public var overrides: [String:ShortcutBinding] = [:]
    public var disabled: Set<String> = []
    public init() {}
    public func binding(_ action: ShortcutAction) -> ShortcutBinding? { disabled.contains(action.rawValue) ? nil : overrides[action.rawValue] ?? action.defaultBinding }
    public func problem(for action: ShortcutAction,binding: ShortcutBinding) -> String? {
        let specials = ["tab","left","right","up","down","delete","forwarddelete","space"]
        let ordinary = binding.key.count == 1 && binding.key.unicodeScalars.allSatisfy { $0.value >= 33 && $0.value <= 126 }
        guard ordinary || specials.contains(binding.key), binding.modifiers >= 0,binding.modifiers < 16 else { return "Choose a letter, number, punctuation, arrow, Tab, Space or Delete." }
        if binding.modifiers&1 != 0 && ["q","w","h","m",",","tab","a","c","v","x"].contains(binding.key) { return "That shortcut is reserved for macOS window and app commands." }
        if binding.modifiers&7 == 0 && ["x","y","z"].contains(binding.key) { return "X/Y/Z and Shift+X/Y/Z are reserved for transform constraints." }
        if [.move,.rotate,.scale,.cycleTool].contains(action), binding.modifiers&7 == 0,
           !(action == .cycleTool && binding.key == "tab"),!(ordinary && binding.key.allSatisfy({ $0.isLetter })) { return "Transform shortcuts need a letter (or Tab for cycling) to preserve numeric entry." }
        if action.group == "Files" || [.duplicate,.undo,.redo].contains(action) {
            if binding.modifiers&1 == 0 { return "Use Command for this action so normal text editing keeps working." }
        }
        if binding.modifiers == 0 && ["delete","forwarddelete"].contains(binding.key) && action != .deleteSelection { return "Delete is reserved for object deletion and text editing." }
        for other in ShortcutAction.allCases where other != action {
            guard let assigned = self.binding(other) else { continue }
            if assigned == binding { return "Already used by \(other.title)." }
            if other == .cycleTool && assigned.key == binding.key && assigned.modifiers^8 == binding.modifiers {
                return "Shift plus the cycle shortcut is reserved for cycling backward."
            }
            if action == .cycleTool && assigned.key == binding.key && binding.modifiers^8 == assigned.modifiers {
                return "The reverse cycle shortcut conflicts with \(other.title)."
            }
        }
        return nil
    }
}

import Foundation

public enum NavigationAction: Sendable { case orbit, pan, zoom }
public enum NavigationButton: Sendable { case left, right, middle }

/// How the 3D view is driven with a mouse, matching the apps people arrive from. Modifiers use the same
/// numbers as keyboard shortcuts: Command=1, Control=2, Option=4, Shift=8. Command counts as Control.
public enum NavigationPreset: String, CaseIterable, Identifiable, Sendable {
    case blender, plasticity, fusion, solidworks, rhino, alias, max, maya, cinema4D, zbrush

    public static let `default` = NavigationPreset.blender
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .blender: "Blender"; case .plasticity: "Plasticity"; case .fusion: "Fusion"; case .rhino: "Rhino"; case .alias: "Alias"
        case .cinema4D: "Cinema 4D"; case .maya: "Maya"; case .max: "3ds Max"; case .solidworks: "SolidWorks"; case .zbrush: "ZBrush"
        }
    }

    public var summary: String {
        switch self {
        case .blender: "Middle mouse to orbit, Shift-middle to pan."
        case .plasticity: "Middle mouse to orbit, right to pan."
        case .fusion: "Shift-middle mouse to orbit, middle to pan."
        case .rhino: "Right mouse to orbit, Shift-right to pan."
        case .alias: "Shift-Option with left mouse to orbit, middle to pan, right to zoom."
        case .cinema4D, .maya: "Option with left mouse to orbit, middle to pan, right to zoom."
        case .max: "Option-middle mouse to orbit, middle to pan."
        case .solidworks: "Middle mouse to orbit, Control-middle to pan, Shift-middle to zoom."
        case .zbrush: "Right mouse to orbit, Option-right to pan, Control-right to zoom."
        }
    }

    private static let control = 2, option = 4, shift = 8

    private func action(for button: NavigationButton, _ modifiers: Int) -> NavigationAction? {
        let (control, option, shift) = (Self.control, Self.option, Self.shift)
        switch (self, button, modifiers) {
        case (.blender, .middle, 0): return .orbit
        case (.blender, .middle, shift): return .pan
        case (.blender, .middle, control): return .zoom
        case (.plasticity, .middle, 0): return .orbit
        case (.plasticity, .right, 0): return .pan
        case (.fusion, .middle, shift): return .orbit
        case (.fusion, .middle, 0): return .pan
        case (.rhino, .right, 0): return .orbit
        case (.rhino, .right, shift): return .pan
        case (.rhino, .right, control): return .zoom
        case (.alias, .left, shift | option): return .orbit
        case (.alias, .middle, shift | option): return .pan
        case (.alias, .right, shift | option): return .zoom
        case (.cinema4D, .left, option), (.maya, .left, option): return .orbit
        case (.cinema4D, .middle, option), (.maya, .middle, option): return .pan
        case (.cinema4D, .right, option), (.maya, .right, option): return .zoom
        case (.max, .middle, option): return .orbit
        case (.max, .middle, 0): return .pan
        case (.max, .middle, control | option): return .zoom
        case (.solidworks, .middle, 0): return .orbit
        case (.solidworks, .middle, control): return .pan
        case (.solidworks, .middle, shift): return .zoom
        // ZBrush also orbits with a left drag off the model; here a left drag selects, so that one is left out.
        case (.zbrush, .right, 0): return .orbit
        case (.zbrush, .right, option): return .pan
        case (.zbrush, .right, control): return .zoom
        default: return nil
        }
    }

    /// What this button and these held modifiers do. Nil when they don't navigate.
    public func action(button: NavigationButton, modifiers: Int) -> NavigationAction? {
        action(for: button, modifiers & 1 != 0 ? (modifiers & ~1) | Self.control : modifiers)
    }
}

extension NavigationPreset {
    /// The Focus key that app's users expect: F in Maya, 3ds Max and ZBrush, period everywhere else.
    public var focusKey: ShortcutBinding { [.maya, .max, .zbrush].contains(self) ? ShortcutBinding("f") : ShortcutBinding(".") }
}

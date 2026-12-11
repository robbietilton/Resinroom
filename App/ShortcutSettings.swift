import SwiftUI
import AppKit
import ResinroomCore

@MainActor
final class ShortcutSettings: ObservableObject {
    static let shared = ShortcutSettings()
    @Published private(set) var preferences: ShortcutPreferences
    /// True whenever any text field's field editor has focus, including right after click/Tab before a character is typed.
    @Published private(set) var editingText = false
    private let storageKey = "keyboardShortcuts.v1"
    private let defaults: UserDefaults
    private var focusObservers: [NSObjectProtocol] = []
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.data(forKey:"keyboardShortcuts.v1").flatMap { try? JSONDecoder().decode(ShortcutPreferences.self,from:$0) }
        if let saved,ShortcutAction.allCases.allSatisfy({ action in saved.binding(action).map { saved.problem(for:action,binding:$0) == nil } ?? true }) {
            preferences = saved
        } else { preferences = .init() }
        let center = NotificationCenter.default
        let sync: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in self?.syncEditingText() }
        }
        focusObservers = [
            center.addObserver(forName: NSTextView.didChangeSelectionNotification, object: nil, queue: .main, using: sync),
            center.addObserver(forName: NSControl.textDidBeginEditingNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.setEditingText(true) }
            },
            center.addObserver(forName: NSControl.textDidEndEditingNotification, object: nil, queue: .main, using: sync),
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.setEditingText(false) }
            },
        ]
    }
    func setEditingText(_ editing: Bool) {
        if editingText != editing { editingText = editing }
    }
    func syncEditingText() {
        setEditingText(NSApp?.keyWindow?.firstResponder is NSTextView)
    }
    func binding(_ action: ShortcutAction) -> ShortcutBinding? { preferences.binding(action) }
    func title(_ action: ShortcutAction) -> String { binding(action)?.display ?? "Unassigned" }
    func assign(_ action: ShortcutAction,_ binding: ShortcutBinding?) -> String? {
        if let binding,let problem = preferences.problem(for:action,binding:binding) { return problem }
        if let binding { preferences.overrides[action.rawValue] = binding; preferences.disabled.remove(action.rawValue) }
        else { preferences.overrides.removeValue(forKey:action.rawValue); preferences.disabled.insert(action.rawValue) }
        save(); return nil
    }
    func reset() { preferences = .init(); save() }
    /// Picking mouse controls sets Focus to that app's key (`NavigationPreset.focusKey`). Left alone if the key is
    /// taken by another action.
    func useFocusKey(_ key: ShortcutBinding) {
        guard preferences.problem(for: .frame, binding: key) == nil else { return }
        if key == ShortcutAction.frame.defaultBinding { preferences.overrides.removeValue(forKey: ShortcutAction.frame.rawValue) }
        else { preferences.overrides[ShortcutAction.frame.rawValue] = key }
        preferences.disabled.remove(ShortcutAction.frame.rawValue)
        save()
    }
    private func save() { defaults.set(try? JSONEncoder().encode(preferences),forKey:storageKey) }
    static func captured(_ event: NSEvent) -> ShortcutBinding? {
        let keys: [UInt16:String] = [48:"tab",123:"left",124:"right",125:"down",126:"up",51:"delete",117:"forwarddelete",49:"space"]
        guard event.keyCode != 53,event.keyCode != 36,event.keyCode != 76 else { return nil }
        // Option-Z produces Ω on a US layout; bind the base key, not its alternate glyph.
        // Preserve the existing Shift/punctuation behavior for other shortcuts.
        let characters = event.modifierFlags.contains(.option)
            ? event.characters(byApplyingModifiers:event.modifierFlags.subtracting(.option))
            : event.charactersIgnoringModifiers
        guard let key = keys[event.keyCode] ?? characters?.lowercased(),!key.isEmpty else { return nil }
        let flags = event.modifierFlags
        return ShortcutBinding(key,(flags.contains(.command) ? 1 : 0)|(flags.contains(.control) ? 2 : 0)|(flags.contains(.option) ? 4 : 0)|(flags.contains(.shift) ? 8 : 0))
    }
    func matches(_ action: ShortcutAction,_ event: NSEvent) -> Bool {
        guard let binding = binding(action),let pressed = Self.captured(event) else { return false }
        if action == .deleteSelection,binding == ShortcutBinding("delete"),pressed == ShortcutBinding("forwarddelete") { return true }
        return pressed == binding
    }
    func reverseCycle(_ event: NSEvent) -> Bool {
        guard var binding = binding(.cycleTool),let pressed = Self.captured(event) else { return false }
        binding.modifiers ^= 8; return pressed == binding
    }
}
extension ShortcutBinding {
    var equivalent: KeyboardShortcut {
        let key: KeyEquivalent
        switch self.key {
        case "tab": key = .tab; case "left": key = .leftArrow; case "right": key = .rightArrow
        case "up": key = .upArrow; case "down": key = .downArrow; case "delete": key = .delete; case "forwarddelete": key = .deleteForward
        case "space": key = .space; default: key = KeyEquivalent(self.key.first ?? " ")
        }
        var flags: EventModifiers = []
        if modifiers&1 != 0 { flags.insert(.command) }; if modifiers&2 != 0 { flags.insert(.control) }
        if modifiers&4 != 0 { flags.insert(.option) }; if modifiers&8 != 0 { flags.insert(.shift) }
        return KeyboardShortcut(key,modifiers:flags)
    }
}
private struct ConfiguredShortcut: ViewModifier {
    @ObservedObject var settings = ShortcutSettings.shared
    let action: ShortcutAction
    func body(content: Content) -> some View {
        let binding = settings.binding(action)
        let editing = settings.editingText || NSApp.keyWindow?.firstResponder is NSTextView
        // Plain keys belong to the field editor while typing, including decimal points,
        // camera digits and custom letter/arrow bindings. Command menu actions remain.
        let shortcut = editing && (binding?.modifiers ?? 0)&1 == 0 ? nil : binding?.equivalent
        return content.keyboardShortcut(shortcut)
    }
}
extension View {
    func configuredShortcut(_ action: ShortcutAction) -> some View { modifier(ConfiguredShortcut(action:action)) }
}
extension NSEvent.ModifierFlags {
    init(_ binding: ShortcutBinding) {
        self = []
        if binding.modifiers&1 != 0 { insert(.command) }; if binding.modifiers&2 != 0 { insert(.control) }
        if binding.modifiers&4 != 0 { insert(.option) }; if binding.modifiers&8 != 0 { insert(.shift) }
    }
}
extension ShortcutAction {
    /// The Edit menu's name for a reset, also shown in the transform boxes' right-click menu.
    var menuTitle: String {
        switch self {
        case .resetPosition: "Reset Position"; case .resetRotation: "Reset Rotation"; case .resetScale: "Reset Scale"
        default: title
        }
    }
}

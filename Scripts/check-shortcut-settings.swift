// Test actual capture and persistence with inert events and an isolated defaults suite.
import Foundation
let core = try String(contentsOfFile:"Sources/ResinroomCore/KeyboardShortcuts.swift",encoding:.utf8)
let source = try String(contentsOfFile:"App/ShortcutSettings.swift",encoding:.utf8).replacingOccurrences(of:"import ResinroomCore",with:"")
let checks = #"""
MainActor.assumeIsolated {
    let suite = "Resinroom-shortcut-test-\(UUID())"
    let defaults = UserDefaults(suiteName:suite)!
    defer { defaults.removePersistentDomain(forName:suite) }
    let settings = ShortcutSettings(defaults:defaults)
    func event(_ code:UInt16,_ key:String,_ flags:NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:0,context:nil,characters:key,charactersIgnoringModifiers:key,isARepeat:false,keyCode:code)!
    }
    precondition(settings.matches(.move,event(5,"g")))
    precondition(settings.assign(.move,.init("t",4)) == nil)
    precondition(!settings.matches(.move,event(5,"g")))
    precondition(settings.matches(.move,event(17,"t",.option)))
    precondition(settings.assign(.move,.init("r")) != nil)
    precondition(settings.binding(.move) == .init("t",4),"Rejected binding must preserve previous setting")
    precondition(settings.reverseCycle(event(48,"\t",.shift)))
    settings.useFocusKey(.init("f"))
    precondition(settings.binding(.frame) == .init("f"))
    settings.useFocusKey(.init("."))
    precondition(settings.binding(.frame) == .init("."))
    precondition(settings.assign(.xray,.init("f")) == nil)
    settings.useFocusKey(.init("f"))
    precondition(settings.binding(.frame) == .init("."),"A key taken by another action is left alone")
    precondition(settings.matches(.deleteSelection,event(117,"\u{7f}")))
    precondition(ShortcutSettings.captured(event(36,"\r")) == nil)
    precondition(ShortcutSettings.captured(event(53,"\u{1b}")) == nil)
    precondition(settings.assign(.rotate,nil) == nil)
    let reopened = ShortcutSettings(defaults:defaults)
    precondition(reopened.binding(.move) == .init("t",4) && reopened.binding(.rotate) == nil)
    reopened.reset()
    precondition(ShortcutSettings(defaults:defaults).binding(.move) == .init("g"))
}
print("PASS: native key capture, remapped matching, conflict safety, delete alias, reverse cycling, save/reload and reset (isolated defaults).")
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-settings-check-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at:file) }
try (core+"\n"+source+checks).write(to:file,atomically:true,encoding:.utf8)
let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/swift"); process.arguments = [file.path]
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)

// Exercise actual workspace visibility transactions with inert history/UI adapters.
import Foundation
let source = try String(contentsOfFile:"App/Workspace.swift",encoding:.utf8)
let start = source.range(of:"    private var visibilityStart:")!.lowerBound
let end = source.range(of:"    private func mergeVisible",range:start..<source.endIndex)!.lowerBound
let stroke = try String(contentsOfFile:"Sources/ResinroomCore/VisibilityStroke.swift",encoding:.utf8)
let adapters = #"""
struct Object { var id = UUID(); var isVisible:Bool; var ownVisible:Bool { get { isVisible } set { isVisible = newValue } }; var hiddenByFolder = false }
struct HistoryState { var objects:[Object] }
class Work { func cancel() {} }
class Harness {
    var objects = [Object(isVisible:true),Object(isVisible:false),Object(isVisible:true)]
    var selection:Set<UUID> = []
    var busyMessage:String?,interactionStart:Int?
    var supportWork:Work?,supportGeneration = UUID(),supportPlan:Int?,supportMesh:Int?,supportMessage:String?
    var undoStates:[HistoryState] = [],redoStates:[HistoryState] = [],isDirty = false
    func record(_ state: HistoryState) { undoStates.append(state) }
    var historyState:HistoryState { HistoryState(objects:objects) }
    func refreshUndo() {}
"""#
let checks = #"""
}
let h = Harness(),original = h.objects
h.selection = Set(original.map(\.id))
precondition(h.beginVisibilityPaint(original[0].id))
h.paintVisibility(original[1].id); h.paintVisibility(original[2].id); h.paintVisibility(original[0].id)
precondition(h.undoStates.isEmpty && h.objects.allSatisfy { !$0.isVisible })
h.endVisibilityPaint(); h.endVisibilityPaint()
precondition(h.undoStates.count == 1 && h.isDirty,"One drag must produce exactly one undo step")
precondition(h.undoStates[0].objects.map(\.isVisible) == [true,false,true])
precondition(!h.selection.contains(original[0].id) && !h.selection.contains(original[2].id))
precondition(h.beginVisibilityPaint(original[0].id))
h.endVisibilityPaint()
precondition(h.objects[0].isVisible && h.undoStates.count == 2,"Single click still toggles")
h.paintVisibility(original[2].id)
precondition(!h.objects[2].isVisible,"Mouse-up must end painting")
h.busyMessage = "Working"
precondition(!h.beginVisibilityPaint(original[0].id))
print("PASS: actual visibility transaction methods, fixed drag state, one undo per gesture, single click, selection cleanup and busy guard (inert adapters).")
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-visibility-paint-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at:file) }
try (stroke+adapters+"\n"+String(source[start..<end])+"\n"+checks).write(to:file,atomically:true,encoding:.utf8)
let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/swift"); process.arguments = [file.path]
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)

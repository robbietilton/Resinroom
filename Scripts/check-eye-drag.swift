// Drive the actual drag session with inert event/window/row adapters; no OS input or windows.
import Foundation
let view = try String(contentsOfFile:"App/WorkspaceView.swift",encoding:.utf8)
let session = String(view[view.range(of:"@MainActor\nprivate final class VisibilityEyeDrag")!.lowerBound...])
let workspace = try String(contentsOfFile:"App/Workspace.swift",encoding:.utf8)
let start = workspace.range(of:"    private var visibilityStart:")!.lowerBound
let end = workspace.range(of:"    private func mergeVisible",range:start..<workspace.endIndex)!.lowerBound
let stroke = try String(contentsOfFile:"Sources/ResinroomCore/VisibilityStroke.swift",encoding:.utf8)
let adapters = #"""
struct Object { var id = UUID(); var isVisible:Bool; var ownVisible:Bool { get { isVisible } set { isVisible = newValue } }; var hiddenByFolder = false }
struct HistoryState { var objects:[Object] }
class Work { func cancel() {} }
class Workspace {
    var objects = [Object(isVisible:true),Object(isVisible:false),Object(isVisible:true)]
    var selection:Set<UUID> = []
    var busyMessage:String?,interactionStart:Int?
    var supportWork:Work?,supportGeneration = UUID(),supportPlan:Int?,supportMesh:Int?,supportMessage:String?
    var undoStates:[HistoryState] = [],redoStates:[HistoryState] = [],isDirty = false
    func record(_ state: HistoryState) { undoStates.append(state) }
    var historyState:HistoryState { HistoryState(objects:objects) }
    func refreshUndo() {}
"""#
let eventAdapters = #"""
}
class NSWindow: NSObject {
    static let didResignKeyNotification = Notification.Name("fake.window.resign")
    static let willCloseNotification = Notification.Name("fake.window.close")
}
enum NSApplication { static let willResignActiveNotification = Notification.Name("fake.app.resign") }
class NSEvent {
    enum EventType { case leftMouseDragged,leftMouseUp }
    let type:EventType,window:NSWindow?,locationInWindow:NSPoint
    init(_ type:EventType,_ window:NSWindow?,_ point:NSPoint) { self.type = type; self.window = window; locationInWindow = point }
    static var handler:((NSEvent)->NSEvent?)?
    static func addLocalMonitorForEvents(matching:Set<EventType>,handler:@escaping (NSEvent)->NSEvent?) -> Any? { self.handler = handler; return 1 }
    static func removeMonitor(_ monitor:Any) { handler = nil }
}
class VisibilityEyeControl {
    static var registered:[VisibilityEyeControl] = []
    let workspace:Workspace,window:NSWindow,objectID:UUID?
    // Like macOS: views don't clip to their bounds, so visibleRect is the whole visible list around the eye.
    let bounds = NSRect(x:0,y:0,width:22,height:24),visibleRect:NSRect,origin:NSPoint
    let isEnabled = true,isHiddenOrHasHiddenAncestor = false
    init(_ workspace:Workspace,_ window:NSWindow,_ index:Int) {
        self.workspace = workspace; self.window = window; objectID = workspace.objects[index].id
        origin = NSPoint(x:0,y:CGFloat(index*30))
        visibleRect = NSRect(x:-origin.x,y:-origin.y,width:276,height:756)
    }
    func autoscroll(with event:NSEvent) -> Bool { false }
    func convert(_ rect:NSRect,to:Int?) -> NSRect { rect.offsetBy(dx:origin.x,dy:origin.y) }
}
"""#
let checks = #"""
MainActor.assumeIsolated {
    let workspace = Workspace(),window = NSWindow()
    VisibilityEyeControl.registered = (0..<3).map { VisibilityEyeControl(workspace,window,$0) }
    VisibilityEyeDrag.begin(workspace:workspace,id:workspace.objects[0].id,window:window,point:NSPoint(x:10,y:10))
    // Simulate SwiftUI replacing the initiating row after visibility/selection changed.
    VisibilityEyeControl.registered[0] = VisibilityEyeControl(workspace,window,0)
    let drag = NSEvent(.leftMouseDragged,window,NSPoint(x:10,y:85))
    precondition(NSEvent.handler?(drag) == nil)
    precondition(workspace.objects.allSatisfy { !$0.isVisible },"Fast drag must continue after original row replacement")
    _ = NSEvent.handler?(NSEvent(.leftMouseDragged,window,NSPoint(x:10,y:10)))
    precondition(workspace.objects.allSatisfy { !$0.isVisible },"Crossing back must not retoggle")
    _ = NSEvent.handler?(NSEvent(.leftMouseUp,window,NSPoint(x:10,y:10)))
    precondition(workspace.undoStates.count == 1 && NSEvent.handler == nil)
    VisibilityEyeDrag.begin(workspace:workspace,id:workspace.objects[0].id,window:window,point:NSPoint(x:10,y:10))
    _ = NSEvent.handler?(NSEvent(.leftMouseUp,window,NSPoint(x:10,y:10)))
    precondition(workspace.objects[0].isVisible && workspace.undoStates.count == 2,"Single click must still work")
    precondition(!workspace.objects[1].isVisible && !workspace.objects[2].isVisible,"A click toggles only its own eye")
    VisibilityEyeDrag.begin(workspace:workspace,id:workspace.objects[1].id,window:window,point:NSPoint(x:10,y:40))
    NotificationCenter.default.post(name:NSWindow.didResignKeyNotification,object:window)
    precondition(workspace.undoStates.count == 3 && NSEvent.handler == nil,"Focus loss must finish capture")
}
print("PASS: actual eye drag session survives row replacement, paints skipped rows, ignores revisits, toggles clicks, records one undo and cleans up on release/focus loss (inert adapters).")
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-eye-drag-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at:file) }
try ("import CoreGraphics\n"+stroke+adapters+"\n"+String(workspace[start..<end])+eventAdapters+"\n"+session+checks).write(to:file,atomically:true,encoding:.utf8)
let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/swift"); process.arguments = [file.path]
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)

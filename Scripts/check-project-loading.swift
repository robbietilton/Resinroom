// Exercise the actual Workspace open/install methods with inert sheet/window adapters.
// No app activation, modal loop, UI automation or OS file-open events.
import Foundation
let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
let source = try String(contentsOf:root.appendingPathComponent("App/Workspace.swift"),encoding:.utf8)
let start = source.range(of:"    private func confirmDiscardForOpening()")!.lowerBound
let end = source.range(of:"\n}\n\nenum TransformTool",range:start..<source.endIndex)!.lowerBound
let methods = String(source[start..<end])
let adapters = #"""
import Foundation
import ResinroomCore
@MainActor final class Window { func makeFirstResponder(_ value:Int?) {} }
@MainActor final class Application { var mainWindow:Window? = Window(); var keyWindow:Window? { mainWindow } }
@MainActor let NSApp = Application()
enum Response { case alertFirstButtonReturn,alertSecondButtonReturn }
@MainActor final class NSAlert {
    static var pending: ((Response)->Void)?
    static var count = 0
    var messageText = "", informativeText = ""
    func addButton(withTitle:String) {}
    func beginSheetModal(for window:Window,completionHandler:@escaping (Response)->Void) {
        precondition(Self.pending == nil,"Only one discard sheet per open operation")
        Self.pending = completionHandler; Self.count += 1
    }
    static func respond(_ response:Response) { let callback = pending; pending = nil; callback?(response) }
}
/// The save-changes sheet, answered through the same inert prompt: first button Cancel, second Don't Save.
@MainActor enum SaveChangesDialog {
    enum Choice { case save, discard, cancel }
    static func begin(name:String,on window:Window) async -> Choice {
        await withCheckedContinuation { continuation in
            NSAlert().beginSheetModal(for:window) { continuation.resume(returning:$0 == .alertSecondButtonReturn ? .discard : .cancel) }
        }
    }
}
struct CameraCommand { enum Action { case home }; let action:Action }
@MainActor final class Workspace {
    var objects:[SceneObject] = [] { didSet { scheduleSupportPlan(); scheduleInspections() } }
    var material:MaterialProfile? { didSet { scheduleSupportPlan() } }
    var selection:Set<UUID> = []
    var folders:[ObjectFolder] = [],listOrder:[UUID] = []
    func noteRecent(_ url: URL) {}
    var busyMessage:String?,pendingImport:URL?,errorMessage:String?,transformPanel:Int? = 1
    var importUnitDialogActive = false,importQueue:[URL] = [],interactionStart:Int?
    var isDirty = true,projectURL:URL?,showExternalPrint = true
    var generation = UUID(),openingProjectURL:URL?,documentRevision = UUID()
    var job:Task<Void,Never>?,supportTask:Task<Void,Never>?,inspectionTask:Task<Void,Never>?
    var supportWork:DispatchWorkItem?,supportGeneration = UUID(),installingProject = false
    var supportCache = SupportPreviewCache(),supportMeshes:[SupportPreviewCache.MeshInstance] = [],supportMessage:String?
    var inspections:[UUID:Int] = [:],inspectionMessages:[UUID:String] = [:],inspectedIDs:Set<UUID> = []
    var undoStates = [1],redoStates = [1],canUndo = true,canRedo = true
    var cameraCommand = CameraCommand(action:.home)
    var supportStarts = 0,inspectionStarts = 0
    func refreshUndo() { canUndo = !undoStates.isEmpty; canRedo = !redoStates.isEmpty }
    func scheduleSupportPlan() { guard !installingProject else { return }; supportStarts += 1 }
    func scheduleInspections() { guard !installingProject else { return }; inspectionStarts += 1 }
    var documentName = "Untitled"
    func saveAndWait() async -> Bool { false }
    func cancel() { generation = UUID(); job?.cancel(); job = nil; busyMessage = nil; openingProjectURL = nil }
"""#
let checks = #"""
}
@main struct Check {
    @MainActor static func waitFor(_ predicate:()->Bool) async throws {
        let deadline = Date().addingTimeInterval(3)
        while !predicate(),Date() < deadline { try await Task.sleep(nanoseconds:1_000_000) }
        precondition(predicate(),"Project opening did not complete promptly")
    }
    @MainActor static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-project-loading-\(UUID())",isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:directory) }
        var hidden = SceneObject(name:"Hidden",mesh:.calibrationBlock()); hidden.isVisible = false
        var visible = SceneObject(name:"Visible",mesh:.calibrationBlock())
        var settings = SLASupports.Settings(); settings.spacing = 4.2
        visible.supports = ObjectSupports(enabled:false,settings:settings)
        let project = Project(objects:[hidden,visible])
        let url = directory.appendingPathComponent("test.resin"); try project.data().write(to:url)
        let workspace = Workspace(),old = SceneObject(name:"Unsaved",mesh:.calibrationBlock())
        workspace.objects = [old]; workspace.supportStarts = 0; workspace.inspectionStarts = 0
        let identity = workspace.documentRevision
        workspace.openProject(url:url)
        precondition(workspace.busyMessage != nil,"Opening is reserved before the discard prompt")
        await Task.yield()
        try await waitFor { NSAlert.pending != nil }
        precondition(workspace.objects[0].id == old.id,"Do not replace the current project before consent")
        workspace.openProject(url:url)
        precondition(workspace.errorMessage == nil && NSAlert.count == 1,"Repeated external delivery must not open another sheet")
        NSAlert.respond(.alertFirstButtonReturn)
        try await waitFor { workspace.busyMessage == nil }
        precondition(workspace.objects[0].id == old.id && workspace.isDirty && workspace.documentRevision == identity,"Cancel preserves the current document")
        precondition(workspace.supportStarts == 0 && workspace.inspectionStarts == 0)
        workspace.openProject(url:url)
        try await waitFor { NSAlert.pending != nil }
        NSAlert.respond(.alertSecondButtonReturn)
        try await waitFor { workspace.busyMessage == nil }
        precondition(workspace.errorMessage == nil && workspace.openingProjectURL == nil)
        precondition(workspace.objects.map(\.id) == project.objects.map(\.id))
        precondition(!workspace.isDirty && workspace.projectURL == url)
        precondition(workspace.objects.map(\.supports) == project.objects.map(\.supports))
        precondition(workspace.selection == [visible.id])
        precondition(workspace.documentRevision != identity && !workspace.canUndo && !workspace.canRedo)
        precondition(workspace.supportStarts == 1 && workspace.inspectionStarts == 1,"Start derived work once after all settings are installed")
        // Clean project opens do not ask for discard.
        let prompts = NSAlert.count
        workspace.openProject(url:url)
        try await waitFor { workspace.busyMessage == nil }
        precondition(NSAlert.count == prompts)
        // Invalid files leave the loaded document usable.
        let invalid = directory.appendingPathComponent("invalid.resin"); try Data("broken".utf8).write(to:invalid)
        let loadedIdentity = workspace.documentRevision
        workspace.openProject(url:invalid)
        try await waitFor { workspace.busyMessage == nil }
        precondition(workspace.errorMessage != nil && workspace.openingProjectURL == nil)
        precondition(workspace.documentRevision == loadedIdentity && workspace.objects.map(\.id) == project.objects.map(\.id))
        // A cancelled stale continuation cannot overwrite a newer operation.
        workspace.errorMessage = nil; workspace.isDirty = true
        workspace.openProject(url:url)
        try await waitFor { NSAlert.pending != nil }
        workspace.cancel(); workspace.busyMessage = "New operation"
        NSAlert.respond(.alertSecondButtonReturn)
        try await Task.sleep(nanoseconds:20_000_000)
        precondition(workspace.busyMessage == "New operation" && workspace.documentRevision == loadedIdentity)
        print("PASS: async discard/cancel, duplicate delivery, coherent project install, clean open, invalid-file recovery and stale cancellation (actual Workspace methods; inert UI).")
    }
}
"""#
let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-loading-check-\(UUID())",isDirectory:true)
try FileManager.default.createDirectory(at:temporary,withIntermediateDirectories:true)
defer { try? FileManager.default.removeItem(at:temporary) }
let file = temporary.appendingPathComponent("check.swift"),binary = temporary.appendingPathComponent("check")
try (adapters+"\n"+methods+"\n"+checks).write(to:file,atomically:true,encoding:.utf8)
let buildRoot = ProcessInfo.processInfo.environment["RESINROOM_BUILD_ROOT"] ?? FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-build").path
let products = buildRoot+"/Build/Products/Release"
let compiler = Process(); compiler.executableURL = URL(fileURLWithPath:"/usr/bin/xcrun")
compiler.arguments = ["swiftc","-O","-parse-as-library","-I",products,products+"/ResinroomCore.o",file.path,"-o",binary.path]
try compiler.run(); compiler.waitUntilExit(); guard compiler.terminationStatus == 0 else { exit(compiler.terminationStatus) }
let check = Process(); check.executableURL = binary
try check.run(); check.waitUntilExit(); exit(check.terminationStatus)

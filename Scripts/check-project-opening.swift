// Run actual AppDelegate intake methods with inert adapters, no app activation or OS file events.
import Foundation
let plist = try PropertyListSerialization.propertyList(from:Data(contentsOf:URL(fileURLWithPath:"App/Info.plist")),format:nil) as! [String:Any]
let exported = (plist["UTExportedTypeDeclarations"] as! [[String:Any]])[0]
let identifier = exported["UTTypeIdentifier"] as! String
let tags = exported["UTTypeTagSpecification"] as! [String:Any]
precondition(tags["public.filename-extension"] as? [String] == ["resin","resinroom"])
let icons = exported["UTTypeIcons"] as! [String:String]
precondition(icons["UTTypeIconBadgeName"] == "AppIcon" && icons["UTTypeIconText"] == "RESIN")
let documents = plist["CFBundleDocumentTypes"] as! [[String:Any]]
precondition(documents.contains { ($0["LSItemContentTypes"] as? [String])?.contains(identifier) == true && $0["CFBundleTypeRole"] as? String == "Editor" && $0["LSHandlerRank"] as? String == "Owner" })
let app = try String(contentsOfFile:"App/ResinroomApp.swift",encoding:.utf8)
let start = app.range(of:"    weak var workspace: Workspace?")!.lowerBound
let end = app.range(of:"    /// Posted by `Scripts/quit.swift",range:start..<app.endIndex)!.lowerBound
let methods = String(app[start..<end]).replacingOccurrences(of:"        NSApp.activate(ignoringOtherApps: true)",with:"")
let source = #"""
import Foundation
class Workspace { var received:[[URL]] = []; func openFiles(_ urls:[URL]) { received.append(urls) } }
class NSApplication { enum Reply { case success }; func reply(toOpenOrPrint:Reply) {} }
class Delegate {
"""#+methods+#"""
}
let delegate = Delegate(), application = NSApplication()
let project = URL(fileURLWithPath:"/tmp/plate.resin")
delegate.application(application,open:[project])
precondition(delegate.hasPendingOpenRequests,"Pending external open must suppress the startup recovery dialog")
RunLoop.current.run(until:Date().addingTimeInterval(0.05))
let workspace = Workspace(); delegate.workspace = workspace
precondition(workspace.received.isEmpty,"Delivery must wait until the current OS/view callback returns")
RunLoop.current.run(until:Date().addingTimeInterval(0.05))
precondition(workspace.received == [[project]],"Cold-start URL must queue until workspace is ready")
precondition(!delegate.hasPendingOpenRequests)
delegate.workspace = workspace
precondition(workspace.received.count == 1,"Queued project must open once")
delegate.application(application,openFiles:["/tmp/legacy.resinroom"])
RunLoop.current.run(until:Date().addingTimeInterval(0.05))
precondition(workspace.received.last == [URL(fileURLWithPath:"/tmp/legacy.resinroom")])
print("PASS: queued cold-start project URL, single delivery and openFiles routing through unified intake (inert adapters).")
"""#
let file = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-project-open-\(UUID()).swift")
defer { try? FileManager.default.removeItem(at:file) }
try source.write(to:file,atomically:true,encoding:.utf8)
let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/swift"); process.arguments = [file.path]
try process.run(); process.waitUntilExit(); exit(process.terminationStatus)

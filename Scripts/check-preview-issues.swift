// Exercise actual asynchronous slice rendering and warning navigation without opening windows.
import Foundation
let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
let source = try String(contentsOf:root.appendingPathComponent("App/PrintPreview.swift"),encoding:.utf8)
let end = source.range(of:"\nstruct PrintPreviewView:")!.lowerBound
// Focus commit is the only UI operation in showIssue; replace it with an inert adapter.
let preview = String(source[..<end]).replacingOccurrences(of:"NSApp.keyWindow?.makeFirstResponder(nil)",with:"/* inert field-editor adapter */")
let checks = #"""
@main struct Check {
    @MainActor static func main() async throws {
        let p = PrintPreview()
        var base = SceneObject(name:"Base",mesh:.calibrationBlock())
        base.transform = base.transform.scaled(by:SIMD3<Float>(0.05,0.05,0.025),about:.zero)
        var island = base; island.id = UUID(); island.transform.position = [10,0,2]
        p.slicePlate(objects:[base,island],material:nil,settings:nil,revision:UUID())
        for _ in 0..<1500 {
            if !p.isOpening && !p.isChecking && !p.issues.isEmpty && p.image != nil { break }
            try await Task.sleep(nanoseconds:10_000_000)
        }
        guard let issue = p.issues.first(where:{$0.message.contains("unsupported island")}) else { fatalError("Missing expected detached layer") }
        p.showIssues = false
        p.showIssue(issue)
        precondition(p.showIssues && p.layerIndex == issue.layer,"Warning navigation must select exact zero-based layer and enable overlay")
        for _ in 0..<1500 {
            if p.renderedIndex == issue.layer { break }
            try await Task.sleep(nanoseconds:10_000_000)
        }
        precondition(p.renderedIndex == issue.layer && p.currentIssues.contains(where:{$0.contains("unsupported island")}))
        precondition(!p.islandRegions.isEmpty,"Warning must expose visible region locators")
        guard let marked = p.image,let binary = p.binaryImage else { fatalError("Both display modes needed") }
        let region = p.islandRegions[0]
        let index = (region.minY*marked.width+region.minX)*4
        let red = marked.dataProvider!.data! as Data,white = binary.dataProvider!.data! as Data
        precondition(red[index]==255 && red[index+1]==45 && white[index]==white[index+1],"Overlay red pixels and plain mask differ correctly")
        p.layerIndex = 0
        p.showIssue(issue)
        for _ in 0..<1500 {
            if p.renderedIndex == issue.layer { break }
            try await Task.sleep(nanoseconds:10_000_000)
        }
        precondition(p.renderedIndex == issue.layer && !p.islandRegions.isEmpty,"Rapid scrubbing must not install stale slice metadata")
        print("PASS: whole-plate island warning, exact-layer navigation, asynchronous render agreement, visible region locators and marked/plain pixel modes (actual PrintPreview; inert focus adapter).")
    }
}
"""#
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-preview-check-"+UUID().uuidString)
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
defer { try? FileManager.default.removeItem(at:dir) }
let file = dir.appendingPathComponent("check.swift"),binary = dir.appendingPathComponent("check")
try (preview+"\n"+checks).write(to:file,atomically:true,encoding:.utf8)
let products = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-build/Build/Products/Release").path
let compiler = Process();compiler.executableURL = URL(fileURLWithPath:"/usr/bin/xcrun")
compiler.arguments = ["swiftc","-O","-parse-as-library","-I",products,products+"/ResinroomCore.o",file.path,"-o",binary.path]
try compiler.run();compiler.waitUntilExit();guard compiler.terminationStatus == 0 else {exit(compiler.terminationStatus)}
let test = Process();test.executableURL = binary
try test.run();test.waitUntilExit();exit(test.terminationStatus)

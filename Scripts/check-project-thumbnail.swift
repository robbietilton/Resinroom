// Offscreen GPU/file test only. No app activation, UI automation or screen capture.
import Foundation
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let source = try String(contentsOf:root.appendingPathComponent("App/MetalViewport.swift"),encoding:.utf8)
let start = source.range(of:"struct Camera {")!.lowerBound
let end = source.range(of:"\nprivate struct Vertex",range:start..<source.endIndex)!.lowerBound
let camera = String(source[start..<end])
let renderer = try String(contentsOf:root.appendingPathComponent("App/ProjectThumbnailRenderer.swift"),encoding:.utf8)
let reader = try String(contentsOf:root.appendingPathComponent("FinderPreview/SavedPreview.swift"),encoding:.utf8)
let checks = #"""
let directory = URL(fileURLWithPath: "/private/tmp/Resinroom-thumbnail-check",isDirectory:true)
try FileManager.default.createDirectory(at: directory,withIntermediateDirectories:true)
var a = SceneObject(name: "Preview test",mesh: .calibrationBlock())
a.transform.rotation = [25,15,10]; a.dropToPlate()
let start = Date()
let image = try ProjectThumbnailRenderer.render(objects:[a],supports:[],lift:0)!
let with = try Project(objects:[a],thumbnailPNG:image).data()
let without = try Project(objects:[a]).data()
let file = directory.appendingPathComponent("Thumbnail-test.resin")
try with.write(to:file)
let decoded = try SavedPreview.image(at:file)!
precondition(decoded.width == 512 && decoded.height == 512)
precondition(image.count <= ProjectThumbnail.maximumBytes)
let extracted = try ProjectThumbnail.read(from:file)
precondition(extracted == image)
try image.write(to:directory.appendingPathComponent("Thumbnail-test.png"))
var hidden = a; hidden.isVisible = false
let empty = try ProjectThumbnailRenderer.render(objects:[hidden],supports:[],lift:0)!
precondition(image != empty,"Hidden object must not render")
let supportMesh = try Mesh(positions:Mesh.calibrationBlock().positions.map { $0*0.1 },indices:Mesh.calibrationBlock().indices)
let offset = SIMD3<Float>(12,-6,0)
let placed = SupportPreviewCache.MeshInstance(mesh:supportMesh,translation:offset)
let baked = try Mesh(positions:supportMesh.positions.map { $0+offset },indices:supportMesh.indices)
let instanceImage = try ProjectThumbnailRenderer.render(objects:[a],supports:[placed],lift:6)!
let bakedImage = try ProjectThumbnailRenderer.render(objects:[a],supports:[.init(mesh:baked)],lift:6)!
precondition(instanceImage == bakedImage,"Saved preview must apply support placement without rebuilding vertices")
let saved = try Project.read(with)
precondition(saved.objects[0].transform == a.transform)
print("PASS: offscreen flat-shaded 512px bed/model render, hidden-object exclusion, PNG decode and project round trip. PNG \(image.count) bytes; added to project: \(with.count-without.count) bytes; render/check \(String(format: "%.2f",Date().timeIntervalSince(start)))s.")
"""#
let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-thumbnail-\(UUID())",isDirectory:true)
try FileManager.default.createDirectory(at:temporary,withIntermediateDirectories:true)
defer { try? FileManager.default.removeItem(at:temporary) }
let file = temporary.appendingPathComponent("main.swift"), binary = temporary.appendingPathComponent("check")
try (renderer+"\n"+camera+"\n"+reader+"\n"+checks).write(to:file,atomically:true,encoding:.utf8)
let buildRoot = ProcessInfo.processInfo.environment["RESINROOM_BUILD_ROOT"] ?? FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-build").path
let products = buildRoot+"/Build/Products/Release"
let compiler = Process(); compiler.executableURL = URL(fileURLWithPath:"/usr/bin/xcrun")
compiler.arguments = ["swiftc","-O","-I",products,products+"/ResinroomCore.o",file.path,"-o",binary.path]
try compiler.run(); compiler.waitUntilExit(); guard compiler.terminationStatus == 0 else { exit(compiler.terminationStatus) }
// The core reads its printer definitions from its resource bundle, which a bare binary finds beside itself.
try? FileManager.default.copyItem(atPath: products+"/Resinroom_ResinroomCore.bundle", toPath: temporary.appendingPathComponent("Resinroom_ResinroomCore.bundle").path)
let check = Process(); check.executableURL = binary
try check.run(); check.waitUntilExit(); exit(check.terminationStatus)

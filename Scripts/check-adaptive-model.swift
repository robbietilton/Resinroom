// Offline actual-model adaptive check. No windows, input automation or printer access.
import Foundation
guard CommandLine.arguments.count==2 else { fatalError("Usage: swift Scripts/check-adaptive-model.swift /path/to/model.obj") }
let body = #"""
import Foundation
import Darwin
import ResinroomCore
setbuf(stdout,nil)
let mesh=try MeshImporter.load(url:URL(fileURLWithPath:CommandLine.arguments[1]),unit:.millimeters)
var first=SceneObject(name:"Model",mesh:mesh);first.centerOnPlate()
let second=SceneObject(name:"Copy",mesh:mesh,transform:first.transform)
for input in [[first],[first,second]] {
 let started=Date()
 let result=try AutoPreparer.prepare(input,settings:.init(preset:.light),progress:{print($0)})
 let plan=result.supports,s=plan.settings
 precondition(result.objects.map(\.id)==input.map(\.id))
 precondition(s.algorithm == .adaptiveV1 && plan.diagnostics?.unresolvedStarts == 0)
 precondition(plan.pillars.contains {$0.role == .anchor} && plan.pillars.contains {$0.role == .overhang})
 for p in plan.pillars {
  let radius=p.onPart ? (p.shaftRadius ?? s.pillarRadius):s.padRadius
  precondition(abs(p.x)+radius<=Double(BuildPlate.size.x/2)+0.001 && abs(p.y)+radius<=Double(BuildPlate.size.y/2)+0.001)
  precondition(p.top<=Double(BuildPlate.size.z)+0.001 && p.top>(p.contactZ ?? 0))
 }
 for object in result.objects {precondition(BuildPlate.contains(object.worldBounds) && object.transform.scale==1)}
 print("PASS",input.count,"parts; generation seconds",Date().timeIntervalSince(started),"contacts",plan.pillars.count,"support ml",SLASupports.volume(plan))
 print("Coverage gaps",plan.diagnostics?.unresolvedSurfaceRegions as Any,"pruned contacts",plan.diagnostics?.prunedContacts as Any)
 for role in [SLASupports.ContactRole.anchor,.stabilization,.reinforcement,.overhang] {
  let group=plan.pillars.filter {$0.role==role}
  print(role,group.count,"tip diameter range",group.compactMap(\.tipRadius).min().map {$0*2} as Any,group.compactMap(\.tipRadius).max().map {$0*2} as Any)
 }
 let meshStarted=Date(),preview=try plan.mesh()
 precondition(preview != nil)
 print("PASS preview mesh; triangles",preview!.triangleCount,"seconds",Date().timeIntervalSince(meshStarted))
}
"""#
let dir=FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-adaptive-check-"+UUID().uuidString)
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
defer {try? FileManager.default.removeItem(at:dir)}
let file=dir.appendingPathComponent("main.swift"),binary=dir.appendingPathComponent("check")
try body.write(to:file,atomically:true,encoding:.utf8)
let products=FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-build/Build/Products/Release").path
let compiler=Process();compiler.executableURL=URL(fileURLWithPath:"/usr/bin/xcrun")
compiler.arguments=["swiftc","-O","-I",products,products+"/ResinroomCore.o",file.path,"-o",binary.path]
try compiler.run();compiler.waitUntilExit();guard compiler.terminationStatus==0 else {exit(compiler.terminationStatus)}
let test=Process();test.executableURL=binary;test.arguments=[CommandLine.arguments[1]]
try test.run();test.waitUntilExit();exit(test.terminationStatus)

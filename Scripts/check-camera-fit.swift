// Exercise the actual viewport Camera without opening a window or injecting input.
import Foundation
let source = try String(contentsOfFile:"App/MetalViewport.swift",encoding:.utf8)
let camera = String(source[source.range(of:"struct Camera {")!.lowerBound..<source.range(of:"\nprivate struct Vertex")!.lowerBound])
let checks = #"""
import simd
import ResinroomCore
for ortho in [true,false] {
 for aspect: Float in [0.5,1,1.6,2.5] {
  for angles: SIMD2<Float> in [SIMD2(0,0),SIMD2(0.65,0.65),SIMD2(-1.8,1.2)] {
   for size: SIMD3<Float> in [SIMD3(150,74,20),SIMD3(8,8,220),SIMD3(0.1,0.1,0.1)] {
    let center=SIMD3<Float>(230,-20,40)
    let bounds=Bounds(points:[center-size/2,center+size/2])
    var c=Camera();c.orthographic=ortho;c.yaw=angles.x;c.pitch=angles.y
    c.frame(bounds,aspect:aspect)
    precondition(c.yaw==angles.x && c.pitch==angles.y && c.orthographic==ortho)
    let vp=c.matrix(aspect:aspect)
    var extent: Float = 0
    for x in [bounds.minimum.x,bounds.maximum.x] {
     for y in [bounds.minimum.y,bounds.maximum.y] {
      for z in [bounds.minimum.z,bounds.maximum.z] {
       let p=vp*SIMD4(x,y,z,1),ndc=p/p.w
       precondition(p.w>0 && ndc.z>=0 && ndc.z<=1,"Depth clipping")
       extent=max(extent,max(abs(ndc.x),abs(ndc.y)))
      }
     }
    }
    precondition(extent<=0.821,"Selection clipped")
    if size.maxComponent>1 {precondition(extent>0.80,"Selection framed too loosely")}
   }
  }
 }
}
var under=Camera();under.target=[0,0,20];under.distance=330;under.pitch = -0.6
precondition(under.plateOpacity(at:-6.05)==0.25)
under.pitch=0.6
precondition(under.plateOpacity(at:-6.05)==1)
under.target=[0,0,-400]
precondition(under.plateOpacity(at:-6.05)==0.25,"Opacity must use actual camera position relative to the lowered plate")
print("PASS selection framing: landscape/portrait, orthographic/perspective, varied angles/sizes, unchanged orientation")
"""#
let dir=FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-camera-fit-"+UUID().uuidString)
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
defer {try? FileManager.default.removeItem(at:dir)}
let file=dir.appendingPathComponent("main.swift"),binary=dir.appendingPathComponent("check")
try (checks+"\n"+camera).write(to:file,atomically:true,encoding:.utf8)
let products=FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-build/Build/Products/Release").path
let compiler=Process();compiler.executableURL=URL(fileURLWithPath:"/usr/bin/xcrun")
compiler.arguments=["swiftc","-O","-I",products,products+"/ResinroomCore.o",file.path,"-o",binary.path]
try compiler.run();compiler.waitUntilExit();guard compiler.terminationStatus==0 else {exit(compiler.terminationStatus)}
let test=Process();test.executableURL=binary
try test.run();test.waitUntilExit();exit(test.terminationStatus)

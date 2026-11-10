// Offscreen Metal validation only. No app/window automation or screen capture.
import Foundation
let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
let source = try String(contentsOf:root.appendingPathComponent("App/MetalViewport.swift"),encoding:.utf8)
let gpu = String(source[source.range(of:"final class XRayGPU {")!.lowerBound...])
let checks = #"""
var lastPixels:[Float]=[]
let device = MTLCreateSystemDefaultDevice()!
let queue = device.makeCommandQueue()!
let renderer = try XRayGPU(device:device,format:.rgba32Float)
struct Vertex { var position:SIMD3<Float>; var normal=SIMD3<Float>(0,0,1) }
func draw(_ p:[SIMD3<Float>],_ idx:[UInt32],mu:Float=1,shell:Bool=false) -> XRayGPU.Draw {
    let vertices=p.map { Vertex(position:$0) }
    return .init(vertices:device.makeBuffer(bytes:vertices,length:vertices.count*MemoryLayout<Vertex>.stride)!,
                 indices:device.makeBuffer(bytes:idx,length:idx.count*4)!,count:idx.count,
                 model:matrix_identity_float4x4,density:mu,surface:shell ? 1:0,fill:shell ? 0:1)
}
func cube(_ low:SIMD3<Float>,_ high:SIMD3<Float>,mu:Float=1) -> XRayGPU.Draw {
    let p:[SIMD3<Float>] = [[low.x,low.y,low.z],[high.x,low.y,low.z],[high.x,high.y,low.z],[low.x,high.y,low.z],
                          [low.x,low.y,high.z],[high.x,low.y,high.z],[high.x,high.y,high.z],[low.x,high.y,high.z]]
    return draw(p,[0,2,1,0,3,2,4,5,6,4,6,7,0,1,5,0,5,4,3,7,6,3,6,2,0,4,7,0,7,3,1,2,6,1,6,5],mu:mu)
}
func sphere(_ center:SIMD3<Float>,_ radius:Float) -> XRayGPU.Draw {
    var p:[SIMD3<Float>]=[]; var indices:[UInt32]=[]
    let n=64,m=32
    for j in 0...m { for i in 0...n {
        let a=Float(i)*2*Float.pi/Float(n),b=Float(j)*Float.pi/Float(m)
        p.append(center+radius*SIMD3(sin(b)*cos(a),sin(b)*sin(a),cos(b)))
    }}
    for j in 0..<m { for i in 0..<n {
        let a=UInt32(j*(n+1)+i),b=a+UInt32(n+1)
        indices += [a,b,a+1,a+1,b,b+1]
    }}
    return draw(p,indices)
}
func render(_ draws:[XRayGPU.Draw],vp:simd_float4x4=matrix_identity_float4x4,clip:Float?=nil,invert:Bool=false,size:Int=128,opacity:Float=1,ink:Float=1) throws -> ([Float],Double) {
    let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba32Float,width:size,height:size,mipmapped:false)
    d.storageMode = .shared; d.usage = [.renderTarget,.shaderRead]
    let output=device.makeTexture(descriptor:d)!
    let pass=MTLRenderPassDescriptor();pass.colorAttachments[0].texture=output
    let command=queue.makeCommandBuffer()!
    try renderer.encode(command:command,pass:pass,size:CGSize(width:size,height:size),vp:vp,draws:draws,density:1,exposure:0,contrast:1,invert:invert,blur:false,grain:false,clip:clip,opacity:opacity,ink:SIMD3(repeating:ink))
    let t=renderer.opticalDepth!,buffer=device.makeBuffer(length:t.width*t.height*4,options:.storageModeShared)!
    let b=command.makeBlitCommandEncoder()!
    b.copy(from:t,sourceSlice:0,sourceLevel:0,sourceOrigin:.init(x:0,y:0,z:0),sourceSize:.init(width:t.width,height:t.height,depth:1),to:buffer,destinationOffset:0,destinationBytesPerRow:t.width*4,destinationBytesPerImage:t.width*t.height*4)
    b.endEncoding();command.commit();command.waitUntilCompleted()
    precondition(command.status == .completed,"GPU error: \(String(describing:command.error))")
    let values=Array(UnsafeBufferPointer(start:buffer.contents().assumingMemoryBound(to:Float.self),count:t.width*t.height))
    precondition(values.allSatisfy {$0.isFinite && $0 >= 0})
    lastPixels = [Float](repeating:0,count:size*size*4)
    lastPixels.withUnsafeMutableBytes { output.getBytes($0.baseAddress!,bytesPerRow:size*16,from:MTLRegionMake2D(0,0,size,size),mipmapLevel:0) }
    return (values,(command.gpuEndTime-command.gpuStartTime)*1000)
}
func center(_ a:[Float]) -> Float { let n=Int(sqrt(Double(a.count)));return a[(n/2)*n+n/2] }
func close(_ a:Float,_ b:Float,_ message:String) { precondition(abs(a-b)<0.0001,"\(message): \(a) != \(b)") }
let a=cube([-0.5,-0.5,0.2],[0.5,0.5,0.8])
let (single,_)=try render([a]);close(center(single),0.6*0.035,"Closed cube thickness")
_ = try render([a],ink:1)
let whitePixels = lastPixels
let (blackDepth,_) = try render([a],ink:0)
let blackPixels = lastPixels
precondition(single == blackDepth, "Ink color changed attenuation")
for i in 0..<(128*128) {
    close(blackPixels[i*4+3],whitePixels[i*4+3],"Black and white ghost opacity")
    close(blackPixels[i*4],0,"Black ghost ink")
    close(whitePixels[i*4],whitePixels[i*4+3],"White premultiplied ghost ink")
}
_ = try render([a],opacity:0.5,ink:0)
let pixel = (64*128+64)*4
close(lastPixels[pixel+3],blackPixels[pixel+3]*0.5,"Black support opacity")
_ = try render([a,a],ink:0)
precondition(lastPixels[pixel+3] > blackPixels[pixel+3],"Overlaps must darken the light background more")
print("PASS black/white ghost ink preserves attenuation and opacity, half-opacity supports, and overlap response")
let b=cube([-0.3,-0.3,0.3],[0.3,0.3,0.7],mu:2)
let (nested,_)=try render([a,b]);close(center(nested),(0.6+0.4*2)*0.035,"Nested densities")
let (reversed,_)=try render([b,a]);close(center(reversed),center(nested),"Order independence")
let (clipped,_)=try render([a],clip:0.5);close(center(clipped),0.3*0.035,"Slice cap")
let thin=cube([-0.5,-0.5,0.5],[0.5,0.5,0.501])
let (plate,_)=try render([thin]);close(center(plate),0.001*0.035,"Thin plate")
let (empty,_)=try render([]);close(center(empty),0,"Empty")
let sheet=draw([[-0.5,-0.5,0.5],[0.5,-0.5,0.5],[0.5,0.5,0.5],[-0.5,0.5,0.5]],[0,1,2,0,2,3],shell:true)
let (shell,_)=try render([sheet]);close(center(shell),0.5*0.035,"Open shell fallback")
let s=sphere([0,0,0.5],0.3)
let (s1,_)=try render([s]);let (s2,_)=try render([s,s])
close(center(s2),2*center(s1),"Overlapping spheres");close(center(s1),0.6*0.035,"Sphere diameter")
precondition(single[0]==0,"Silhouette background")
var assembly:[XRayGPU.Draw]=[]
for y in 0..<6 { for x in 0..<6 {
    let p=SIMD3<Float>(Float(x)*0.28-0.7,Float(y)*0.28-0.7,0.5)
    assembly.append(sphere(p,0.12))
    assembly.append(cube(p-SIMD3(0.035,0.035,0.3),p+SIMD3(0.035,0.035,0.3),mu:2))
}}
var times:[Double]=[]
for i in 0..<8 {
    var vp=matrix_identity_float4x4
    let theta=Float(i)*0.03
    vp.columns.0=SIMD4(cos(theta),sin(theta),0,0);vp.columns.1=SIMD4(-sin(theta),cos(theta),0,0)
    let (_,ms)=try render(assembly,vp:vp,size:1024);times.append(ms)
}
print("PASS X-Ray GPU: nested cubes, per-object density, draw order, overlapping spheres, thin plate, open sheet, slice cap, empty/silhouette; 72-part ~148k-triangle assembly.")
print("1024px GPU ms:",times)
let (near,_)=try render([cube([-0.5,-0.5,-0.2],[0.5,0.5,0.4])])
close(center(near),0.4*0.035,"Near-plane clipping")
let (far,_)=try render([cube([-0.5,-0.5,0.6],[0.5,0.5,1.3])])
close(center(far),0.4*0.035,"Far-plane clipping")
var backwards=a
let raw=UnsafeBufferPointer(start:a.indices.contents().assumingMemoryBound(to:UInt32.self),count:a.count)
var reversedIndices=Array(raw)
for i in stride(from:0,to:reversedIndices.count,by:3) { reversedIndices.swapAt(i+1,i+2) }
backwards.indices=device.makeBuffer(bytes:reversedIndices,length:reversedIndices.count*4)!
let (reverseWinding,_)=try render([backwards]);close(center(reverseWinding),center(single),"Reversed winding")
var cavity=b; cavity.density=1
let rawB=UnsafeBufferPointer(start:b.indices.contents().assumingMemoryBound(to:UInt32.self),count:b.count)
var hollowIndices=Array(raw)+rawB.map { $0+8 }
for i in stride(from:a.count,to:hollowIndices.count,by:3) { hollowIndices.swapAt(i+1,i+2) }
let ap=Array(UnsafeBufferPointer(start:a.vertices.contents().assumingMemoryBound(to:Vertex.self),count:8)).map(\.position)
let bp=Array(UnsafeBufferPointer(start:b.vertices.contents().assumingMemoryBound(to:Vertex.self),count:8)).map(\.position)
let (hollow,_)=try render([draw(ap+bp,hollowIndices)])
close(center(hollow),0.2*0.035,"Actual cavity subtracts empty volume")
var perspective=simd_float4x4(columns:(SIMD4(1,0,0,0),SIMD4(0,1,0,0),SIMD4(0,0,1.01,1),SIMD4(0,0,-0.101,0)))
let (persp,_)=try render([cube([-0.3,-0.3,1],[0.3,0.3,2])],vp:perspective)
close(center(persp),0.035,"Perspective ray length")
print("PASS near/far clipping, reversed winding, true hollow cavity and perspective ray length.")

_ = try render([a])
let normal=lastPixels[(64*128+64)*4]
_ = try render([a],opacity:0.5)
precondition(abs(lastPixels[(64*128+64)*4]-normal*0.5)<0.001,"Half opacity radiograph")

precondition(abs(normal-(1-exp(-0.6*0.035)))<0.001,"Beer-Lambert display")
_ = try render([a],invert:true)
precondition(abs(normal+lastPixels[(64*128+64)*4]-1)<0.001,"Negative inversion")
_ = try render(assembly,size:768)
let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:768,pixelsHigh:768,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:768*4,bitsPerPixel:32)!
for i in 0..<(768*768) {
    for c in 0..<3 {
        let linear=max(0,min(1,lastPixels[i*4+c]))
        let encoded=linear<=0.0031308 ? linear*12.92 : 1.055*pow(linear,1/2.4)-0.055
        bitmap.bitmapData![i*4+c]=UInt8(max(0,min(255,encoded*255)))
    }
    bitmap.bitmapData![i*4+3]=255
}
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"/private/tmp/resinroom-xray-assembly.png"))
print("PASS linear Beer-Lambert output and inverted mode; generated offscreen assembly image.")


var orbit = matrix_identity_float4x4
let angle:Float=0.3
orbit.columns.0=SIMD4(cos(angle),0,-sin(angle),0)
orbit.columns.2=SIMD4(sin(angle),0,cos(angle),0)
orbit.columns.3=SIMD4(-0.5*sin(angle),0,0.5-0.5*cos(angle),1)
let (orbited,_)=try render([a],vp:orbit)
close(center(orbited),0.6/cos(angle)*0.035,"3D camera orbit")
var zoom=matrix_identity_float4x4;zoom.columns.0.x=1.4;zoom.columns.1.y=1.4
let (zoomed,_)=try render([a],vp:zoom)
close(center(zoomed),center(single),"Zoom does not change density")
// Synthetic mechanical assembly: hollow bearing housing, concentric shaft, flange,
// bolt heads and plate. All internal surfaces are explicit mesh geometry.
func tube(_ inner:Float,_ outer:Float,_ z0:Float,_ z1:Float) -> XRayGPU.Draw {
    let n=96
    var p:[SIMD3<Float>]=[], indices:[UInt32]=[]
    for (radius,z) in [(outer,z0),(outer,z1),(inner,z0),(inner,z1)] {
        for i in 0..<n {
            let a=Float(i)*2*Float.pi/Float(n)
            p.append([radius*cos(a),radius*sin(a),z])
        }
    }
    for i in 0..<n {
        let j=(i+1)%n
        func quad(_ a:Int,_ b:Int,_ c:Int,_ d:Int) { indices += [a,b,c,a,c,d].map(UInt32.init) }
        quad(i,j,n+j,n+i)
        quad(2*n+j,2*n+i,3*n+i,3*n+j)
        quad(j,i,2*n+i,2*n+j)
        quad(n+i,n+j,3*n+j,3*n+i)
    }
    return draw(p,indices)
}
var mechanical=[tube(0.42,0.66,0.2,0.8),tube(0.3,0.43,0.1,0.23),
                tube(0.06,0.19,0.02,0.98),cube([-0.55,-0.08,0.45],[0.55,0.08,0.52],mu:2)]
for i in 0..<8 {
    let t=Float(i)*2*Float.pi/8
    mechanical.append(sphere([0.54*cos(t),0.54*sin(t),0.82],0.075))
}
for i in mechanical.indices {
    mechanical[i].model.columns.0.x=40
    mechanical[i].model.columns.1.y=40
    mechanical[i].model.columns.2.z=40
}
var physicalVP=orbit
physicalVP.columns.0 /= 40;physicalVP.columns.1 /= 40;physicalVP.columns.2 /= 40
_ = try render(mechanical,vp:physicalVP,size:768)
for i in 0..<(768*768) {
    for c in 0..<3 {
        let linear=max(0,min(1,lastPixels[i*4+c]))
        let encoded=linear<=0.0031308 ? linear*12.92 : 1.055*pow(linear,1/2.4)-0.055
        bitmap.bitmapData![i*4+c]=UInt8(max(0,min(255,encoded*255)))
    }
}
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"/private/tmp/resinroom-xray-mechanical.png"))
print("PASS orbit and zoom stability; rendered explicit hollow bearing/shaft/bolts assembly at millimetre scale.")

"""#
let file = URL(fileURLWithPath:"/private/tmp/resinroom-xray-check.swift")
try ("import MetalKit\nimport AppKit\nimport simd\nenum ModelError: Error { case invalid(String) }\n"+gpu+"\n"+checks).write(to:file,atomically:true,encoding:.utf8)
let task=Process(); task.executableURL=URL(fileURLWithPath:"/usr/bin/swift")
task.arguments=[file.path]; try task.run(); task.waitUntilExit(); exit(task.terminationStatus)

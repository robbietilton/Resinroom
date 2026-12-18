// Offscreen actual-model material check; pass a local STL/OBJ model path. No windows/capture/input.
import Foundation
guard CommandLine.arguments.count>1 else { fatalError("Usage: swift Scripts/check-studio-model.swift /path/to/model.obj") }
let source = try String(contentsOfFile:"App/MetalViewport.swift",encoding:.utf8)
let shader = source.components(separatedBy:"private static let shader = \"\"\"")[1].components(separatedBy:"\"\"\"")[0]
let camera = String(source[source.range(of:"struct Camera {")!.lowerBound..<source.range(of:"\nprivate struct Vertex")!.lowerBound])
let body = #"""
import AppKit
import MetalKit
import simd
import ResinroomCore
let device=MTLCreateSystemDefaultDevice()!,queue=device.makeCommandQueue()!
let library=try device.makeLibrary(source:shader,options:nil)
let width=768,height=576
func pipeline(_ fragment:String,depth:Bool=false,multiply:Bool=false) throws -> MTLRenderPipelineState {
 let d=MTLRenderPipelineDescriptor()
 d.vertexFunction=library.makeFunction(name:fragment=="fragmentMain" ? "vertexMain":"outlineVertex")
 d.fragmentFunction=library.makeFunction(name:fragment)
 d.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb
 if depth {d.depthAttachmentPixelFormat = .depth32Float}
 if multiply {
 d.colorAttachments[0].isBlendingEnabled=true;d.colorAttachments[0].sourceRGBBlendFactor = .one;d.colorAttachments[0].destinationRGBBlendFactor = .sourceAlpha
 }
 return try device.makeRenderPipelineState(descriptor:d)
}
func texture(_ format:MTLPixelFormat,shared:Bool=false)->MTLTexture {
 let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:width,height:height,mipmapped:false)
 d.storageMode = shared ? .shared:.private;d.usage=[.renderTarget,.shaderRead]
 return device.makeTexture(descriptor:d)!
}
let base=try pipeline("fragmentMain",depth:true),cavity=try pipeline("cavityFragment",multiply:true),aa=try pipeline("antialiasFragment")
let scene=texture(.bgra8Unorm_srgb),depth=texture(.depth32Float),out=texture(.bgra8Unorm_srgb,shared:true),mask=texture(.r8Unorm,shared:true)
let whites=[UInt8](repeating:255,count:width*height)
whites.withUnsafeBytes {mask.replace(region:MTLRegionMake2D(0,0,width,height),mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:width)}
struct U {
 var vp:simd_float4x4;var model=matrix_identity_float4x4
 var color=SIMD4<Float>(0.38,0.38,0.38,1),options=SIMD4<Float>.zero,accent=SIMD4<Float>.zero
 var right=SIMD4<Float>.zero,up=SIMD4<Float>.zero,back=SIMD4<Float>.zero
 var paint=SIMD4<Float>.zero,brush=SIMD4<Float>.zero,holes=SIMD4<Float>.zero,plate=SIMD4<Float>.zero
}
let mesh=try MeshImporter.load(url:URL(fileURLWithPath:CommandLine.arguments[1]),unit:.millimeters)
var object=SceneObject(name:"Case",mesh:mesh);object.centerOnPlate()
var camera=Camera();camera.target=object.worldBounds.center;camera.distance=205;camera.yaw = -0.45;camera.pitch=0.8
let vb=device.makeBuffer(bytes:mesh.positions,length:mesh.positions.count*MemoryLayout<SIMD3<Float>>.stride)!
func render(_ indices: [UInt32], moving: Bool) -> (pixels: [UInt8], ms: Double) {
    let ib=device.makeBuffer(bytes:indices,length:indices.count*4)!
    var u=U(vp:camera.matrix(aspect:Float(width)/Float(height)))
    u.model=object.transform.matrix;u.right=SIMD4(camera.right,1);u.up=SIMD4(camera.up,0);u.back=SIMD4(camera.back,0)
    let command=queue.makeCommandBuffer()!
    let p=MTLRenderPassDescriptor();p.colorAttachments[0].texture=scene;p.colorAttachments[0].loadAction = .clear;p.colorAttachments[0].storeAction = .store;p.colorAttachments[0].clearColor=MTLClearColorMake(0.012,0.012,0.012,1)
    p.depthAttachment.texture=depth;p.depthAttachment.loadAction = .clear;p.depthAttachment.storeAction = .store
    let d=MTLDepthStencilDescriptor();d.depthCompareFunction = .lessEqual;d.isDepthWriteEnabled=true
    let e=command.makeRenderCommandEncoder(descriptor:p)!
    e.setRenderPipelineState(base);e.setDepthStencilState(device.makeDepthStencilState(descriptor:d));e.setCullMode(.none)
    e.setVertexBytes(&u,length:MemoryLayout<U>.stride,index:1);e.setFragmentBytes(&u,length:MemoryLayout<U>.stride,index:1)
    e.setVertexBuffer(vb,offset:0,index:0);e.drawIndexedPrimitives(type:.triangle,indexCount:indices.count,indexType:.uint32,indexBuffer:ib,indexBufferOffset:0);e.endEncoding()
    if !moving {
        let c=MTLRenderPassDescriptor();c.colorAttachments[0].texture=scene;c.colorAttachments[0].loadAction = .load;c.colorAttachments[0].storeAction = .store
        let ce=command.makeRenderCommandEncoder(descriptor:c)!
        u.model=u.vp.inverse;u.color=[0.62,0.19,0.20,1];u.options=[Float(width),Float(height),1,1]
        ce.setRenderPipelineState(cavity);ce.setFragmentBytes(&u,length:MemoryLayout<U>.stride,index:1)
        ce.setFragmentTexture(depth,index:0);ce.setFragmentTexture(mask,index:1);ce.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3);ce.endEncoding()
    }
    let a=MTLRenderPassDescriptor();a.colorAttachments[0].texture=out;a.colorAttachments[0].loadAction = .dontCare;a.colorAttachments[0].storeAction = .store
    let ae=command.makeRenderCommandEncoder(descriptor:a)!
    ae.setRenderPipelineState(aa);ae.setFragmentTexture(scene,index:0);ae.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3);ae.endEncoding()
    command.commit();command.waitUntilCompleted()
    precondition(command.status == .completed,"GPU render error")
    var pixels=[UInt8](repeating:0,count:width*height*4)
    pixels.withUnsafeMutableBytes {out.getBytes($0.baseAddress!,bytesPerRow:width*4,from:MTLRegionMake2D(0,0,width,height),mipmapLevel:0)}
    return (pixels, (command.gpuEndTime-command.gpuStartTime)*1000)
}
let (pixels, fullMS) = render(mesh.indices, moving: false)
if let lighter = try MotionPreview.indices(for: mesh) {
    let (moving, motionMS) = render(lighter, moving: true)
    // A changed index stride or accidentally dropped surface can still produce a valid command buffer.
    let background = UInt8(29) // 0.012 linear clear colour in sRGB
    var filled = 0, changed = 0
    for i in stride(from: 0, to: pixels.count, by: 4) {
        let solid = pixels[i] != background
        if solid { filled += 1 }
        if solid != (moving[i] != background) { changed += 1 }
    }
    precondition(filled > 0 && changed * 20 < filled, "Motion silhouette differs by more than 5%")
    let restored = render(mesh.indices, moving: false)
    precondition(restored.pixels == pixels, "Settled image changed after motion")
    print("PASS motion and restore", lighter.count/3, "triangles, silhouette differences",changed,"of",filled,"pixels, GPU ms",motionMS)
}
let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:width*4,bitsPerPixel:32)!
for i in 0..<width*height {
 bitmap.bitmapData![i*4]=pixels[i*4+2];bitmap.bitmapData![i*4+1]=pixels[i*4+1];bitmap.bitmapData![i*4+2]=pixels[i*4];bitmap.bitmapData![i*4+3]=255
 precondition(pixels[i*4]==pixels[i*4+1] && pixels[i*4+1]==pixels[i*4+2],"Unexpected material tint")
}
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"/private/tmp/resinroom-studio-case.png"))
print("PASS actual case grayscale studio/cavity/AA render;",mesh.triangleCount,"triangles; GPU ms",fullMS)

"""#
let dir=FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-studio-check-"+UUID().uuidString)
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
defer {try? FileManager.default.removeItem(at:dir)}
let file=dir.appendingPathComponent("main.swift"),binary=dir.appendingPathComponent("check")
try ("let shader = #\"\"\"\n"+shader+"\n\"\"\"#\n"+body+"\n"+camera).write(to:file,atomically:true,encoding:.utf8)
let products=FileManager.default.temporaryDirectory.appendingPathComponent("Resinroom-build/Build/Products/Release").path
let resources = "Resinroom_ResinroomCore.bundle"
try FileManager.default.copyItem(at: URL(fileURLWithPath:products).appendingPathComponent(resources), to: dir.appendingPathComponent(resources))
let compiler=Process();compiler.executableURL=URL(fileURLWithPath:"/usr/bin/xcrun")
compiler.arguments=["swiftc","-O","-I",products,products+"/ResinroomCore.o",file.path,"-o",binary.path]
try compiler.run();compiler.waitUntilExit();guard compiler.terminationStatus==0 else {exit(compiler.terminationStatus)}
let test=Process();test.executableURL=binary;test.arguments=[CommandLine.arguments[1]]
try test.run();test.waitUntilExit();exit(test.terminationStatus)

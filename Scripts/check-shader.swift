// Compile the viewport shader without launching an app or capturing a screen.
import Foundation
import Metal
import simd

guard let device = MTLCreateSystemDefaultDevice() else { fatalError("Metal device unavailable") }
let source = try String(contentsOfFile: "App/MetalViewport.swift", encoding: .utf8)
let marker = "private static let shader = \"\"\""
guard let start = source.range(of: marker), let end = source.range(of: "\"\"\"", range: start.upperBound..<source.endIndex) else {
    fatalError("Viewport shader not found")
}
let library = try device.makeLibrary(source: String(source[start.upperBound..<end.lowerBound]), options: nil)
let descriptor = MTLRenderPipelineDescriptor()
descriptor.vertexFunction = library.makeFunction(name: "vertexMain")
descriptor.fragmentFunction = library.makeFunction(name: "fragmentMain")
descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb
descriptor.depthAttachmentPixelFormat = .depth32Float
let basePipeline = try device.makeRenderPipelineState(descriptor: descriptor)
let maskDescriptor = MTLRenderPipelineDescriptor()
maskDescriptor.vertexFunction = library.makeFunction(name: "vertexMain")
maskDescriptor.fragmentFunction = library.makeFunction(name: "selectionFragment")
maskDescriptor.colorAttachments[0].pixelFormat = .r8Unorm
maskDescriptor.depthAttachmentPixelFormat = .depth32Float
let maskPipeline = try device.makeRenderPipelineState(descriptor: maskDescriptor)
maskDescriptor.fragmentFunction = library.makeFunction(name: "selectionCutFragment")
_ = try device.makeRenderPipelineState(descriptor: maskDescriptor)
let outlineDescriptor = MTLRenderPipelineDescriptor()
outlineDescriptor.vertexFunction = library.makeFunction(name: "outlineVertex")
outlineDescriptor.fragmentFunction = library.makeFunction(name: "outlineFragment")
outlineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb
outlineDescriptor.depthAttachmentPixelFormat = .depth32Float
let outlinePipeline = try device.makeRenderPipelineState(descriptor: outlineDescriptor)

// Small offscreen renders verify actual pixels and occlusion without launching or capturing the app.
struct CheckUniforms {
    var vp = matrix_identity_float4x4, model = matrix_identity_float4x4
    var color = SIMD4<Float>(1,0.1,0,1), options = SIMD4<Float>(0,0,0,1)
    var accent = SIMD4<Float>(1,0.1,0,1)
    var gridColor = SIMD4<Float>(0.083,0.083,0.083,1)
    var edgeColor = SIMD4<Float>(0.18,0.18,0.18,1)
    var backgroundTop = SIMD4<Float>(0,0,0,1)
    var paint = SIMD4<Float>.zero, brush = SIMD4<Float>.zero, holes = SIMD4<Float>.zero
    var plate = SIMD4<Float>(223,126,0,0)
}
struct CheckVertex { var position: SIMD3<Float>; var normal = SIMD3<Float>(0,0,1) }
let queue = device.makeCommandQueue()!
func texture(_ format: MTLPixelFormat, depth: Bool = false) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format,width: 16,height: 16,mipmapped: false)
    d.usage = [.renderTarget,.shaderRead]; d.storageMode = depth ? .private : .shared
    return device.makeTexture(descriptor: d)!
}
let maskTexture = texture(.r8Unorm), output = texture(.bgra8Unorm_srgb), depthTexture = texture(.depth32Float,depth: true)
let readDepth = MTLDepthStencilDescriptor(); readDepth.depthCompareFunction = .lessEqual; readDepth.isDepthWriteEnabled = false
let maskDepth = device.makeDepthStencilState(descriptor: readDepth)!
let always = MTLDepthStencilDescriptor(); always.depthCompareFunction = .always; always.isDepthWriteEnabled = false
let overlayDepth = device.makeDepthStencilState(descriptor: always)!
func finish(_ command: MTLCommandBuffer) {
    command.commit(); command.waitUntilCompleted()
    precondition(command.status == .completed, "GPU execution failed: \(String(describing: command.error))")
}
func read(_ texture: MTLTexture, bytesPerPixel: Int) -> [UInt8] {
    var pixels = [UInt8](repeating: 0,count: 16*16*bytesPerPixel)
    pixels.withUnsafeMutableBytes { texture.getBytes($0.baseAddress!,bytesPerRow: 16*bytesPerPixel,from: MTLRegionMake2D(0,0,16,16),mipmapLevel: 0) }
    return pixels
}
for (z, expected): (Float, UInt8) in [(0.8,0),(0.2,255)] {
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = maskTexture
    pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
    pass.depthAttachment.texture = depthTexture
    pass.depthAttachment.loadAction = .clear; pass.depthAttachment.clearDepth = 0.4
    let command = queue.makeCommandBuffer()!, encoder = command.makeRenderCommandEncoder(descriptor: pass)!
    encoder.setRenderPipelineState(maskPipeline); encoder.setDepthStencilState(maskDepth); encoder.setCullMode(.none)
    var u = CheckUniforms()
    let vertices = [CheckVertex(position: [-1,-1,z]),CheckVertex(position: [3,-1,z]),CheckVertex(position: [-1,3,z])]
    encoder.setVertexBytes(&u,length: MemoryLayout<CheckUniforms>.stride,index: 1)
    encoder.setFragmentBytes(&u,length: MemoryLayout<CheckUniforms>.stride,index: 1)
    vertices.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!,length: $0.count,index: 0) }
    encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 3); encoder.endEncoding(); finish(command)
    precondition(read(maskTexture,bytesPerPixel: 1).allSatisfy { $0 == expected }, "Selection depth occlusion failed at Z=\(z)")
}
var pixels = [UInt8](repeating: 0,count: 16*16)
for y in 6...9 { for x in 6...9 { pixels[y*16+x] = 255 } }
pixels.withUnsafeBytes { maskTexture.replace(region: MTLRegionMake2D(0,0,16,16),mipmapLevel: 0,withBytes: $0.baseAddress!,bytesPerRow: 16) }
let pass = MTLRenderPassDescriptor()
pass.colorAttachments[0].texture = output
pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.05,green: 0.05,blue: 0.05,alpha: 1)
pass.depthAttachment.texture = depthTexture; pass.depthAttachment.loadAction = .clear
let command = queue.makeCommandBuffer()!, encoder = command.makeRenderCommandEncoder(descriptor: pass)!
encoder.setRenderPipelineState(outlinePipeline); encoder.setDepthStencilState(overlayDepth)
var u = CheckUniforms()
encoder.setFragmentBytes(&u,length: MemoryLayout<CheckUniforms>.stride,index: 1)
encoder.setFragmentTexture(maskTexture,index: 0)
encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 3); encoder.endEncoding(); finish(command)
let result = read(output,bytesPerPixel: 4)
func pixel(_ x: Int, _ y: Int) -> [UInt8] { Array(result[((y*16+x)*4)..<((y*16+x)*4+4)]) }
precondition(pixel(7,7) == pixel(1,1), "Outline recolored the model interior")
precondition(pixel(5,7)[2] > pixel(1,1)[2]+100, "Missing exterior selection outline")
precondition(pixel(4,7) == pixel(1,1), "Outline exceeds requested screen width")
// The review highlight uses the same silhouette pass with yellow, keeping the mesh fill untouched.
let reviewCommand = queue.makeCommandBuffer()!, reviewEncoder = reviewCommand.makeRenderCommandEncoder(descriptor: pass)!
reviewEncoder.setRenderPipelineState(outlinePipeline); reviewEncoder.setDepthStencilState(overlayDepth)
var reviewUniforms = CheckUniforms(); reviewUniforms.accent = SIMD4(1,0.603827,0,1)
reviewEncoder.setFragmentBytes(&reviewUniforms,length: MemoryLayout<CheckUniforms>.stride,index: 1)
reviewEncoder.setFragmentTexture(maskTexture,index: 0)
reviewEncoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 3)
reviewEncoder.endEncoding(); finish(reviewCommand)
let reviewed = read(output,bytesPerPixel: 4)
let edge = Array(reviewed[(7*16+5)*4..<(7*16+5)*4+4])
precondition(edge[2] > 240 && edge[1] > 200 && edge[0] < 10, "Review silhouette is not bright yellow")
precondition(Array(reviewed[(7*16+7)*4..<(7*16+7)*4+4]) == pixel(1,1), "Review highlight recolored the model")
print("PASS: yellow mesh-review outline preserves the model interior.")
let backgroundDescriptor = MTLRenderPipelineDescriptor()
backgroundDescriptor.vertexFunction = library.makeFunction(name: "outlineVertex")
backgroundDescriptor.fragmentFunction = library.makeFunction(name: "backgroundFragment")
backgroundDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb
backgroundDescriptor.depthAttachmentPixelFormat = .depth32Float
let backgroundPipeline = try device.makeRenderPipelineState(descriptor: backgroundDescriptor)
let backgroundCommand = queue.makeCommandBuffer()!, backgroundEncoder = backgroundCommand.makeRenderCommandEncoder(descriptor: pass)!
backgroundEncoder.setRenderPipelineState(backgroundPipeline); backgroundEncoder.setDepthStencilState(overlayDepth)
var backgroundUniforms = CheckUniforms()
let grey = Float(pow((29.0/255+0.055)/1.055,2.4))
backgroundUniforms.color = SIMD4(grey,grey,grey,1); backgroundUniforms.options.w = 16
backgroundEncoder.setFragmentBytes(&backgroundUniforms,length: MemoryLayout<CheckUniforms>.stride,index: 1)
backgroundEncoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 3)
backgroundEncoder.endEncoding(); finish(backgroundCommand)
let backdrop = read(output,bytesPerPixel: 4)
let top = backdrop[8*4+2], bottom = backdrop[(15*16+8)*4+2]
precondition(top < 10 && bottom >= 27 && bottom <= 29 && top < bottom, "Viewport gradient is reversed or has incorrect brightness")
let row = (0..<16).map { Int(backdrop[(8*16+$0)*4+2]) }
precondition(Set(row).count > 1 && row.max()!-row.min()! <= 1, "Gradient dithering must break quantized bands with at most one display level of variation")
let linearGrey = Double(grey)*8.5/16
let expectedGrey = (linearGrey <= 0.0031308 ? linearGrey*12.92 : 1.055*pow(linearGrey,1/2.4)-0.055)*255
precondition(abs(Double(row.reduce(0,+))/16-expectedGrey) < 0.5, "Dithering changed the gradient's average brightness")
for i in 0..<(16*16) {
    precondition(backdrop[i*4] == backdrop[i*4+1] && backdrop[i*4+1] == backdrop[i*4+2], "Background dither introduced colored speckles")
}
// Flat mesh shading must be independent of imported/averaged vertex normals.
func renderMesh(_ vertices: [CheckVertex],cameraRotation:simd_float4x4 = matrix_identity_float4x4,stamps:[SIMD4<Float>] = []) -> [UInt8] {
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = output
    pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
    pass.depthAttachment.texture = depthTexture
    pass.depthAttachment.loadAction = .clear; pass.depthAttachment.storeAction = .dontCare
    let command = queue.makeCommandBuffer()!, encoder = command.makeRenderCommandEncoder(descriptor: pass)!
    encoder.setRenderPipelineState(basePipeline); encoder.setDepthStencilState(overlayDepth); encoder.setCullMode(.none)
    var uniforms = CheckUniforms(); uniforms.color = SIMD4(0.52,0.62,0.74,1); uniforms.options = .zero
    uniforms.model = cameraRotation; uniforms.vp = cameraRotation.inverse
    let view = simd_normalize(SIMD3<Float>(0,-1,1))
    uniforms.backgroundTop = cameraRotation*SIMD4(view,0)
    uniforms.gridColor = cameraRotation*SIMD4<Float>(1,0,0,0)
    uniforms.edgeColor = cameraRotation*SIMD4(simd_cross(view,SIMD3<Float>(1,0,0)),0)
    uniforms.paint.w = Float(stamps.count)
    if !stamps.isEmpty { encoder.setFragmentBuffer(device.makeBuffer(bytes: stamps,length: stamps.count*MemoryLayout<SIMD4<Float>>.stride),offset: 0,index: 2) }
    encoder.setVertexBytes(&uniforms,length: MemoryLayout<CheckUniforms>.stride,index: 1)
    encoder.setFragmentBytes(&uniforms,length: MemoryLayout<CheckUniforms>.stride,index: 1)
    let buffer = device.makeBuffer(bytes: vertices,length: vertices.count*MemoryLayout<CheckVertex>.stride)!
    encoder.setVertexBuffer(buffer,offset: 0,index: 0)
    encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: vertices.count)
    encoder.endEncoding(); finish(command)
    return read(output,bytesPerPixel: 4)
}
let flatPositions: [SIMD3<Float>] = [[-1,-1,0.3],[1,-1,0.3],[1,1,0.3],[-1,-1,0.3],[1,1,0.3],[-1,1,0.3]]
let smoothNormals: [SIMD3<Float>] = [[0,0,1],[1,0,0],[0,1,0],[0,0,1],[0,1,0],[-1,0,0]]
let flatPixels = renderMesh(zip(flatPositions,smoothNormals).map { CheckVertex(position: $0,normal: $1) })
let samples = [(3,3),(12,3),(3,12),(12,12),(7,8)].map { x,y in Array(flatPixels[(y*16+x)*4..<(y*16+x)*4+4]) }
precondition(samples.allSatisfy { $0 == samples[0] }, "A planar face is smoothed by vertex normals")
precondition(samples[0][2] > 150, "Flat face normal points away from the camera/light")
let reversed = renderMesh(flatPositions.reversed().map { CheckVertex(position: $0,normal: [0,0,-1]) })
precondition(flatPixels == reversed, "Two-sided geometric lighting depends on source normal/winding")
// Support paint: positive radius tints red, negative green, and only inside the stamp. Pixels are BGRA.
let flatVertices = zip(flatPositions,smoothNormals).map { CheckVertex(position: $0,normal: $1) }
let pixel = { (pixels: [UInt8],x: Int,y: Int) in Array(pixels[(y*16+x)*4..<(y*16+x)*4+4]) }
let redPaint = renderMesh(flatVertices,stamps: [SIMD4(0,0,0.3,0.4)])
let greenPaint = renderMesh(flatVertices,stamps: [SIMD4(0,0,0.3,-0.4)])
precondition(pixel(redPaint,8,8)[2] > pixel(redPaint,8,8)[1]+40, "No-support paint does not tint red")
precondition(pixel(greenPaint,8,8)[1] > pixel(greenPaint,8,8)[2]+20, "More-support paint does not tint green")
precondition(pixel(redPaint,1,1) == pixel(flatPixels,1,1), "Paint leaks outside its stamp")
print("PASS: support paint tints inside its stamp only.")
let folded: [SIMD3<Float>] = [[-1,-1,0.2],[0,-1,0.5],[0,1,0.5],[-1,-1,0.2],[0,1,0.5],[-1,1,0.2],
                             [0,-1,0.5],[1,-1,0.2],[1,1,0.2],[0,-1,0.5],[1,1,0.2],[0,1,0.5]]
let foldedPixels = renderMesh(folded.map { CheckVertex(position: $0,normal: [0,0,1]) })
func foldedPixel(_ x: Int,_ y: Int) -> [UInt8] { Array(foldedPixels[(y*16+x)*4..<(y*16+x)*4+4]) }
precondition(foldedPixel(3,8) == foldedPixel(5,8) && foldedPixel(10,8) == foldedPixel(12,8) && foldedPixel(3,8) != foldedPixel(12,8),
             "Angled faces must each shade uniformly with a hard geometric lighting edge")
print("PASS: shader pipelines, selection/gradient pixels, flat faces, source-normal independence and hard edges (no UI automation).")

// Actual depth-based cavity pass: flat surfaces stay unchanged, a valley darkens,
// and pixels outside the model mask remain untouched.
let cavityDescriptor = MTLRenderPipelineDescriptor()
cavityDescriptor.vertexFunction = library.makeFunction(name:"outlineVertex")
cavityDescriptor.fragmentFunction = library.makeFunction(name:"cavityFragment")
let cavityColor = cavityDescriptor.colorAttachments[0]!
cavityColor.pixelFormat = .bgra8Unorm_srgb; cavityColor.isBlendingEnabled = true
cavityColor.sourceRGBBlendFactor = .one; cavityColor.destinationRGBBlendFactor = .sourceAlpha
cavityColor.sourceAlphaBlendFactor = .zero; cavityColor.destinationAlphaBlendFactor = .one
let cavityPipeline = try device.makeRenderPipelineState(descriptor:cavityDescriptor)
var modelMask = [UInt8](repeating:255,count:256)
for y in 0..<16 { for x in 0..<3 { modelMask[y*16+x] = 0 } }
modelMask.withUnsafeBytes { maskTexture.replace(region:MTLRegionMake2D(0,0,16,16),mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:16) }
func cavity(_ geometry:[SIMD3<Float>],parameters:SIMD4<Float> = SIMD4(0.32,0.14,0.20,1),radius:Float = 1) -> ([UInt8],[UInt8]) {
    // Seed depth through the existing raster pipeline with depth writes enabled.
    let p = MTLRenderPassDescriptor()
    p.colorAttachments[0].texture = output; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].storeAction = .store
    p.depthAttachment.texture = depthTexture; p.depthAttachment.loadAction = .clear; p.depthAttachment.storeAction = .store
    let d = MTLDepthStencilDescriptor(); d.depthCompareFunction = .always; d.isDepthWriteEnabled = true
    let command = queue.makeCommandBuffer()!, e = command.makeRenderCommandEncoder(descriptor:p)!
    e.setRenderPipelineState(basePipeline); e.setDepthStencilState(device.makeDepthStencilState(descriptor:d)); e.setCullMode(.none)
    var u = CheckUniforms();u.color = SIMD4(0.34,0.34,0.34,1);u.options = .zero
    e.setVertexBytes(&u,length:MemoryLayout<CheckUniforms>.stride,index:1)
    e.setFragmentBytes(&u,length:MemoryLayout<CheckUniforms>.stride,index:1)
    let vertices = geometry.map { CheckVertex(position:$0) }
    e.setVertexBuffer(device.makeBuffer(bytes:vertices,length:vertices.count*MemoryLayout<CheckVertex>.stride),offset:0,index:0)
    e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:vertices.count);e.endEncoding();finish(command)
    let before = read(output,bytesPerPixel:4)
    let out = MTLRenderPassDescriptor()
    out.colorAttachments[0].texture = output;out.colorAttachments[0].loadAction = .load;out.colorAttachments[0].storeAction = .store
    let c = queue.makeCommandBuffer()!, f = c.makeRenderCommandEncoder(descriptor:out)!
    f.setRenderPipelineState(cavityPipeline)
    u.color = parameters;u.options = SIMD4(16,16,radius,1)
    f.setFragmentBytes(&u,length:MemoryLayout<CheckUniforms>.stride,index:1)
    f.setFragmentTexture(depthTexture,index:0);f.setFragmentTexture(maskTexture,index:1)
    f.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3);f.endEncoding();finish(c)
    return (before,read(output,bytesPerPixel:4))
}
let (planeBefore,planeAfter) = cavity(flatPositions)
precondition(zip(planeBefore,planeAfter).allSatisfy { abs(Int($0)-Int($1))<=1 },"Cavity changed a flat plane")
let (valleyBefore,valleyAfter) = cavity(folded)
precondition((4..<12).contains { valleyAfter[(8*16+$0)*4] < valleyBefore[(8*16+$0)*4] },"Cavity failed to darken a recess")
for y in 0..<16 { for x in 0..<3 {
    let i = (y*16+x)*4
    precondition(Array(valleyBefore[i..<i+4]) == Array(valleyAfter[i..<i+4]),"Cavity leaked outside model mask")
}}
precondition(planeBefore.enumerated().allSatisfy { i,v in i%4==3 || abs(Int(v)-Int(planeBefore[(i/4)*4]))<=1 },"Neutral material acquired a color tint")
print("PASS: cavity flat-plane neutrality, recess darkening, model-mask isolation and grayscale material.")

// Full-resolution edge filtering: smooth a diagonal without blurring a flat field.
let aaDescriptor = MTLRenderPipelineDescriptor()
aaDescriptor.vertexFunction = library.makeFunction(name:"outlineVertex")
aaDescriptor.fragmentFunction = library.makeFunction(name:"antialiasFragment")
aaDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb
let aaPipeline = try device.makeRenderPipelineState(descriptor:aaDescriptor)
let aaSource = texture(.bgra8Unorm_srgb)
func antialias(_ bytes:[UInt8]) -> [UInt8] {
    bytes.withUnsafeBytes { aaSource.replace(region:MTLRegionMake2D(0,0,16,16),mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:64) }
    let p = MTLRenderPassDescriptor()
    p.colorAttachments[0].texture = output;p.colorAttachments[0].loadAction = .dontCare;p.colorAttachments[0].storeAction = .store
    let c = queue.makeCommandBuffer()!,e = c.makeRenderCommandEncoder(descriptor:p)!
    e.setRenderPipelineState(aaPipeline);e.setFragmentTexture(aaSource,index:0)
    e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3);e.endEncoding();finish(c)
    return read(output,bytesPerPixel:4)
}
var diagonal = [UInt8](repeating:255,count:16*16*4)
for y in 0..<16 { for x in 0..<16 {
    let value:UInt8 = x+y>=16 ? 255:0
    for channel in 0..<3 { diagonal[(y*16+x)*4+channel]=value }
}}
let filtered = antialias(diagonal)
precondition(stride(from:0,to:filtered.count,by:4).contains { filtered[$0]>0 && filtered[$0]<255 },"Diagonal edge did not gain partial coverage")
precondition(filtered[0]==0 && filtered[(15*16+15)*4]==255,"Antialiasing changed distant flat pixels")
let solid = [UInt8](repeating:128,count:16*16*4)
let solidResult = antialias(solid)
precondition(stride(from:0,to:solidResult.count,by:4).allSatisfy { abs(Int(solidResult[$0])-128)<=1 },"Antialiasing blurred/changed uniform fields")
print("PASS: full-resolution diagonal antialiasing and flat-field preservation.")

let rotatedStudio = simd_float4x4(simd_quatf(angle:0.9,axis:simd_normalize(SIMD3<Float>(1,2,0.5))))
let studioRotatedPixels = renderMesh(flatPositions.map { CheckVertex(position:$0) },cameraRotation:rotatedStudio)
precondition(zip(flatPixels,studioRotatedPixels).allSatisfy { abs(Int($0)-Int($1))<=1 },"Studio lighting must follow the camera consistently")
print("PASS: studio lighting invariant under matched geometry/camera rotation.")
let ridgeGeometry = folded.map {SIMD3<Float>($0.x,$0.y,0.7-$0.z)}
let (ridgeBefore,ridgeAfter) = cavity(ridgeGeometry)
precondition((4..<12).contains {ridgeAfter[(8*16+$0)*4]>ridgeBefore[(8*16+$0)*4]},"Cavity did not lift convex edges")
print("PASS: subtle convex ridge enhancement.")

// A distant raised wall must not paint a broad halo across a flat recess floor.
let stepped:[SIMD3<Float>] = [[-1,-1,0.6],[0.25,-1,0.6],[0.25,1,0.6],[-1,-1,0.6],[0.25,1,0.6],[-1,1,0.6],
                              [0.25,-1,0.3],[1,-1,0.3],[1,1,0.3],[0.25,-1,0.3],[1,1,0.3],[0.25,1,0.3]]
let (stepBefore,stepAfter) = cavity(stepped)
let floorIndex = (8*16+3)*4
precondition(abs(Int(stepBefore[floorIndex])-Int(stepAfter[floorIndex]))<=1,"Cavity painted a wide halo over a flat floor")
print("PASS: distant walls leave flat recess floors unchanged.")

let rimIndex = (8*16+9)*4
precondition(Int(stepAfter[rimIndex]) < Int(stepBefore[rimIndex])-4,"Contact rim contour is too faint")
print("PASS: visible thin contact contour beside a depth discontinuity, without a broad floor halo.")

let (noBevelBefore,noBevelAfter)=cavity(ridgeGeometry,parameters:SIMD4(0,0,0.20,1),radius:0)
precondition(zip(noBevelBefore,noBevelAfter).allSatisfy { Int($1)<=Int($0)+1 },"Edge-only mode added a false convex bevel highlight")
let (lineOnlyBefore,lineOnlyAfter)=cavity(stepped,parameters:SIMD4(0,0,0.20,1),radius:0)
precondition(Int(lineOnlyAfter[rimIndex])<Int(lineOnlyBefore[rimIndex])-4,"Overlap contour disappeared when cavity was disabled")
let (disabledBefore,disabledAfter)=cavity(stepped,parameters:.zero,radius:0)
precondition(zip(disabledBefore,disabledAfter).allSatisfy { abs(Int($0)-Int($1))<=1 },"Disabled cavity/contour changed shading")
print("PASS: convex enhancement off removes faux bevel; independent contact line survives zero cavity radius; all-off neutral.")

// The underside plate must reveal geometry behind it, while its top stays opaque.
descriptor.colorAttachments[0].isBlendingEnabled = true
descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
let translucentPipeline = try device.makeRenderPipelineState(descriptor:descriptor)
func plateOverModel(_ opacity:Float, modelZ:Float = 0.6) -> [UInt8] {
    let p = MTLRenderPassDescriptor()
    p.colorAttachments[0].texture=output;p.colorAttachments[0].loadAction = .clear;p.colorAttachments[0].storeAction = .store
    p.depthAttachment.texture=depthTexture;p.depthAttachment.loadAction = .clear
    let d=MTLDepthStencilDescriptor();d.depthCompareFunction = .lessEqual;d.isDepthWriteEnabled=true
    let c=queue.makeCommandBuffer()!,e=c.makeRenderCommandEncoder(descriptor:p)!
    e.setRenderPipelineState(translucentPipeline);e.setCullMode(.none)
    func draw(_ z:Float,_ color:SIMD4<Float>,_ mode:Float) {
        var u=CheckUniforms();u.color=color;u.options=SIMD4(mode,0,0,16)
        let vertices=[CheckVertex(position:[-1,-1,z]),CheckVertex(position:[3,-1,z]),CheckVertex(position:[-1,3,z])]
        e.setVertexBytes(&u,length:MemoryLayout<CheckUniforms>.stride,index:1)
        e.setFragmentBytes(&u,length:MemoryLayout<CheckUniforms>.stride,index:1)
        vertices.withUnsafeBytes {e.setVertexBytes($0.baseAddress!,length:$0.count,index:0)}
        e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
    }
    e.setDepthStencilState(device.makeDepthStencilState(descriptor:d))
    draw(modelZ,SIMD4(0.8,0.1,0.1,1),1)
    e.setDepthStencilState(maskDepth)
    draw(0.2,SIMD4(0.03,0.03,0.03,opacity),2)
    e.endEncoding();finish(c)
    return Array(read(output,bytesPerPixel:4)[(8*16+8)*4..<(8*16+8)*4+3])
}
let opaquePlate=plateOverModel(1),fadedPlate=plateOverModel(0.25)
precondition(abs(Int(opaquePlate[2])-Int(opaquePlate[1]))<=1,"Top plate must remain opaque neutral gray")
precondition(Int(fadedPlate[2])>Int(fadedPlate[1])+80,"Underside plate did not reveal the model behind it")
let foreground=plateOverModel(0.25,modelZ:0.1)
precondition(foreground[2]>fadedPlate[2],"Plate incorrectly overlays geometry in front of it")
print("PASS: underside plate translucency, opaque top, and foreground depth occlusion.")

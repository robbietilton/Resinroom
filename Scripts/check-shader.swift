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
_ = try device.makeRenderPipelineState(descriptor: descriptor)
let maskDescriptor = MTLRenderPipelineDescriptor()
maskDescriptor.vertexFunction = library.makeFunction(name: "vertexMain")
maskDescriptor.fragmentFunction = library.makeFunction(name: "selectionFragment")
maskDescriptor.colorAttachments[0].pixelFormat = .r8Unorm
maskDescriptor.depthAttachmentPixelFormat = .depth32Float
let maskPipeline = try device.makeRenderPipelineState(descriptor: maskDescriptor)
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
print("PASS: base/mask/outline pipelines compile; offscreen GPU checks preserve interiors, outline silhouettes and reject occluded selection (no UI automation).")

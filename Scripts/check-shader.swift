// Compile the viewport shader without launching an app or capturing a screen.
import Foundation
import Metal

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
print("PASS: Metal shader and render pipeline compile (no app launch or UI automation).")

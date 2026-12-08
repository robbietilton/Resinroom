import Foundation
import Metal
import ImageIO
import UniformTypeIdentifiers
import ResinroomCore
import simd

/// Offscreen scene render, not a screen capture. Fixed size, one image, no UI or selection overlays.
/// Called on the save worker; Finder only reads the resulting small PNG.
enum ProjectThumbnailRenderer {
    private struct Uniforms { var vp: simd_float4x4; var model: simd_float4x4; var color: SIMD4<Float>; var plate: SIMD4<Float> }
    /// Square for project thumbnails; the printer popover's Plate view asks for 16:9 to fill its box.
    static func render(objects: [SceneObject], supports: [SupportPreviewCache.MeshInstance], lift: Float,
                       width: Int = 512, height: Int = 512, maximumBytes: Int? = ProjectThumbnail.maximumBytes,
                       focused: Bool = false, plate: Bool = true) throws -> Data? {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let library = try device.makeLibrary(source: shader, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "vertexMain")
        descriptor.fragmentFunction = library.makeFunction(name: "fragmentMain")
        descriptor.colorAttachments[0].pixelFormat = .rgba8Unorm_srgb
        descriptor.depthAttachmentPixelFormat = .depth32Float; descriptor.rasterSampleCount = 4
        let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = library.makeFunction(name: "vertexInstanced")
        let instancedPipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        let outputDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb,width: width,height: height,mipmapped: false)
        outputDescriptor.usage = [.renderTarget]; outputDescriptor.storageMode = .shared
        let msaa = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb,width: width,height: height,mipmapped: false)
        msaa.textureType = .type2DMultisample; msaa.sampleCount = 4; msaa.usage = .renderTarget; msaa.storageMode = .private
        let depthDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float,width: width,height: height,mipmapped: false)
        depthDescriptor.textureType = .type2DMultisample; depthDescriptor.sampleCount = 4; depthDescriptor.usage = .renderTarget; depthDescriptor.storageMode = .private
        guard let output = device.makeTexture(descriptor: outputDescriptor), let color = device.makeTexture(descriptor: msaa),
              let depth = device.makeTexture(descriptor: depthDescriptor), let command = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color; pass.colorAttachments[0].resolveTexture = output
        pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0.009,0.009,0.009,1)
        pass.depthAttachment.texture = depth; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.storeAction = .dontCare; pass.depthAttachment.clearDepth = 1
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setRenderPipelineState(pipeline)
        let depthState = MTLDepthStencilDescriptor(); depthState.depthCompareFunction = .lessEqual; depthState.isDepthWriteEnabled = true
        encoder.setDepthStencilState(device.makeDepthStencilState(descriptor: depthState))
        let visible = objects.filter(\.isVisible)
        let x = BuildPlate.size.x/2, y = BuildPlate.size.y/2
        var corners = [SIMD3<Float>(-x,-y,-lift),SIMD3(x,-y,-lift),SIMD3(x,y,-lift),SIMD3(-x,y,-lift)]
        let plateCorners = corners
        if !visible.isEmpty { corners = [] }
        for object in visible {
            let b = object.worldBounds
            for px in [b.minimum.x,b.maximum.x] { for py in [b.minimum.y,b.maximum.y] { for pz in [b.minimum.z,b.maximum.z] { corners.append(SIMD3(px,py,pz)) } } }
        }
        var camera = Camera(); camera.target = Bounds(points: corners).center
        let extent = corners.map { max(abs(simd_dot($0-camera.target,camera.right)),abs(simd_dot($0-camera.target,camera.up))) }.max() ?? 100
        // Project thumbnails keep at least 40 mm in view; a focused picture is framed exactly as the Focus button frames it.
        if focused { camera.frame(Bounds(points: corners), aspect: Float(width) / Float(height)) }
        else { camera.distance = max(40,extent * 1.6) * 1.15 / 0.45 }
        let vp = camera.matrix(aspect: Float(width) / Float(height))
        func uniforms(_ model: simd_float4x4,_ color: SIMD4<Float>,plate: Float = 0) {
            var u = Uniforms(vp: vp,model: model,color: color,plate: SIMD4(plate,0,0,0))
            encoder.setVertexBytes(&u,length: MemoryLayout<Uniforms>.stride,index: 1)
            encoder.setFragmentBytes(&u,length: MemoryLayout<Uniforms>.stride,index: 1)
        }
        if plate {
            let platePoints = [plateCorners[0],plateCorners[1],plateCorners[2],plateCorners[0],plateCorners[2],plateCorners[3]]
            encoder.setVertexBytes(platePoints,length: platePoints.count*MemoryLayout<SIMD3<Float>>.stride,index: 0)
            uniforms(matrix_identity_float4x4,SIMD4(0.0123,0.0123,0.0123,1),plate: 1)
            encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 6)
        }
        var buffers: [UUID:(MTLBuffer,MTLBuffer)] = [:]
        func draw(_ mesh: Mesh,_ model: simd_float4x4,_ color: SIMD4<Float>) throws {
            if buffers[mesh.id] == nil {
                guard let vertices = device.makeBuffer(bytes: mesh.positions,length: mesh.positions.count*MemoryLayout<SIMD3<Float>>.stride),
                      let indices = device.makeBuffer(bytes: mesh.indices,length: mesh.indices.count*4) else { throw ModelError.invalid("Could not allocate project preview.") }
                buffers[mesh.id] = (vertices,indices)
            }
            let (vertices,indices) = buffers[mesh.id]!
            uniforms(model,color); encoder.setVertexBuffer(vertices,offset: 0,index: 0)
            encoder.drawIndexedPrimitives(type: .triangle,indexCount: mesh.indices.count,indexType: .uint32,indexBuffer: indices,indexBufferOffset: 0)
        }
        let modelColor = SIMD4<Float>(0.52,0.62,0.74,1)
        for object in visible { try draw(object.mesh,object.transform.matrix,modelColor) }
        var unitFrustum: (MTLBuffer, MTLBuffer, Int)?
        func ensureUnitFrustum() throws -> (MTLBuffer, MTLBuffer, Int) {
            if let existing = unitFrustum { return existing }
            let sides = 10
            var verts: [SIMD3<Float>] = []
            for z: Float in [0, 1] {
                for k in 0..<sides { let a = Float(k) / Float(sides) * 2 * .pi; verts.append(SIMD3(cos(a), sin(a), z)) }
            }
            let bot = UInt32(verts.count); verts.append(SIMD3(0, 0, 0))
            let top = UInt32(verts.count); verts.append(SIMD3(0, 0, 1))
            var idx: [UInt32] = []
            let topStart = UInt32(sides)
            for k in 0..<UInt32(sides) {
                let n = (k + 1) % UInt32(sides)
                idx += [k, n, topStart + n, k, topStart + n, topStart + k, bot, n, k, top, topStart + k, topStart + n]
            }
            guard let vb = device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<SIMD3<Float>>.stride),
                  let ib = device.makeBuffer(bytes: idx, length: idx.count * 4) else {
                throw ModelError.invalid("Could not allocate project preview.")
            }
            let made = (vb, ib, idx.count); unitFrustum = made; return made
        }
        let supportColor = SIMD4(modelColor.x*0.55,modelColor.y*0.55,modelColor.z*0.55,1)
        for instance in supports {
            let placement = instance.placement.matrix
            if let mesh = instance.mesh {
                encoder.setRenderPipelineState(pipeline)
                try draw(mesh,placement,supportColor)
            }
            if !instance.rods.isEmpty {
                let (vb, ib, count) = try ensureUnitFrustum()
                guard let rb = device.makeBuffer(bytes: instance.rods, length: instance.rods.count * MemoryLayout<SLASupports.Frustum>.stride) else {
                    throw ModelError.invalid("Could not allocate project preview.")
                }
                encoder.setRenderPipelineState(instancedPipeline)
                uniforms(placement, supportColor)
                encoder.setVertexBuffer(vb, offset: 0, index: 0)
                encoder.setVertexBuffer(rb, offset: 0, index: 2)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: count, indexType: .uint32, indexBuffer: ib, indexBufferOffset: 0, instanceCount: instance.rods.count)
                encoder.setRenderPipelineState(pipeline)
            }
        }
        encoder.endEncoding(); command.commit(); command.waitUntilCompleted()
        if let error = command.error { throw error }
        var bytes = [UInt8](repeating: 0,count: width*height*4)
        output.getBytes(&bytes,bytesPerRow: width*4,from: MTLRegionMake2D(0,0,width,height),mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width,height: height,bitsPerComponent: 8,bitsPerPixel: 32,bytesPerRow: width*4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),provider: provider,decode: nil,shouldInterpolate: true,intent: .defaultIntent) else { return nil }
        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(png,UTType.png.identifier as CFString,1,nil) else { return nil }
        CGImageDestinationAddImage(destination,image,nil)
        // The size limit is for thumbnails stored in project files; the Plate view's picture lives in Caches.
        guard CGImageDestinationFinalize(destination), maximumBytes.map({ png.length <= $0 }) ?? true else { return nil }
        return png as Data
    }
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float4x4 vp; float4x4 model; float4 color; float4 plate; };
    struct V { float4 position [[position]]; float3 world; };
    struct Frustum { float4 low; float4 high; };
    vertex V vertexMain(uint id [[vertex_id]],const device float3 *p [[buffer(0)]],constant U &u [[buffer(1)]]) {
        float4 w=u.model*float4(p[id],1); return {u.vp*w,w.xyz};
    }
    vertex V vertexInstanced(uint id [[vertex_id]],uint inst [[instance_id]],
                             const device float3 *unit [[buffer(0)]],constant U &u [[buffer(1)]],
                             const device Frustum *rods [[buffer(2)]]) {
        Frustum f = rods[inst];
        float3 a = f.low.xyz, b = f.high.xyz;
        float3 delta = b - a;
        float len = length(delta);
        float3 axis = len > 1e-6 ? delta / len : float3(0, 0, 1);
        float3 ref = abs(axis.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0);
        float3 side = normalize(cross(axis, ref));
        float3 up = cross(axis, side);
        float3 v = unit[id];
        float r = mix(f.low.w, f.high.w, v.z);
        float3 local = a + axis * (v.z * len) + (side * v.x + up * v.y) * r;
        float4 w = u.model * float4(local, 1);
        return {u.vp * w, w.xyz};
    }
    fragment float4 fragmentMain(V v [[stage_in]],constant U &u [[buffer(1)]]) {
        if (u.plate.x>0) {
            float2 p=v.world.xy/10, fw=max(fwidth(p),float2(0.0001));
            float2 line=abs(fract(p-0.5)-0.5)/fw;
            float grid=1-smoothstep(0.35,1.1,min(line.x,line.y));
            return float4(mix(u.color.rgb,float3(0.085),grid),1);
        }
        float3 n=normalize(cross(dfdx(v.world),dfdy(v.world)));
        float light=0.42+0.58*abs(dot(n,normalize(float3(-0.4,-0.6,1))));
        return float4(u.color.rgb*light,1);
    }
    """
}

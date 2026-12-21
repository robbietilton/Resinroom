import Foundation
import simd

public struct IslandAnalysis: Sendable {
    public let count: Int
    public let mask: [UInt8]
    /// Unattached specks too faint to count (less than one pixel's worth of coverage: a surface grazing pixel edges
    /// for a layer). They aren't reported, but the next layer resting only on them is, so a real tip isn't missed.
    public private(set) var floating: [UInt8] = []
    public struct Region: Sendable {
        public let minX:Int, minY:Int, maxX:Int, maxY:Int, pixels:Int
        public let sampleX:Int, sampleY:Int
    }
    public private(set) var regions:[Region] = []
    /// One exposed pixel per disconnected start, in image coordinates. Several
    /// parts (or several features of one part) can start on the same layer.
    public func locations(in layer: LayerRaster, limit: Int = .max) -> [SIMD2<Double>] {
        regions.prefix(max(0, limit)).map {
            SIMD2((Double($0.sampleX) + 0.5) / Double(layer.width),
                  (Double($0.sampleY) + 0.5) / Double(layer.height))
        }
    }
    /// An island is an 8-connected exposed region with no overlap on the preceding layer (floating specks don't count
    /// as support), holding at least one full pixel's worth of coverage.
    /// This is a raster connectivity check, not a mechanical strength test.
    public static func inspect(_ layer: LayerRaster, previous: LayerRaster?, previousFloating: [UInt8]? = nil,
                               minimumCoverage: Int = 255) throws -> IslandAnalysis {
        let w = layer.width, h = layer.height
        guard w > 0, h > 0, w <= 16384, h <= 16384, layer.pixels.count == w*h,
              previous == nil || (previous!.width == w && previous!.height == h && previous!.pixels.count == w*h) else {
            throw ModelError.invalid("Island analysis requires matching valid layer dimensions.")
        }
        var visited = [UInt8](repeating: 0,count: w*h), mask = visited, floating = visited
        guard let previous else { return IslandAnalysis(count: 0,mask: mask) } // First exposure attaches to the plate.
        let carried = previousFloating?.count == w*h ? previousFloating : nil
        var islands = 0
        var regions:[Region] = []
        var next = 0
        while true {
            try Task.checkCancellation()
            // The next lit pixel no region has reached yet.
            let start = layer.pixels.withUnsafeBufferPointer { lit in visited.withUnsafeBufferPointer { seen -> Int? in
                while next < lit.count { if lit[next] > 0 && seen[next] == 0 { return next }; next += 1 }
                return nil
            } }
            guard let seed = start else { break }
            var queue = [seed], head = 0, attached = false
            visited[seed] = 1
            try layer.pixels.withUnsafeBufferPointer { lit in try visited.withUnsafeMutableBufferPointer { seen in
                try previous.pixels.withUnsafeBufferPointer { below in
                    while head < queue.count {
                        if head.isMultiple(of: 4096) { try Task.checkCancellation() }
                        let i = queue[head]; head += 1
                        if !attached && below[i] > 0 && (carried?[i] ?? 0) == 0 { attached = true }
                        let y = i/w, x = i-y*w
                        for yy in max(0,y-1)...min(h-1,y+1) {
                            for n in (yy*w+max(0,x-1))...(yy*w+min(w-1,x+1)) where lit[n] > 0 && seen[n] == 0 {
                                seen[n] = 1; queue.append(n)
                            }
                        }
                    }
                }
            } }
            if !attached, queue.reduce(0, { $0 + Int(layer.pixels[$1]) }) < minimumCoverage {
                for i in queue { floating[i] = 255 }
            } else if !attached {
                islands += 1
                var x0=w,y0=h,x1=0,y1=0
                for i in queue {
                    mask[i] = 255
                    x0=min(x0,i%w);x1=max(x1,i%w);y0=min(y0,i/w);y1=max(y1,i/w)
                }
                let centerX = Double(x0 + x1) / 2
                let centerY = Double(y0 + y1) / 2
                let representative = queue.min { a, b in
                    let da = pow(Double(a % w) - centerX, 2) + pow(Double(a / w) - centerY, 2)
                    let db = pow(Double(b % w) - centerX, 2) + pow(Double(b / w) - centerY, 2)
                    return da < db
                } ?? seed
                regions.append(Region(minX:x0,minY:y0,maxX:x1,maxY:y1,pixels:queue.count,
                                      sampleX:representative % w,sampleY:representative / w))
            }
        }
        var result = IslandAnalysis(count:islands,mask:mask)
        result.regions = regions; result.floating = floating
        return result
    }
}

public enum PrintEstimate {
    /// Same motion fields as the current exporter; firmware-controlled release/heating may differ.
    public static func seconds(layers: Int, material: MaterialProfile?) -> Double {
        guard layers > 0 else { return 0 }
        let root = material.flatMap { try? JSONSerialization.jsonObject(with: $0.originalPreset) as? [String: Any] }
        let s = root?["slicepara"] as? [String: Any] ?? [:]
        func value(_ key: String, _ fallback: Double) -> Double {
            let v = s[key] as? Double ?? fallback
            return v.isFinite && v >= 0 ? v : fallback
        }
        let bottomCount = min(layers, material?.bottomLayers ?? 1)
        let lift = value("zup_height", 5)
        let motion = lift/max(value("zup_speed",3),0.1) + lift/max(value("zdown_speed",3),0.1)
        let normal = (material?.exposure ?? 2) + value("off_time",2) + motion
        let bottom = (material?.bottomExposure ?? 25) + value("bott_off_time",2) + motion
        return Double(bottomCount)*bottom + Double(layers-bottomCount)*normal
    }
    /// A quick geometry estimate before slicing. Drain holes and overlapping solids are resolved by the slicer.
    public static func modelMillilitres(_ objects: [SceneObject]) throws -> Double {
        // The mesh's local volume is fixed across poses and material changes.
        // Apply the current transform determinant separately for every copy.
        func volume(_ mesh: Mesh) throws -> Double {
            try mesh.volumeIndex.get {
                try enclosedMillimetresCubed(mesh, checkCancellation: { try Task.checkCancellation() })
            }
        }
        var total = 0.0
        for object in objects where object.isVisible {
            try Task.checkCancellation()
            let outer = try volume(object.mesh)
            let inner = try object.innerShell.map(volume) ?? 0
            total += max(0, outer - inner) * Double(abs(simd_determinant(object.transform.matrix))) / 1000
        }
        return total
    }

    /// Source-local coordinates keep the signed tetrahedron sum stable for far-from-origin CAD meshes.
    static func enclosedMillimetresCubed(_ mesh: Mesh, checkCancellation: () throws -> Void) throws -> Double {
        let center = SIMD3<Double>(mesh.bounds.center)
        func vertex(_ i: Int) -> SIMD3<Double> { SIMD3<Double>(mesh.positions[Int(mesh.indices[i])]) - center }
        var sixVolume = 0.0
        for i in stride(from: 0, to: mesh.indices.count, by: 3) {
            if i.isMultiple(of: 12_288) { try checkCancellation() }
            sixVolume += simd_dot(vertex(i), simd_cross(vertex(i + 1), vertex(i + 2)))
        }
        return abs(sixVolume) / 6
    }

    public static func millilitres(_ raster: LayerRaster, pitchX: Double, pitchY: Double, thickness: Double) -> Double {
        raster.coveredPixels*pitchX*pitchY*thickness/1000
    }
    /// Resin is sold by weight, so a printed volume costs its weight at the bottle's price per kilogram.
    public static func cost(millilitres: Double, pricePerKilogram: Double, density: Double = ResinPrices.density) -> Double? {
        guard millilitres.isFinite, millilitres >= 0, pricePerKilogram.isFinite, pricePerKilogram > 0,
              density.isFinite, density > 0 else { return nil }
        return millilitres*density/1000*pricePerKilogram
    }
}

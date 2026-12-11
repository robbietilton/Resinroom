import Foundation
import simd

/// Streaming, bounded-resolution geometric analysis; this is not a calibrated force solver.
/// Only the preceding label image survives. Component ancestry and growth summaries are compact.
struct AdaptiveSupportAnalysis {
    struct Region {
        var z: Double
        var lower, upper, center: SIMD2<Double>
        var area: Double
        var expansion: Double
        /// Area this region has beyond the regions below it.
        var added: Double
        var roots: [Int]
    }
    struct Root {
        var birth: SIMD3<Double>
        var initialArea, peakArea, maxSpan: Double
    }
    let pitch: Double
    let thickness: Double
    let slicer: MeshSlicer
    let hasCups: Bool
    var roots: [Root] = []
    var layers: [[Region]] = []
    var cups: [SuctionCups.Cup] = []
    /// Largest total cross-section of any layer. Peeling that layer off the film loads the supports most.
    var peakLayerArea: Double { layers.map { $0.reduce(0) { $0+$1.area } }.max() ?? 0 }
    /// Largest area added in a single layer: a flat underside or ledge that peels all at once. The point is the middle
    /// of the region that grew most on that layer.
    var largestFlat: (area: Double, point: SIMD3<Double>?) {
        var previous = 0.0, largest = 0.0, point: SIMD3<Double>?
        for layer in layers {
            let area = layer.reduce(0) { $0+$1.area }
            if area-previous > largest {
                largest = area-previous
                point = layer.max { $0.added < $1.added }.map { SIMD3($0.center.x,$0.center.y,$0.z) }
            }
            previous = area
        }
        return (largest,point)
    }

    init(objects: [SceneObject], thickness: Double, includeCups: Bool = true, isCancelled: @Sendable () -> Bool) throws {
        self.thickness = thickness
        pitch = 0.5
        hasCups = includeCups
        let slicer = try MeshSlicer(objects:objects)
        self.slicer = slicer
        let grid = try SupportAnalysisGrid(objects:objects,pitch:pitch)
        guard thickness.isFinite,thickness>0,slicer.height/thickness<=20_000 else { throw ModelError.invalid("Adaptive analysis exceeds its layer budget. Check layer height and model size.") }
        let count = slicer.layerCount(thickness:thickness)
        guard count <= 20_000 else { throw ModelError.invalid("Adaptive analysis exceeds 20,000 layers. Check layer height and model size.") }
        let pitch = pitch
        if includeCups {
            // Looking for trapped resin and tracing how the part grows are separate passes over the same slices, so they run
            // side by side. Trapped resin is measured finer where the footprint allows.
            let cupGrid = (try? SupportAnalysisGrid(objects:objects,pitch:SuctionCups.pitch)) ?? grid
            let found = try Parallel.map(count:2) { step -> Pass in
                step == 0 ? .cups(try SuctionCups.find(slicer:slicer,grid:cupGrid,thickness:thickness,count:count,isCancelled:isCancelled))
                          : .growth(try Self.trace(slicer:slicer,grid:grid,pitch:pitch,thickness:thickness,count:count,isCancelled:isCancelled))
            }
            for pass in found {
                switch pass {
                case .cups(let value): cups = value
                case .growth(let value): roots = value.roots; layers = value.layers
                }
            }
        } else {
            let value = try Self.trace(slicer:slicer,grid:grid,pitch:pitch,thickness:thickness,count:count,isCancelled:isCancelled)
            roots = value.roots; layers = value.layers
        }
    }
    private enum Pass: Sendable { case cups([SuctionCups.Cup]), growth(Growth) }
    private struct Growth: Sendable { var roots: [Root], layers: [[Region]] }
    private static func trace(slicer:MeshSlicer,grid:SupportAnalysisGrid,pitch:Double,thickness:Double,count:Int,
                              isCancelled:@Sendable () -> Bool) throws -> Growth {
        var roots: [Root] = [], layers: [[Region]] = []
        var previous = [Int32](repeating:0,count:grid.width*grid.height)
        var previousRegions: [Region] = []
        var events = 0, ancestryLinks = 0
        // Rasterizing is per layer and runs on every core. Tracing ancestry between layers needs order.
        for batch in Parallel.ranges(count:count,size:32) {
          if isCancelled() || Task.isCancelled { throw CancellationError() }
          let frames = try Parallel.map(count:batch.count) { offset in
              let z = (Double(batch.lowerBound+offset)+0.5)*thickness
              return try grid.components(grid.mask(segments:slicer.segments(at:z)),isCancelled:isCancelled)
          }
          for (offset,components) in frames.enumerated() {
            let z = (Double(batch.lowerBound+offset)+0.5)*thickness
            var current: [Region] = []
            var touched = [Bool](repeating:false,count:previousRegions.count)
            for component in components.regions {
                // Which areas on the layer below this one sits on. Each is noted once, however many pixels touch it, and only
                // then are their starting points gathered.
                var parents: [Int] = []
                for pixel in component.pixels {
                    let label = Int(previous[pixel])
                    if label>0 && !touched[label-1] { touched[label-1] = true;parents.append(label-1) }
                }
                var inherited = Set<Int>()
                for parent in parents { touched[parent] = false;inherited.formUnion(previousRegions[parent].roots) }
                let lower = grid.point(component.minX,component.minY)-SIMD2(repeating:pitch/2)
                let upper = grid.point(component.maxX,component.maxY)+SIMD2(repeating:pitch/2)
                let center = component.pixels.reduce(SIMD2<Double>.zero) { $0+grid.point($1%grid.width,$1/grid.width) }/Double(component.pixels.count)
                let area = Double(component.pixels.count)*pitch*pitch
                if inherited.isEmpty {
                    // Representative must be an exposed pixel, never a centroid inside a hole.
                    let pixel = component.pixels.min {
                        simd_distance_squared(grid.point($0%grid.width,$0/grid.width),center) <
                        simd_distance_squared(grid.point($1%grid.width,$1/grid.width),center)
                    }!
                    let p = grid.point(pixel%grid.width,pixel/grid.width)
                    inherited.insert(roots.count)
                    roots.append(Root(birth:SIMD3(p.x,p.y,z),initialArea:area,peakArea:area,maxSpan:max(upper.x-lower.x,upper.y-lower.y)))
                }
                let rootIDs = inherited.sorted()
                for root in rootIDs {
                    roots[root].peakArea = max(roots[root].peakArea,area)
                    roots[root].maxSpan = max(roots[root].maxSpan,max(upper.x-lower.x,upper.y-lower.y))
                }
                let parentArea=parents.reduce(0.0) { $0+previousRegions[$1].area }
                current.append(Region(z:z,lower:lower,upper:upper,center:center,area:area,
                                      expansion:parentArea>0 ? area/parentArea:1,added:area-parentArea,roots:rootIDs))
            }
            events += current.count
            ancestryLinks += current.reduce(0) { $0+$1.roots.count }
            guard events <= 1_000_000, ancestryLinks <= 2_000_000, roots.count <= 50_000 else { throw ModelError.invalid("Adaptive region analysis is too complex. Split or repair the model.") }
            layers.append(current)
            previous = components.labels; previousRegions = current
          }
        }
        return Growth(roots:roots,layers:layers)
    }
    func demand(at p: SIMD3<Double>) -> (peakArea: Double, growth: Double, early: Bool) {
        let index = min(layers.count-1,max(0,Int((p.z/thickness).rounded(.down))))
        guard !layers.isEmpty else { return (0,1,false) }
        // A surface contact may lie exactly on the beginning of a layer/region.
        for layer in index...min(index+2,layers.count-1) {
            if let region = layers[layer].filter({
                p.x >= $0.lower.x-pitch && p.x <= $0.upper.x+pitch && p.y >= $0.lower.y-pitch && p.y <= $0.upper.y+pitch
            }).min(by:{ simd_distance_squared($0.center,SIMD2(p.x,p.y)) < simd_distance_squared($1.center,SIMD2(p.x,p.y)) }) {
                let peak = region.roots.map { roots[$0].peakArea }.max() ?? region.area
                let early = region.roots.contains { p.z-roots[$0].birth.z < min(8,max(2,roots[$0].maxSpan*0.08)) }
                return (peak,max(region.expansion,peak/max(region.area,pitch*pitch)),early || region.expansion>1.5)
            }
        }
        return (0,1,false)
    }
}

/// Cropped world-space raster used for analysis only; export always uses its actual printer raster.
struct SupportAnalysisGrid {
    struct Component { var pixels: [Int]; var minX, minY, maxX, maxY: Int }
    let origin: SIMD2<Double>
    let pitch: Double
    let width, height: Int
    init(objects:[SceneObject],pitch:Double,padding:Double=0) throws {
        let b = Bounds(points:objects.flatMap { [$0.worldBounds.minimum,$0.worldBounds.maximum] })
        self.pitch = pitch
        let border=max(pitch,padding)
        origin = SIMD2(Double(b.minimum.x)-border,Double(b.minimum.y)-border)
        width = max(3,Int(((Double(b.size.x)+2*border)/pitch).rounded(.up))+1)
        height = max(3,Int(((Double(b.size.y)+2*border)/pitch).rounded(.up))+1)
        guard width<=4096,height<=4096,width*height<=1_000_000 else { throw ModelError.invalid("Adaptive support footprint is too large. Check the model units.") }
    }
    init(center:SIMD2<Double>,halfSize:Double,pitch:Double) {
        self.pitch=pitch
        origin=SIMD2(floor((center.x-halfSize)/pitch)*pitch,floor((center.y-halfSize)/pitch)*pitch)
        width=Int(ceil(2*halfSize/pitch))+2;height=width
    }
    func point(_ x:Int,_ y:Int) -> SIMD2<Double> { origin+SIMD2(Double(x)+0.5,Double(y)+0.5)*pitch }
    func mask(segments:[MeshSlicer.Segment],discs:[MeshSlicer.Disc] = []) -> [UInt8] {
        var crossings = [[(x:Double,winding:Int)]](repeating:[],count:height)
        var extra = [[(Double,Double)]](repeating:[],count:height)
        var discCuts = [[(Double,Double)]](repeating:[],count:discs.contains(where:\.cuts) ? height : 0)
        var feet = [[(Double,Double)]](repeating:[],count:discs.contains(where: { $0.foot && !$0.cuts }) ? height : 0)
        func rows(_ lo:Double,_ hi:Double) -> Range<Int> {
            let first = max(0,min(height,Int(ceil((lo-origin.y)/pitch-0.5))))
            let last = max(first,min(height,Int(ceil((hi-origin.y)/pitch-0.5))))
            return first..<last
        }
        for s in segments where abs(s.p.y-s.q.y)>1e-12 {
            for row in rows(min(s.p.y,s.q.y),max(s.p.y,s.q.y)) {
                let y = point(0,row).y
                let x = s.p.x+(s.q.x-s.p.x)*(y-s.p.y)/(s.q.y-s.p.y)
                crossings[row].append((x,s.weight))
            }
        }
        for d in discs where d.r > 0 {
            for row in rows(d.y-d.r,d.y+d.r) {
                if let span = d.span(at: point(0,row).y) {
                    if d.cuts { discCuts[row].append(span) }
                    else if d.foot { feet[row].append(span) }
                    else { extra[row].append(span) }
                }
            }
        }
        var result = [UInt8](repeating:0,count:width*height)
        for row in 0..<height {
            var supportSpans = MeshSlicer.union(extra[row])
            if !discCuts.isEmpty && !discCuts[row].isEmpty {
                supportSpans = MeshSlicer.subtract(supportSpans, removing: MeshSlicer.union(discCuts[row]))
            }
            if !feet.isEmpty && !feet[row].isEmpty {
                supportSpans = MeshSlicer.union(supportSpans + feet[row])
            }
            for (lo,hi) in MeshSlicer.union(MeshSlicer.spans(crossings[row])+supportSpans) {
                let first = max(0,min(width,Int(ceil((lo-origin.x)/pitch-0.5))))
                let last = max(first,min(width,Int(ceil((hi-origin.x)/pitch-0.5))))
                for col in first..<last { result[row*width+col] = 1 }
            }
        }
        return result
    }
    func components(_ mask:[UInt8],isCancelled:@Sendable () -> Bool) throws -> (labels:[Int32],regions:[Component]) {
        let w = width, h = height, count = mask.count
        var labels = [Int32](repeating:0,count:count), regions:[Component] = []
        try mask.withUnsafeBufferPointer { mBuf in
            try labels.withUnsafeMutableBufferPointer { lBuf in
                guard let m = mBuf.baseAddress, let l = lBuf.baseAddress else { return }
                var seed = 0
                for sy in 0..<h {
                    for sx in 0..<w {
                        if m[seed] > 0 && l[seed] == 0 {
                            let label = Int32(regions.count + 1)
                            var queue = [seed], ys = [sy], xs = [sx]
                            queue.reserveCapacity(64); ys.reserveCapacity(64); xs.reserveCapacity(64)
                            var head = 0, x0 = sx, y0 = sy, x1 = sx, y1 = sy
                            l[seed] = label
                            while head < queue.count {
                                if head.isMultiple(of: 4096), isCancelled() || Task.isCancelled { throw CancellationError() }
                                let x = xs[head], y = ys[head]
                                head += 1
                                if x < x0 { x0 = x } else if x > x1 { x1 = x }
                                if y < y0 { y0 = y } else if y > y1 { y1 = y }
                                let yLo = y > 0 ? y - 1 : 0, yHi = y + 1 < h ? y + 1 : h - 1
                                let xLo = x > 0 ? x - 1 : 0, xHi = x + 1 < w ? x + 1 : w - 1
                                var yy = yLo
                                while yy <= yHi {
                                    let row = yy * w
                                    var xx = xLo
                                    while xx <= xHi {
                                        let q = row + xx
                                        if m[q] > 0 && l[q] == 0 {
                                            l[q] = label
                                            queue.append(q); xs.append(xx); ys.append(yy)
                                        }
                                        xx += 1
                                    }
                                    yy += 1
                                }
                            }
                            regions.append(Component(pixels: queue, minX: x0, minY: y0, maxX: x1, maxY: y1))
                        }
                        seed += 1
                    }
                }
            }
        }
        return (labels, regions)
    }

    /// Labels voids (`solidMask[i] == 0`) for suction-cup detection: all 8-connected border-reachable outside air
    /// gets `label = 1` via a fast horizontal scanline flood fill (no pixel array allocated), while only enclosed
    /// interior voids are collected into `regions` with labels `2, 3, ...` (`regions[label - 2]`).
    func voidComponents(_ solidMask: [UInt8], isCancelled: @Sendable () -> Bool) throws -> (labels: [Int32], regions: [Component]) {
        let w = width, h = height, count = solidMask.count
        var labels = [Int32](repeating: 0, count: count), regions: [Component] = []
        guard w > 0, h > 0 else { return (labels, regions) }
        try solidMask.withUnsafeBufferPointer { mBuf in
            try labels.withUnsafeMutableBufferPointer { lBuf in
                guard let m = mBuf.baseAddress, let l = lBuf.baseAddress else { return }
                var spans: [(Int, Int, Int)] = []
                spans.reserveCapacity(256)
                func floodBorderSeed(_ sx: Int, _ sy: Int) {
                    let row = sy * w
                    guard m[row + sx] == 0 && l[row + sx] == 0 else { return }
                    var rl = sx, rr = sx
                    while rl > 0 && m[row + rl - 1] == 0 && l[row + rl - 1] == 0 { rl -= 1 }
                    while rr + 1 < w && m[row + rr + 1] == 0 && l[row + rr + 1] == 0 { rr += 1 }
                    var k = rl
                    while k <= rr { l[row + k] = 1; k += 1 }
                    let nL = rl > 0 ? rl - 1 : 0, nR = rr + 1 < w ? rr + 1 : w - 1
                    if sy > 0 { spans.append((sy - 1, nL, nR)) }
                    if sy + 1 < h { spans.append((sy + 1, nL, nR)) }
                    while let (y, x0, x1) = spans.popLast() {
                        let r = y * w
                        var x = x0
                        while x <= x1 {
                            if m[r + x] == 0 && l[r + x] == 0 {
                                var a = x, b = x
                                while a > 0 && m[r + a - 1] == 0 && l[r + a - 1] == 0 { a -= 1 }
                                while b + 1 < w && m[r + b + 1] == 0 && l[r + b + 1] == 0 { b += 1 }
                                var j = a
                                while j <= b { l[r + j] = 1; j += 1 }
                                let pL = a > 0 ? a - 1 : 0, pR = b + 1 < w ? b + 1 : w - 1
                                if y > 0 { spans.append((y - 1, pL, pR)) }
                                if y + 1 < h { spans.append((y + 1, pL, pR)) }
                                x = b + 1
                            } else {
                                x += 1
                            }
                        }
                    }
                }
                for x in 0..<w {
                    floodBorderSeed(x, 0)
                    if h > 1 { floodBorderSeed(x, h - 1) }
                }
                if h > 2 {
                    for y in 1..<(h - 1) {
                        floodBorderSeed(0, y)
                        if w > 1 { floodBorderSeed(w - 1, y) }
                    }
                }
                if isCancelled() || Task.isCancelled { throw CancellationError() }
                // Any remaining unlabeled void pixel is strictly interior (enclosed).
                if h > 2 && w > 2 {
                    for sy in 1..<(h - 1) {
                        let row = sy * w
                        for sx in 1..<(w - 1) {
                            let seed = row + sx
                            if m[seed] == 0 && l[seed] == 0 {
                                let label = Int32(regions.count + 2)
                                var queue = [seed], xs = [sx], ys = [sy]
                                queue.reserveCapacity(64); xs.reserveCapacity(64); ys.reserveCapacity(64)
                                var head = 0, x0 = sx, y0 = sy, x1 = sx, y1 = sy
                                l[seed] = label
                                while head < queue.count {
                                    if head.isMultiple(of: 4096), isCancelled() || Task.isCancelled { throw CancellationError() }
                                    let x = xs[head], y = ys[head]
                                    head += 1
                                    if x < x0 { x0 = x } else if x > x1 { x1 = x }
                                    if y < y0 { y0 = y } else if y > y1 { y1 = y }
                                    let yLo = y > 0 ? y - 1 : 0, yHi = y + 1 < h ? y + 1 : h - 1
                                    let xLo = x > 0 ? x - 1 : 0, xHi = x + 1 < w ? x + 1 : w - 1
                                    var yy = yLo
                                    while yy <= yHi {
                                        let rr = yy * w
                                        var xx = xLo
                                        while xx <= xHi {
                                            let q = rr + xx
                                            if m[q] == 0 && l[q] == 0 {
                                                l[q] = label
                                                queue.append(q); xs.append(xx); ys.append(yy)
                                            }
                                            xx += 1
                                        }
                                        yy += 1
                                    }
                                }
                                regions.append(Component(pixels: queue, minX: x0, minY: y0, maxX: x1, maxY: y1))
                            }
                        }
                    }
                }
            }
        }
        return (labels, regions)
    }
}

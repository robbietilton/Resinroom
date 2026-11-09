import Foundation
import CoreGraphics
import simd

/// Shared tapered pad layout. Preview lofts each merged boundary; slicing transforms
/// the same component's analytic discs at each height. No perforations are added.
enum SupportRaft {
    struct Edge: Sendable {
        let a, b: SIMD2<Double>
        func x(_ y: Double) -> Double { a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y) }
    }
    struct Piece: Sendable {
        let centers: [SIMD2<Double>]
        let edges: [Edge]
        let pivot: SIMD2<Double>
        let bottomScale: Double
        let area: Double
    }
    struct Layout: Sendable {
        let pieces: [Piece]
        let radius: Double
        let height: Double
        var volume: Double {
            pieces.reduce(0) { $0+$1.area*height*(1+$1.bottomScale+$1.bottomScale*$1.bottomScale)/3 }
        }
        func discs(at z: Double) -> [MeshSlicer.Disc] {
            let t = max(0,min(1,z/height))
            return pieces.flatMap { piece in
                let scale = piece.bottomScale+(1-piece.bottomScale)*t
                return piece.centers.map {
                    let p = piece.pivot+($0-piece.pivot)*scale
                    return MeshSlicer.Disc(x: p.x,y: p.y,r: radius*scale)
                }
            }
        }
        func mesh(bottom: Double) throws -> Mesh? {
            var positions: [SIMD3<Float>] = [], indices: [UInt32] = []
            for piece in pieces {
                try Task.checkCancellation()
                let mesh = try SupportRaft.extrude(piece.edges,bottom: bottom,top: bottom+height,pivot: piece.pivot,bottomScale: piece.bottomScale)
                let offset = UInt32(positions.count)
                positions += mesh.positions; indices += mesh.indices.map { $0+offset }
            }
            return positions.isEmpty ? nil : try Mesh(positions: positions,indices: indices)
        }
    }
    /// Group touching pad circles using a spatial hash. Each disconnected pad gets its own
    /// taper center, so remote parts never pull each other's raft footprint sideways.
    static func layout(centers: [SIMD2<Double>],radius: Double,height: Double,pillarRadius: Double,beveled: Bool,
                       isCancelled: @Sendable () -> Bool = { false }) throws -> Layout {
        let points = Set(bridged(centers,radius: radius)).sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        var parent = Array(points.indices), cells: [SIMD2<Int>: [Int]] = [:]
        func root(_ index: Int) -> Int {
            var i = index
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        let diameter = radius*2
        for (i,p) in points.enumerated() {
            if isCancelled() || Task.isCancelled { throw CancellationError() }
            let cell = SIMD2(Int(floor(p.x/diameter)),Int(floor(p.y/diameter)))
            for dx in -1...1 { for dy in -1...1 {
                for j in cells[cell &+ SIMD2(dx,dy)] ?? [] where simd_distance_squared(p,points[j]) < diameter*diameter {
                    let a = root(i), b = root(j); if a != b { parent[max(a,b)] = min(a,b) }
                }
            } }
            cells[cell,default: []].append(i)
        }
        var groups: [Int:[SIMD2<Double>]] = [:]
        for i in points.indices { groups[root(i),default: []].append(points[i]) }
        var pieces: [Piece] = []
        for key in groups.keys.sorted() {
            if isCancelled() || Task.isCancelled { throw CancellationError() }
            var centers = closingHoles(smoothed(groups[key]!,radius: radius,isCancelled: isCancelled),radius: radius)
            let low = centers.reduce(centers[0],simd_min)-SIMD2(repeating: radius)
            let high = centers.reduce(centers[0],simd_max)+SIMD2(repeating: radius)
            let pivot = (low+high)/2, extent = max((high.x-low.x)/2,(high.y-low.y)/2)
            // Gentle outward flare, capped at 0.6 mm per side, and a broad footing under
            // each stem. Cap the contraction at 20% for tiny/disconnected pads.
            let inset = beveled ? max(0,min(0.6,height*0.6,(radius-pillarRadius-0.4)/sqrt(2))) : 0
            let scale = max(0.8,1-inset/extent)
            var edges = try boundary(centers: centers,radius: radius,sides: 32)
            // Pinholes too small for the grid in closingHoles still show in the exact outline. The pad is one solid slab.
            for _ in 0..<8 {
                let holes = innerLoopCentres(edges)
                if holes.isEmpty { break }
                centers += holes
                edges = try boundary(centers: centers,radius: radius,sides: 32)
            }
            let area = abs(edges.reduce(0) { $0+$1.a.x*$1.b.y-$1.b.x*$1.a.y })/2
            pieces.append(Piece(centers: centers,edges: edges,pivot: pivot,bottomScale: scale,area: area))
        }
        return Layout(pieces: pieces,radius: radius,height: height)
    }
    /// Evens out the pad's edge so a scraper meets one continuous line, not a row of scallops. Outer neighbours are joined
    /// by straight rows of discs: two centres are on the outline when a circle of radius `alpha` through them has no other
    /// centre inside. The outline follows the part, cutting across only notches narrower than twice `alpha`.
    static func smoothed(_ centers: [SIMD2<Double>],radius: Double,alpha: Double = 12,
                         isCancelled: @Sendable () -> Bool = { false }) -> [SIMD2<Double>] {
        let points = Set(centers).sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard points.count > 1, radius > 0, alpha > 0 else { return points }
        let reach = alpha*2
        var cells: [SIMD2<Int>: [Int]] = [:]
        func cell(_ p: SIMD2<Double>) -> SIMD2<Int> { SIMD2(Int(floor(p.x/reach)),Int(floor(p.y/reach))) }
        for (i,p) in points.enumerated() { cells[cell(p),default: []].append(i) }
        var added: [SIMD2<Double>] = []
        for (i,p) in points.enumerated() {
            if isCancelled() || Task.isCancelled { return points }
            let home = cell(p)
            var near: [Int] = []
            for dx in -1...1 { for dy in -1...1 {
                near += (cells[home &+ SIMD2(dx,dy)] ?? []).filter { $0 != i && simd_distance(p,points[$0]) <= reach }
            } }
            for j in near where j > i {
                let q = points[j], chord = q-p, length = simd_length(chord)
                guard length > radius*0.15 else { continue } // Discs this close already make a smooth edge.
                let middle = (p+q)/2, height = sqrt(max(alpha*alpha-length*length/4,0))
                let normal = SIMD2(-chord.y,chord.x)/length
                let open = [middle+normal*height,middle-normal*height].contains { centre in
                    !near.contains { $0 != j && simd_distance(points[$0],centre) < alpha-1e-6 }
                }
                guard open else { continue }
                let steps = Int(ceil(length/(radius*0.15))) // Close enough that the row reads as a straight line.
                for k in 1..<steps { added.append(p+chord*(Double(k)/Double(steps))) }
            }
        }
        return points+added
    }
    /// The middle of every closed loop in an outline except the largest, which is the outside edge.
    static func innerLoopCentres(_ edges: [Edge]) -> [SIMD2<Double>] {
        var loops: [[Edge]] = [[]]
        for edge in edges {
            if let last = loops[loops.count-1].last, simd_distance(last.b,edge.a) > 1e-6 { loops.append([]) }
            loops[loops.count-1].append(edge)
        }
        func area(_ loop: [Edge]) -> Double { abs(loop.reduce(0) { $0+$1.a.x*$1.b.y-$1.b.x*$1.a.y })/2 }
        guard loops.count > 1, let outer = loops.indices.max(by: { area(loops[$0]) < area(loops[$1]) }) else { return [] }
        return loops.indices.filter { $0 != outer }.map { i in
            loops[i].reduce(SIMD2<Double>.zero) { $0+$1.a }/Double(loops[i].count)
        }
    }
    /// Shafts can stand further apart than one pad disc reaches, notably shared trunks. Separate small feet hold the
    /// plate less well and can tip during peeling, so nearby pieces are joined into one slab by a row of discs along
    /// the shortest links between them. Pieces further apart than `reach` diameters stay separate.
    static func bridged(_ centers: [SIMD2<Double>], radius: Double, reach: Double = 4) -> [SIMD2<Double>] {
        let points = Set(centers).sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard points.count > 1, radius > 0 else { return points }
        var parent = Array(points.indices)
        func root(_ index: Int) -> Int {
            var i = index
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        let diameter = radius*2, longest = diameter*reach
        var cells: [SIMD2<Int>: [Int]] = [:]
        for (i,p) in points.enumerated() { cells[SIMD2(Int(floor(p.x/longest)),Int(floor(p.y/longest))),default: []].append(i) }
        var links: [(Double,Int,Int)] = []
        for (i,p) in points.enumerated() {
            let cell = SIMD2(Int(floor(p.x/longest)),Int(floor(p.y/longest)))
            for dx in -1...1 { for dy in -1...1 {
                for j in cells[cell &+ SIMD2(dx,dy)] ?? [] where j > i {
                    let d = simd_distance(p,points[j])
                    if d < longest { links.append((d,i,j)) }
                }
            } }
        }
        // Overlapping discs are one piece; the shortest remaining links join pieces, like a spanning tree.
        links.sort { ($0.0,$0.1,$0.2) < ($1.0,$1.1,$1.2) }
        var added: [SIMD2<Double>] = []
        for (d,i,j) in links {
            let a = root(i), b = root(j)
            guard a != b else { continue }
            parent[max(a,b)] = min(a,b)
            // Discs that only just touch meet at a thin neck, which is weak, so those get a bridge too.
            guard d >= diameter*0.75 else { continue }
            let steps = Int(ceil(d/(radius*0.8)))
            for k in 1..<steps { added.append(points[i]+(points[j]-points[i])*(Double(k)/Double(steps))) }
        }
        return points+added
    }
    /// Irregular contact spacing can leave small enclosed gaps between pad discs. Add a disc over each one so
    /// the pad is a solid slab. Gaps open to the outside are left alone: they're part of the pad's outline.
    static func closingHoles(_ centers: [SIMD2<Double>],radius: Double) -> [SIMD2<Double>] {
        var centers = centers
        let pitch = max(radius/8,0.1)
        for _ in 0..<8 {
            let low = centers.reduce(centers[0],simd_min)-SIMD2(repeating: radius+pitch)
            let high = centers.reduce(centers[0],simd_max)+SIMD2(repeating: radius+pitch)
            let width = Int(ceil((high.x-low.x)/pitch))+1, height = Int(ceil((high.y-low.y)/pitch))+1
            guard width*height <= 4_000_000 else { return centers }
            func point(_ x: Int,_ y: Int) -> SIMD2<Double> { low+SIMD2(Double(x),Double(y))*pitch }
            var state = [UInt8](repeating: 0,count: width*height) // 0 uncovered, 1 covered, 2 reachable from outside.
            let reach = Int(ceil(radius/pitch))
            for c in centers {
                let cx = Int((c.x-low.x)/pitch), cy = Int((c.y-low.y)/pitch)
                for y in max(0,cy-reach)...min(height-1,cy+reach) { for x in max(0,cx-reach)...min(width-1,cx+reach)
                where simd_distance_squared(point(x,y),c) <= radius*radius { state[y*width+x] = 1 } }
            }
            var stack = [0]; state[0] = 2
            while let i = stack.popLast() {
                let x = i%width, y = i/width
                for (nx,ny) in [(x-1,y),(x+1,y),(x,y-1),(x,y+1)] where nx>=0 && ny>=0 && nx<width && ny<height && state[ny*width+nx] == 0 {
                    state[ny*width+nx] = 2; stack.append(ny*width+nx)
                }
            }
            // Fill one enclosed gap per pass from its centre, then re-check.
            var added = false
            for seed in state.indices where state[seed] == 0 {
                var gap = [seed], head = 0; state[seed] = 3
                while head < gap.count {
                    let i = gap[head], x = i%width, y = i/width; head += 1
                    for (nx,ny) in [(x-1,y),(x+1,y),(x,y-1),(x,y+1)] where nx>=0 && ny>=0 && nx<width && ny<height && state[ny*width+nx] == 0 {
                        state[ny*width+nx] = 3; gap.append(ny*width+nx)
                    }
                }
                let middle = gap.reduce(SIMD2<Double>.zero) { $0+point($1%width,$1/width) }/Double(gap.count)
                centers.append(middle); added = true
            }
            if !added { break }
        }
        return centers
    }
    static func mesh(centers: [SIMD2<Double>], radius: Double, bottom: Double, top: Double, sides: Int) throws -> Mesh? {
        guard !centers.isEmpty else { return nil }
        return try extrude(boundary(centers: centers,radius: radius,sides: sides),bottom: bottom,top: top,pivot: .zero,bottomScale: 1)
    }
    private static func boundary(centers: [SIMD2<Double>],radius: Double,sides: Int) throws -> [Edge] {
        let path = CGMutablePath()
        for c in Set(centers) {
            for k in 0..<sides {
                let angle = Double(k)*2*Double.pi/Double(sides)
                let p = CGPoint(x: c.x+radius*cos(angle),y: c.y+radius*sin(angle))
                if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
        }
        let union = path.normalized(using: .winding)
        var edges: [Edge] = [], start = SIMD2<Double>.zero, previous = start
        var unexpectedCurve = false
        union.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint:
                start = SIMD2(Double(e.points[0].x),Double(e.points[0].y)); previous = start
            case .addLineToPoint:
                let next = SIMD2(Double(e.points[0].x),Double(e.points[0].y))
                if simd_length_squared(next-previous) > 1e-16 { edges.append(Edge(a: previous,b: next)) }
                previous = next
            case .closeSubpath:
                if simd_length_squared(start-previous) > 1e-16 { edges.append(Edge(a: previous,b: start)) }
                previous = start
            default: unexpectedCurve = true
            }
        }
        guard !unexpectedCurve, !edges.isEmpty else { throw ModelError.invalid("Invalid raft union boundary.") }
        return edges
    }
    private static func extrude(_ edges: [Edge],bottom: Double,top: Double,pivot: SIMD2<Double>,bottomScale: Double) throws -> Mesh {
        func bottomPoint(_ p: SIMD2<Double>) -> SIMD3<Double> {
            let point = pivot+(p-pivot)*bottomScale
            return SIMD3(point.x,point.y,bottom)
        }
        var points: [SIMD3<Float>] = [], indices: [UInt32] = []
        func triangle(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>) {
            let aa = SIMD3<Float>(a), bb = SIMD3<Float>(b), cc = SIMD3<Float>(c)
            guard simd_length_squared(simd_cross(bb-aa,cc-aa)) > 1e-16 else { return }
            let base = UInt32(points.count)
            points += [aa,bb,cc]; indices += [base,base+1,base+2]
        }
        // Boundary extrusion has no internal pad walls.
        for edge in edges {
            let a = bottomPoint(edge.a), b = bottomPoint(edge.b)
            let c = SIMD3(edge.b.x,edge.b.y,top), d = SIMD3(edge.a.x,edge.a.y,top)
            triangle(a,b,c); triangle(a,c,d)
        }
        // Non-overlapping trapezoids cover caps, including holes and disconnected components.
        // Every vertex/intersection is a band boundary, so crossing order is constant within a band.
        let ys = Set(edges.flatMap { [$0.a.y,$0.b.y] }).sorted()
        for (low,high) in zip(ys,ys.dropFirst()) where high-low > 1e-9 {
            let mid = (low+high)/2
            let active = edges.filter { min($0.a.y,$0.b.y) <= mid && max($0.a.y,$0.b.y) > mid }
                .sorted { $0.x(mid) < $1.x(mid) }
            var winding = 0
            var left: Edge?
            for edge in active {
                let before = winding; winding += edge.b.y > edge.a.y ? 1 : -1
                if before == 0 && winding != 0 { left = edge }
                if before != 0 && winding == 0, let l = left {
                    let a = SIMD3(l.x(low),low,top), b = SIMD3(edge.x(low),low,top)
                    let c = SIMD3(edge.x(high),high,top), d = SIMD3(l.x(high),high,top)
                    triangle(a,b,c); triangle(a,c,d)
                    triangle(bottomPoint(SIMD2(a.x,a.y)),bottomPoint(SIMD2(c.x,c.y)),bottomPoint(SIMD2(b.x,b.y)))
                    triangle(bottomPoint(SIMD2(a.x,a.y)),bottomPoint(SIMD2(d.x,d.y)),bottomPoint(SIMD2(c.x,c.y)))
                }
            }
        }
        return try Mesh(positions: points,indices: indices)
    }
}

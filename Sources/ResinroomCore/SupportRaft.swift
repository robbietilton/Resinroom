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
        let points = Set(centers).sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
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
            let centers = groups[key]!
            let low = centers.reduce(centers[0],simd_min)-SIMD2(repeating: radius)
            let high = centers.reduce(centers[0],simd_max)+SIMD2(repeating: radius)
            let pivot = (low+high)/2, extent = max((high.x-low.x)/2,(high.y-low.y)/2)
            // Gentle outward flare, capped at 0.6 mm per side, and a broad footing under
            // each stem. Cap the contraction at 20% for tiny/disconnected pads.
            let inset = beveled ? max(0,min(0.6,height*0.6,(radius-pillarRadius-0.4)/sqrt(2))) : 0
            let scale = max(0.8,1-inset/extent)
            let edges = try boundary(centers: centers,radius: radius,sides: 32)
            let area = abs(edges.reduce(0) { $0+$1.a.x*$1.b.y-$1.b.x*$1.a.y })/2
            pieces.append(Piece(centers: centers,edges: edges,pivot: pivot,bottomScale: scale,area: area))
        }
        return Layout(pieces: pieces,radius: radius,height: height)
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

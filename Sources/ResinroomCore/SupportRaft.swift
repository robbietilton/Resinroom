import Foundation
import CoreGraphics
import simd

/// Preview-only extrusion of the unioned polygonal pad footprint.
/// Printing continues to use the analytic disc union in MeshSlicer.
enum SupportRaft {
    struct Edge {
        let a, b: SIMD2<Double>
        func x(_ y: Double) -> Double { a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y) }
    }
    static func mesh(centers: [SIMD2<Double>], radius: Double, bottom: Double, top: Double, sides: Int) throws -> Mesh? {
        guard !centers.isEmpty else { return nil }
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
        var points: [SIMD3<Float>] = [], indices: [UInt32] = []
        func triangle(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>) {
            let aa = SIMD3<Float>(a), bb = SIMD3<Float>(b), cc = SIMD3<Float>(c)
            guard simd_length_squared(simd_cross(bb-aa,cc-aa)) > 1e-16 else { return }
            let base = UInt32(points.count)
            points += [aa,bb,cc]; indices += [base,base+1,base+2]
        }
        // Boundary extrusion has no internal pad walls.
        for edge in edges {
            let a = SIMD3(edge.a.x,edge.a.y,bottom), b = SIMD3(edge.b.x,edge.b.y,bottom)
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
                    triangle(SIMD3(a.x,a.y,bottom),SIMD3(c.x,c.y,bottom),SIMD3(b.x,b.y,bottom))
                    triangle(SIMD3(a.x,a.y,bottom),SIMD3(d.x,d.y,bottom),SIMD3(c.x,c.y,bottom))
                }
            }
        }
        return try Mesh(positions: points,indices: indices)
    }
}

import Foundation

/// Nearby free placement when possible; otherwise a small visible overlap for manual arrangement.
/// Uses conservative XY bounding boxes, preserving the selection's relative transforms.
public enum SceneDuplicator {
    private struct Rect {
        var x0, y0, x1, y1: Double
        init(_ b: Bounds,padding: Double) {
            x0 = Double(b.minimum.x)-padding; y0 = Double(b.minimum.y)-padding
            x1 = Double(b.maximum.x)+padding; y1 = Double(b.maximum.y)+padding
        }
    }
    public static func copies(of selection: Set<UUID>,in objects: [SceneObject],
                              spacing: Float = 5,margin: Float = 3,padding: Float = 0,lift: Float = 0) throws -> [SceneObject] {
        let source = objects.filter { selection.contains($0.id) }
        guard !source.isEmpty else { return [] }
        guard objects.count+source.count <= 512 else { throw ModelError.invalid("This placement tool supports up to 512 parts.") }
        guard [spacing,margin,padding,lift].allSatisfy({ $0.isFinite && $0 >= 0 }),
              objects.allSatisfy({ $0.transform.isValid }) else {
            throw ModelError.invalid("Duplication needs valid transforms and nonnegative spacing, margins, support clearance and lift.")
        }
        func duplicates(offset:SIMD3<Float> = .zero) -> [SceneObject] {
            source.map { original in
                var copy = original
                copy.id = UUID(); copy.name += " copy"; copy.transform.position += offset
                return copy
            }
        }
        let boxes = source.map(\.worldBounds)
        let group = Bounds(points: boxes.flatMap { [$0.minimum,$0.maximum] })
        func overlappingCopies() -> [SceneObject] {
            // Search the available physical XY range in every direction. Dense sampling
            // in tight clearances keeps repeated copies from bouncing between two corners.
            func offsets(_ low:Float,_ high:Float,_ half:Float) -> [Float] {
                let lo = -half-low, hi = half-high
                guard lo <= hi, lo <= 0, hi >= 0 else { return [0] }
                let count = max(1,min(32,Int(ceil((hi-lo)/min(5,max((hi-lo)/16,0.1))))))
                var values:[Float] = [0,lo,hi,max(lo,-5),min(hi,5)]
                for i in 0...count { values.append(lo+(hi-lo)*Float(i)/Float(count)) }
                return Set(values).sorted()
            }
            let occupied = objects.filter(\.isVisible).map { object in
                (object.mesh.id,object.worldBounds.center)
            }
            let centers = zip(source,boxes).map { ($0.mesh.id,$1.center) }
            var best:(offset:SIMD3<Float>,coincident:Bool,score:Float)?
            for x in offsets(group.minimum.x,group.maximum.x,BuildPlate.size.x/2) {
                for y in offsets(group.minimum.y,group.maximum.y,BuildPlate.size.y/2) {
                    let delta = SIMD3<Float>(x,y,0), distance = x*x+y*y
                    guard distance>0.000001 else { continue }
                    var nearest = Float.infinity
                    for (mesh,center) in centers {
                        let next = center+delta
                        for (otherMesh,otherCenter) in occupied where mesh == otherMesh && abs(next.z-otherCenter.z)<0.01 {
                            nearest = min(nearest,hypot(next.x-otherCenter.x,next.y-otherCenter.y))
                        }
                    }
                    let coincident = nearest<0.05
                    let crowding = max(0,2-nearest)
                    let score = distance+40*crowding*crowding
                    if let b = best {
                        if coincident && !b.coincident { continue }
                        if coincident == b.coincident && score>=b.score-0.00001 { continue }
                    }
                    best = (delta,coincident,score)
                }
            }
            return duplicates(offset:best?.offset ?? .zero)
        }
        guard boxes.allSatisfy({ $0.minimum.z >= -0.001 && $0.maximum.z+lift <= BuildPlate.size.z+0.001 }) else {
            return overlappingCopies()
        }
        let envelope = Rect(group,padding: Double(padding))
        let halfWidth = (envelope.x1-envelope.x0)/2, halfHeight = (envelope.y1-envelope.y0)/2
        let originalX = (envelope.x0+envelope.x1)/2, originalY = (envelope.y0+envelope.y1)/2
        let minX = -Double(BuildPlate.size.x)/2+Double(margin)+halfWidth
        let maxX = Double(BuildPlate.size.x)/2-Double(margin)-halfWidth
        let minY = -Double(BuildPlate.size.y)/2+Double(margin)+halfHeight
        let maxY = Double(BuildPlate.size.y)/2-Double(margin)-halfHeight
        guard minX <= maxX, minY <= maxY else { return overlappingCopies() }
        let occupied = objects.filter(\.isVisible).map { Rect($0.worldBounds,padding: Double(padding)) }
        // Forbidden center rectangles; the extra micron avoids Float roundoff reducing the gap.
        let gap = Double(spacing)+0.001
        let forbidden = occupied.map { rect -> Rect in
            var r = rect
            r.x0 -= halfWidth+gap; r.x1 += halfWidth+gap
            r.y0 -= halfHeight+gap; r.y1 += halfHeight+gap
            return r
        }
        func clamp(_ value: Double,_ low: Double,_ high: Double) -> Double { max(low,min(high,value)) }
        var xs = [clamp(originalX,minX,maxX),minX,maxX]
        for r in forbidden {
            if (minX...maxX).contains(r.x0) { xs.append(r.x0) }
            if (minX...maxX).contains(r.x1) { xs.append(r.x1) }
        }
        var best: (dx: Double,dy: Double,distance: Double)?
        func consider(_ x: Double,_ y0: Double,_ y1: Double) {
            guard y0 <= y1 else { return }
            let y = clamp(originalY,y0,y1), dx = x-originalX, dy = y-originalY
            let distance = dx*dx+dy*dy
            if let b = best {
                if distance > b.distance+1e-6 { return }
                if abs(distance-b.distance) <= 1e-6 {
                    if abs(dy) > abs(b.dy)+1e-6 { return }
                    if abs(abs(dy)-abs(b.dy)) <= 1e-6 && dx < b.dx { return }
                }
            }
            best = (dx,dy,distance)
        }
        // A nearest free center lies at the desired X, an obstacle edge, or a plate edge.
        // At each such X, merge forbidden Y intervals; O(n² log n), bounded to 512 parts.
        for x in Set(xs).sorted() {
            try Task.checkCancellation()
            let intervals = forbidden.filter { x > $0.x0 && x < $0.x1 && $0.y1 >= minY && $0.y0 <= maxY }
                .sorted { $0.y0 < $1.y0 }
            var cursor = minY
            for r in intervals {
                if r.y0 >= cursor { consider(x,cursor,min(r.y0,maxY)) }
                cursor = max(cursor,r.y1)
                if cursor > maxY { break }
            }
            if cursor <= maxY { consider(x,cursor,maxY) }
        }
        guard let best else { return overlappingCopies() }
        let delta = SIMD3(Float(best.dx),Float(best.dy),0)
        let copies = duplicates(offset:delta)
        // Verify the actual Float transforms, not only the Double search result.
        for copy in copies {
            let r = Rect(copy.worldBounds,padding: Double(padding)), tolerance = 0.0001
            guard r.x0 >= -Double(BuildPlate.size.x)/2+Double(margin)-tolerance,
                  r.x1 <= Double(BuildPlate.size.x)/2-Double(margin)+tolerance,
                  r.y0 >= -Double(BuildPlate.size.y)/2+Double(margin)-tolerance,
                  r.y1 <= Double(BuildPlate.size.y)/2-Double(margin)+tolerance,
                  occupied.allSatisfy({ r.x1+Double(spacing) <= $0.x0+tolerance || $0.x1+Double(spacing) <= r.x0+tolerance ||
                                       r.y1+Double(spacing) <= $0.y0+tolerance || $0.y1+Double(spacing) <= r.y0+tolerance }) else { return overlappingCopies() }
        }
        return copies
    }
}

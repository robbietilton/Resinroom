import Foundation
import CoreGraphics
import simd

/// Shared tapered pad layout. Preview lofts each piece's boundary; slicing transforms
/// the same piece's discs at each height. No perforations are added.
enum SupportRaft {
    struct Edge: Sendable {
        let a, b: SIMD2<Double>
        func x(_ y: Double) -> Double { a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y) }
    }
    struct Piece: Sendable {
        let centers: [SIMD2<Double>]
        /// Narrower discs that make up the strips between cutouts.
        var web: [SIMD2<Double>] = []
        let edges: [Edge]
        let pivot: SIMD2<Double>
        let bottomScale: Double
        let area: Double
    }
    /// Where a part stands over the plate, seen from above, on a half-millimetre grid.
    struct Footprint: Sendable {
        let low: SIMD2<Double>, pitch: Double, width: Int, rows: Int, cells: [Bool]
        var high: SIMD2<Double> { low+SIMD2(Double(width-1),Double(rows-1))*pitch }
        func covers(_ p: SIMD2<Double>) -> Bool {
            let x = Int(((p.x-low.x)/pitch).rounded()), y = Int(((p.y-low.y)/pitch).rounded())
            return x >= 0 && y >= 0 && x < width && y < rows && cells[y*width+x]
        }
    }
    /// The outline of `triangles` seen from above. Nil when there's nothing to outline or it's too large for the grid.
    static func footprint(of triangles: [(SIMD3<Double>,SIMD3<Double>,SIMD3<Double>)],pitch: Double = 0.5) -> Footprint? {
        guard let first = triangles.first else { return nil }
        var low = SIMD2(first.0.x,first.0.y), high = low
        for t in triangles { for p in [t.0,t.1,t.2] { low = simd_min(low,SIMD2(p.x,p.y)); high = simd_max(high,SIMD2(p.x,p.y)) } }
        let width = Int(ceil((high.x-low.x)/pitch))+1, rows = Int(ceil((high.y-low.y)/pitch))+1
        guard width*rows <= 4_000_000 else { return nil }
        var cells = [Bool](repeating: false,count: width*rows)
        for t in triangles {
            let a = (SIMD2(t.0.x,t.0.y)-low)/pitch, b = (SIMD2(t.1.x,t.1.y)-low)/pitch, c = (SIMD2(t.2.x,t.2.y)-low)/pitch
            let area = (b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)
            guard abs(area) > 1e-9 else { continue }
            let x0 = max(0,Int(floor(min(a.x,b.x,c.x)))), x1 = min(width-1,Int(ceil(max(a.x,b.x,c.x))))
            let y0 = max(0,Int(floor(min(a.y,b.y,c.y)))), y1 = min(rows-1,Int(ceil(max(a.y,b.y,c.y))))
            guard x0 <= x1, y0 <= y1 else { continue }
            for y in y0...y1 { for x in x0...x1 where !cells[y*width+x] {
                let p = SIMD2(Double(x),Double(y))
                let u = ((b.x-a.x)*(p.y-a.y)-(b.y-a.y)*(p.x-a.x))/area, v = ((c.x-b.x)*(p.y-b.y)-(c.y-b.y)*(p.x-b.x))/area
                let w = ((a.x-c.x)*(p.y-c.y)-(a.y-c.y)*(p.x-c.x))/area
                if u >= -1e-9 && v >= -1e-9 && w >= -1e-9 { cells[y*width+x] = true }
            } }
        }
        return Footprint(low: low,pitch: pitch,width: width,rows: rows,cells: cells)
    }
    struct Layout: Sendable {
        let pieces: [Piece]
        let radius: Double
        let height: Double
        /// What the outline was drawn around, kept so the base can be redrawn the same way after a hand edit.
        var footprints: [Footprint] = []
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
                }+piece.web.map {
                    let p = piece.pivot+($0-piece.pivot)*scale
                    return MeshSlicer.Disc(x: p.x,y: p.y,r: SupportRaft.webWidth/2*scale)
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
    /// One clean slab under all the pillars. The outline is worked out on a half-millimetre grid: every pillar gets its
    /// margin, gaps and notches narrower than twice `closing` are filled in, enclosed openings are filled, and the edge
    /// is then straightened into a few long runs with rounded corners. Wherever there's room away from the pillars and the
    /// edge, six-sided cutouts save resin and give a scraper somewhere to start.
    static func layout(centers: [SIMD2<Double>],radius: Double,height: Double,pillarRadius: Double,beveled: Bool,
                       footprints: [Footprint] = [],isCancelled: @Sendable () -> Bool = { false }) throws -> Layout {
        guard let first = centers.first, radius > 0 else { return Layout(pieces: [],radius: radius,height: height) }
        // Fine enough for the smallest pad a setting allows, and never coarser than half a millimetre.
        let pitch = min(0.5,radius/5), straightening = min(straightening,radius*0.2), margin = radius+closing+2*pitch
        let low = footprints.reduce(centers.reduce(first,simd_min)) { simd_min($0,$1.low) }-SIMD2(repeating: margin)
        let high = footprints.reduce(centers.reduce(first,simd_max)) { simd_max($0,$1.high) }+SIMD2(repeating: margin)
        let width = Int(ceil((high.x-low.x)/pitch))+1, rows = Int(ceil((high.y-low.y)/pitch))+1
        guard width*rows <= 4_000_000 else { throw ModelError.invalid("The support base is too large to build.") }
        func check() throws { if isCancelled() || Task.isCancelled { throw CancellationError() } }
        func cells(_ mm: Double) -> Double { let c = mm/pitch; return c*c }
        var seeds = [Bool](repeating: false,count: width*rows), homes: [Int] = []
        let distinct = Array(Set(centers)).sorted { ($0.x,$0.y) < ($1.x,$1.y) }
        for c in distinct {
            let i = Int(((c.y-low.y)/pitch).rounded())*width+Int(((c.x-low.x)/pitch).rounded())
            seeds[i] = true; homes.append(i)
        }
        // Pillar margins grown and shrunk back by `closing`: the same shape with its gaps and notches filled.
        let toPillar = distances(from: seeds,width: width,rows: rows)
        let grown = toPillar.map { $0 <= cells(radius+closing) }
        try check()
        var slab = distances(from: grown.map { !$0 },width: width,rows: rows).map { $0 > cells(closing) }
        try check()
        // The base also reaches past the part's own outline by the same margin a pillar gets, so its edge runs alongside
        // the part's and not from pillar to pillar.
        if !footprints.isEmpty {
            var under = [Bool](repeating: false,count: width*rows)
            for y in 0..<rows { for x in 0..<width {
                let p = low+SIMD2(Double(x),Double(y))*pitch
                if footprints.contains(where: { $0.covers(p) }) { under[y*width+x] = true }
            } }
            let near = distances(from: under,width: width,rows: rows)
            for i in slab.indices where near[i] <= cells(radius) { slab[i] = true }
            try check()
        }
        // Enclosed openings are filled, so the base is one piece all the way across. Only what's reachable from outside stays open.
        var state = slab.map { UInt8($0 ? 1:0) } // 0 open, 1 slab, 2 visited.
        func flood(_ start: Int) -> [Int] {
            var found = [start], head = 0; state[start] = 2
            while head < found.count {
                let i = found[head], x = i%width, y = i/width; head += 1
                for (nx,ny) in [(x-1,y),(x+1,y),(x,y-1),(x,y+1)] where nx >= 0 && ny >= 0 && nx < width && ny < rows && state[ny*width+nx] == 0 {
                    state[ny*width+nx] = 2; found.append(ny*width+nx)
                }
            }
            return found
        }
        _ = flood(0)
        for i in state.indices where state[i] == 0 {
            let hole = flood(i)
            for j in hole { slab[j] = true }
        }
        try check()
        // Where disc centres may go: the slab pulled in by a disc's radius. `straightening` is given back so that
        // straightening the edge never leaves a pillar with less than its margin.
        let inward = distances(from: slab.map { !$0 },width: width,rows: rows)
        var core = inward.map { $0 > cells(radius-straightening) }
        for i in homes { core[i] = true }
        try check()
        // Each connected part of the core is one piece. Its outline is traced along cell edges with the piece on the left.
        var label = [Int](repeating: -1,count: width*rows), count = 0
        for start in core.indices where core[start] && label[start] < 0 {
            var stack = [start]; label[start] = count
            while let i = stack.popLast() {
                let x = i%width, y = i/width
                for (nx,ny) in [(x-1,y),(x+1,y),(x,y-1),(x,y+1)] where nx >= 0 && ny >= 0 && nx < width && ny < rows {
                    let j = ny*width+nx
                    if core[j] && label[j] < 0 { label[j] = count; stack.append(j) }
                }
            }
            count += 1
        }
        func inside(_ x: Int,_ y: Int) -> Bool { x >= 0 && y >= 0 && x < width && y < rows && core[y*width+x] }
        struct Step { var to: SIMD2<Int>, piece: Int, used = false }
        var steps: [SIMD2<Int>: [Step]] = [:]
        for y in 0..<rows { for x in 0..<width where core[y*width+x] {
            let piece = label[y*width+x]
            if !inside(x,y-1) { steps[SIMD2(x,y),default: []].append(Step(to: SIMD2(x+1,y),piece: piece)) }
            if !inside(x+1,y) { steps[SIMD2(x+1,y),default: []].append(Step(to: SIMD2(x+1,y+1),piece: piece)) }
            if !inside(x,y+1) { steps[SIMD2(x+1,y+1),default: []].append(Step(to: SIMD2(x,y+1),piece: piece)) }
            if !inside(x-1,y) { steps[SIMD2(x,y+1),default: []].append(Step(to: SIMD2(x,y),piece: piece)) }
        } }
        var loops = [[[SIMD2<Double>]]](repeating: [],count: count)
        for start in steps.keys.sorted(by: { ($0.y,$0.x) < ($1.y,$1.x) }) {
            for k in steps[start]!.indices where !steps[start]![k].used {
                try check()
                var loop = [start], at = start, pick = k, heading = SIMD2<Int>.zero
                let piece = steps[start]![k].piece
                while true {
                    steps[at]![pick].used = true
                    let next = steps[at]![pick].to
                    heading = next &- at; at = next
                    if at == start { break }
                    loop.append(at)
                    // Where two cells touch only at a corner, turn left to stay with this one.
                    guard let choice = steps[at]?.indices.filter({ !steps[at]![$0].used }).max(by: { a,b in
                        let da = steps[at]![a].to &- at, db = steps[at]![b].to &- at
                        return heading.x*da.y-heading.y*da.x < heading.x*db.y-heading.y*db.x
                    }) else { break }
                    pick = choice
                }
                let points = loop.map { low+(SIMD2(Double($0.x),Double($0.y))-0.5)*pitch } // A cell is centred on its grid point.
                // Around a part the edge is smoothed into its curves. Around pillars alone it's straightened into long runs.
                loops[piece].append(footprints.isEmpty ? straightened(points,tolerance: straightening):straightened(smoothed(points),tolerance: 0.1))
            }
        }
        var owned = [[SIMD2<Double>]](repeating: [],count: count)
        for (c,home) in zip(distinct,homes) { owned[label[home]].append(c) }
        // Cutouts sit on a honeycomb. One is kept only with solid base all round it: clear of the edge and of every pillar's footing.
        let across = cutoutPitch/2-webWidth/2, corner = across/cos(Double.pi/6), rowStep = cutoutPitch*sqrt(3)/2
        func place(_ i: Int,_ j: Int) -> SIMD2<Double> { low+SIMD2((Double(i)+(j.isMultiple(of: 2) ? 0:0.5))*cutoutPitch,Double(j)*rowStep) }
        func cell(_ p: SIMD2<Double>) -> Int? {
            let x = Int(((p.x-low.x)/pitch).rounded()), y = Int(((p.y-low.y)/pitch).rounded())
            return x >= 0 && y >= 0 && x < width && y < rows ? y*width+x : nil
        }
        var cutouts = [[SIMD2<Int>]](repeating: [],count: count), isCutout = Set<SIMD2<Int>>()
        if radius >= 2 {
            for j in 0...Int((high.y-low.y)/rowStep) { for i in 0...Int((high.x-low.x)/cutoutPitch) {
                guard let at = cell(place(i,j)),label[at] >= 0,inward[at] >= cells(radius+corner+1),
                      toPillar[at] >= cells(corner+pillarRadius+1.5) else { continue }
                cutouts[label[at]].append(SIMD2(i,j)); isCutout.insert(SIMD2(i,j))
            } }
        }
        /// How far `p` is outside the nearest kept cutout's six edges. Negative inside one.
        func clearance(_ p: SIMD2<Double>,except skip: SIMD2<Int>? = nil) -> Double {
            let j0 = Int(((p.y-low.y)/rowStep).rounded())
            var least = Double.infinity
            for j in j0-2...j0+2 {
                let i0 = Int(((p.x-low.x)/cutoutPitch-(j.isMultiple(of: 2) ? 0:0.5)).rounded())
                for i in i0-2...i0+2 where isCutout.contains(SIMD2(i,j)) && SIMD2(i,j) != skip {
                    let v = p-place(i,j)
                    let d = (0..<3).map { k -> Double in let a = Double(k) * .pi/3; return abs(v.x*cos(a)+v.y*sin(a)) }.max()!-across
                    least = min(least,d)
                }
            }
            return least
        }
        // Gentle outward flare, capped at 0.6 mm per side, and a broad footing under
        // each stem. Cap the contraction at 20% for tiny/disconnected pads.
        let inset = beveled ? max(0,min(0.6,height*0.6,(radius-pillarRadius-0.4)/sqrt(2))) : 0
        var pieces: [Piece] = []
        for (index,(outline,pillars)) in zip(loops,owned).enumerated() where !outline.isEmpty && !pillars.isEmpty {
            try check()
            // A pillar on its own stands on a plain round foot.
            if pillars.count == 1 {
                let edges = try boundary(centers: pillars,radius: radius,sides: 32)
                let area = abs(edges.reduce(0) { $0+$1.a.x*$1.b.y-$1.b.x*$1.a.y })/2
                pieces.append(Piece(centers: pillars,edges: edges,pivot: pillars[0],bottomScale: max(0.8,1-inset/radius),area: area))
                continue
            }
            // Discs along every edge, close enough to read as a straight line, and a lattice of them across the middle.
            var discs = pillars, web: [SIMD2<Double>] = [], taken = Set<SIMD2<Int>>()
            let holes = cutouts[index]
            for id in holes {
                let c = place(id.x,id.y)
                for k in 0..<6 {
                    let a = Double.pi/6+Double(k) * .pi/3, b = a+Double.pi/3
                    // The strip between this cutout and the next: narrow discs along the line halfway between them.
                    let far = cutoutPitch/sqrt(3), p = c+SIMD2(cos(a),sin(a))*far, q = c+SIMD2(cos(b),sin(b))*far
                    let steps = max(1,Int(ceil(simd_distance(p,q)/(webWidth*0.25))))
                    for m in 0...steps {
                        let at = p+(q-p)*(Double(m)/Double(steps))
                        if taken.insert(SIMD2(Int((at.x*20).rounded()),Int((at.y*20).rounded()))).inserted { web.append(at) }
                    }
                    // Solid base right up to its edge everywhere else: full discs just touching it, unless they'd reach into a neighbour.
                    let near = (across+radius)/cos(Double.pi/6), u = c+SIMD2(cos(a),sin(a))*near, v = c+SIMD2(cos(b),sin(b))*near
                    let count = max(1,Int(ceil(simd_distance(u,v)/(radius*0.3))))
                    for m in 0..<count {
                        let at = u+(v-u)*(Double(m)/Double(count))
                        guard let i = cell(at),inward[i] >= cells(radius),clearance(at,except: id) >= radius else { continue }
                        discs.append(at)
                    }
                }
            }
            for loop in outline {
                for (a,b) in zip(loop,loop.dropFirst()+[loop[0]]) {
                    let count = max(1,Int(ceil(simd_distance(a,b)/(radius*0.15))))
                    for k in 0..<count { discs.append(a+(b-a)*(Double(k)/Double(count))) }
                }
            }
            let all = outline.flatMap { $0 }
            let from = all.reduce(all[0],simd_min), to = all.reduce(all[0],simd_max)
            var y = from.y+radius/2
            while y < to.y {
                // Crossings of this row with the outline, paired off left to right.
                var crossings: [Double] = []
                for loop in outline { for (a,b) in zip(loop,loop.dropFirst()+[loop[0]]) where (a.y <= y) != (b.y <= y) {
                    crossings.append(a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y))
                } }
                crossings.sort()
                for pair in stride(from: 0,to: crossings.count-1,by: 2) {
                    var x = (crossings[pair]/radius).rounded(.up)*radius
                    while x < crossings[pair+1] { if clearance(SIMD2(x,y)) >= radius { discs.append(SIMD2(x,y)) }; x += radius }
                }
                y += radius
            }
            var edges = try boundary(outline: outline,radius: radius)
            let pivot = (from+to)/2, extent = max((to.x-from.x)/2,(to.y-from.y)/2)+radius
            let signed = edges.reduce(0) { $0+$1.a.x*$1.b.y-$1.b.x*$1.a.y }/2
            // Each cutout's six edges run the opposite way round to the outside edge, which is what marks it as an opening.
            for id in holes {
                let c = place(id.x,id.y)
                let corners = (0..<6).map { k -> SIMD2<Double> in let a = Double.pi/6+Double(signed > 0 ? -k:k) * .pi/3; return c+SIMD2(cos(a),sin(a))*corner }
                for k in 0..<6 { edges.append(Edge(a: corners[k],b: corners[(k+1)%6])) }
            }
            let area = abs(signed)-Double(holes.count)*2*sqrt(3)*across*across
            pieces.append(Piece(centers: discs,web: web,edges: edges,pivot: pivot,bottomScale: max(0.8,1-inset/extent),area: area))
        }
        return Layout(pieces: pieces,radius: radius,height: height,footprints: footprints)
    }
    /// A closed loop traced along grid cells, with the steps of the grid averaged out.
    static func smoothed(_ loop: [SIMD2<Double>]) -> [SIMD2<Double>] {
        var points = loop
        let n = points.count
        guard n >= 9 else { return loop }
        for _ in 0..<3 {
            points = points.indices.map { i in (points[(i-2+n)%n]+points[(i-1+n)%n]*2+points[i]*3+points[(i+1)%n]*2+points[(i+2)%n])/9 }
        }
        return points
    }
    /// Gaps and notches narrower than twice this are filled in, in mm.
    static let closing = 10.0
    /// Cutouts are this far apart, centre to centre, with a strip of base this wide left between them, in mm.
    static let cutoutPitch = 10.0
    static let webWidth = 2.0
    /// How far the straightened edge may stray from the exact outline, in mm.
    static let straightening = 0.6
    /// Squared distance, in cells, from every cell to the nearest seed (Felzenszwalb and Huttenlocher's exact transform).
    static func distances(from seeds: [Bool],width: Int,rows: Int) -> [Double] {
        let far = 1e12
        var field = seeds.map { $0 ? 0:far }
        func pass(_ values: inout [Double],_ n: Int) {
            var v = [Int](repeating: 0,count: n), z = [Double](repeating: 0,count: n+1), k = 0
            let f = values
            z[0] = -Double.infinity; z[1] = .infinity
            for q in 1..<max(n,1) {
                var s = 0.0
                while true {
                    let p = v[k]
                    s = ((f[q]+Double(q*q))-(f[p]+Double(p*p)))/Double(2*q-2*p)
                    if s <= z[k] && k > 0 { k -= 1 } else { break }
                }
                k += 1; v[k] = q; z[k] = s; z[k+1] = .infinity
            }
            k = 0
            for q in 0..<n {
                while z[k+1] < Double(q) { k += 1 }
                let p = v[k]
                values[q] = Double((q-p)*(q-p))+f[p]
            }
        }
        var column = [Double](repeating: 0,count: rows)
        for x in 0..<width {
            for y in 0..<rows { column[y] = field[y*width+x] }
            pass(&column,rows)
            for y in 0..<rows { field[y*width+x] = column[y] }
        }
        var row = [Double](repeating: 0,count: width)
        for y in 0..<rows {
            row = Array(field[y*width..<(y+1)*width])
            pass(&row,width)
            field.replaceSubrange(y*width..<(y+1)*width,with: row)
        }
        return field
    }
    /// A closed loop reduced to the fewest corners that stay within `tolerance` of it (Douglas and Peucker).
    static func straightened(_ loop: [SIMD2<Double>],tolerance: Double) -> [SIMD2<Double>] {
        guard loop.count > 3 else { return loop }
        let far = loop.indices.max { simd_distance_squared(loop[$0],loop[0]) < simd_distance_squared(loop[$1],loop[0]) }!
        func reduce(_ points: ArraySlice<SIMD2<Double>>) -> [SIMD2<Double>] {
            guard points.count > 2, let a = points.first, let b = points.last else { return Array(points) }
            let chord = b-a, length = simd_length(chord)
            var worst = 0.0, at = points.startIndex
            for i in points.indices.dropFirst().dropLast() {
                let d = length > 1e-9 ? abs(chord.x*(points[i].y-a.y)-chord.y*(points[i].x-a.x))/length : simd_distance(points[i],a)
                if d > worst { worst = d; at = i }
            }
            guard worst > tolerance else { return [a,b] }
            return reduce(points[points.startIndex...at]).dropLast()+reduce(points[at...])
        }
        let result = reduce(loop[0...far]).dropLast()+reduce((loop[far...]+[loop[0]])[...]).dropLast()
        return result.count >= 3 ? Array(result) : loop
    }
    /// The slab's edge: the outline grown by `radius`, with rounded corners.
    private static func boundary(outline: [[SIMD2<Double>]],radius: Double) throws -> [Edge] {
        let path = CGMutablePath()
        for loop in outline {
            path.move(to: CGPoint(x: loop[0].x,y: loop[0].y))
            for p in loop.dropFirst() { path.addLine(to: CGPoint(x: p.x,y: p.y)) }
            path.closeSubpath()
        }
        let band = path.copy(strokingWithWidth: radius*2,lineCap: .round,lineJoin: .round,miterLimit: 1)
        return try edges(of: path.union(band,using: .winding).flattened(threshold: 0.02))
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
        return try edges(of: path.normalized(using: .winding))
    }
    private static func edges(of union: CGPath) throws -> [Edge] {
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

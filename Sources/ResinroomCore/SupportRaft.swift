import Foundation
import CoreGraphics
import simd

/// Shared tapered pad layout. Preview lofts each piece's uniformly beveled boundary and circular
/// perforations; slicing shrinks the same discs uniformly at each height and punches the same holes.
enum SupportRaft {
    struct Edge: Sendable {
        let a, b: SIMD2<Double>
        func x(_ y: Double) -> Double { a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y) }
    }
    struct Foot: Sendable {
        let center: SIMD2<Double>
        let radius: Double
    }
    struct Piece: Sendable {
        let centers: [SIMD2<Double>]
        let edges: [Edge]
        let bottomEdges: [Edge]
        /// Uniform inward bevel inset in mm at z = 0 (0 when not beveled).
        let inset: Double
        /// Hexagonal honeycomb perforations punched vertically through this piece, their circumradius and rotation.
        let holes: [SIMD2<Double>]
        let holeRadius: Double
        let holeRotation: Double
        /// Localized solid circular footings directly under each pillar, unioned back over honeycomb holes.
        let feet: [Foot]
        /// Precomputed CW perforation cut loops (honeycomb holes minus localized pillar feet) for 3D extrusion.
        let cutEdges: [Edge]
        /// Exact punched-out area of `cutEdges` in mm².
        let cutArea: Double
        let area: Double
        let bottomArea: Double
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
    static func footprint<T: RandomAccessCollection & Sendable>(of triangles: T, pitch: Double = 0.5) -> Footprint?
        where T.Element == (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>), T.Index == Int {
        guard let first = triangles.first else { return nil }
        let pieces = Parallel.pieces(count: triangles.count)
        var low = SIMD2(first.0.x,first.0.y), high = low
        let extents = (try? Parallel.map(count: pieces.count) { piece -> (SIMD2<Double>,SIMD2<Double>) in
            var low = SIMD2<Double>(repeating: .infinity), high = -low
            for i in pieces[piece] {
                let t = triangles[i]
                for p in [t.0,t.1,t.2] { low = simd_min(low,SIMD2(p.x,p.y)); high = simd_max(high,SIMD2(p.x,p.y)) }
            }
            return (low,high)
        }) ?? []
        for (a,b) in extents { low = simd_min(low,a); high = simd_max(high,b) }
        let width = Int(ceil((high.x-low.x)/pitch))+1, rows = Int(ceil((high.y-low.y)/pitch))+1
        guard width*rows <= 4_000_000 else { return nil }
        // A cell is covered if any triangle covers it, so pieces fill their own copies and are combined.
        let origin = low
        let covered = (try? Parallel.map(count: pieces.count) { piece -> [Bool] in
            var cells = [Bool](repeating: false,count: width*rows)
            for i in pieces[piece] {
            let t = triangles[i]
            let a = (SIMD2(t.0.x,t.0.y)-origin)/pitch, b = (SIMD2(t.1.x,t.1.y)-origin)/pitch, c = (SIMD2(t.2.x,t.2.y)-origin)/pitch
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
            return cells
        }) ?? []
        var cells = covered[0]
        for other in covered.dropFirst() { for i in cells.indices where other[i] { cells[i] = true } }
        return Footprint(low: low,pitch: pitch,width: width,rows: rows,cells: cells)
    }
    struct Layout: Sendable {
        /// The same pad slid and turned about Z. Footprints keep a slide; a turn drops them (they only guide redraws).
        func placed(_ move: (SIMD2<Double>) -> SIMD2<Double>, shift: SIMD2<Double>?, angle: Double = 0) -> Layout {
            let moved = pieces.map { piece in
                Piece(centers: piece.centers.map(move),
                      edges: piece.edges.map { Edge(a: move($0.a), b: move($0.b)) },
                      bottomEdges: piece.bottomEdges.map { Edge(a: move($0.a), b: move($0.b)) },
                      inset: piece.inset,
                      holes: piece.holes.map(move),
                      holeRadius: piece.holeRadius,
                      holeRotation: piece.holeRotation + angle,
                      feet: piece.feet.map { Foot(center: move($0.center), radius: $0.radius) },
                      cutEdges: piece.cutEdges.map { Edge(a: move($0.a), b: move($0.b)) },
                      cutArea: piece.cutArea,
                      area: piece.area,
                      bottomArea: piece.bottomArea)
            }
            let prints = shift.map { s in footprints.map { Footprint(low: $0.low+s, pitch: $0.pitch, width: $0.width, rows: $0.rows, cells: $0.cells) } } ?? []
            return Layout(pieces: moved, radius: radius, height: height, footprints: prints,
                          latticeOrigin: latticeOrigin.map(move), latticePitch: latticePitch)
        }
        let pieces: [Piece]
        let radius: Double
        let height: Double
        /// What the outline was drawn around, kept so the base can be redrawn the same way after a hand edit.
        var footprints: [Footprint] = []
        /// Optional square lattice alignment kept so hand edits redraw Lattice holes aligned to the grid.
        var latticeOrigin: SIMD2<Double>? = nil
        var latticePitch: Double? = nil
        var volume: Double {
            pieces.reduce(0) { sum, piece in
                let solid = height * (piece.area + (piece.area * piece.bottomArea).squareRoot() + piece.bottomArea) / 3
                return sum + max(0, solid - piece.cutArea * height)
            }
        }
        func discs(at z: Double) -> [MeshSlicer.Disc] {
            let t = max(0,min(1,z/height))
            return pieces.flatMap { piece -> [MeshSlicer.Disc] in
                let r = radius - piece.inset * (1 - t)
                guard r > 0 else { return [] }
                var out = piece.centers.map { MeshSlicer.Disc(x: $0.x, y: $0.y, r: r) }
                if piece.holeRadius > 0 && !piece.holes.isEmpty {
                    out += piece.holes.map { MeshSlicer.Disc(x: $0.x, y: $0.y, r: piece.holeRadius, cuts: true, hex: true, rotation: piece.holeRotation) }
                    out += piece.feet.map { MeshSlicer.Disc(x: $0.center.x, y: $0.center.y, r: $0.radius, foot: true) }
                }
                return out
            }
        }
        func mesh(bottom: Double) throws -> Mesh? {
            var positions: [SIMD3<Float>] = [], indices: [UInt32] = []
            for piece in pieces {
                try Task.checkCancellation()
                let mesh = try SupportRaft.extrude(piece.edges, bottomEdges: piece.bottomEdges,
                                                   cutEdges: piece.cutEdges,
                                                   bottom: bottom, top: bottom+height)
                let offset = UInt32(positions.count)
                positions += mesh.positions; indices += mesh.indices.map { $0+offset }
            }
            return positions.isEmpty ? nil : try Mesh(positions: positions,indices: indices)
        }
    }
    /// One clean slab under all the pillars. The outline is worked out on a half-millimetre grid: every pillar gets its
    /// margin, the part's own outline gets the same margin, gaps and notches narrower than twice `closing` are filled in,
    /// and small enclosed holes are filled. A large opening in the part with no supports in it stays open in the base,
    /// with an edge that follows the part's. When `beveled` is true, every outer edge tapers uniformly inward by a ~40°
    /// scraper wedge. When `perforated` is true, smooth circular holes are punched through open areas inside the solid
    /// beveled rim while keeping solid collars around every pillar foot.
    static func layout(centers: [SIMD2<Double>],radius: Double,height: Double,pillarRadius: Double,beveled: Bool,
                       perforated: Bool = false,pillarRadii: [Double] = [],
                       footprints: [Footprint] = [],
                       latticeOrigin: SIMD2<Double>? = nil,latticePitch: Double? = nil,
                       isCancelled: @Sendable () -> Bool = { false }) throws -> Layout {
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
        // Keep the widest pillar radius at each deduplicated foot so wider trunks get full solid collars.
        var radiusByCenter: [SIMD2<Double>: Double] = [:]
        for (i, c) in centers.enumerated() {
            let r = i < pillarRadii.count ? pillarRadii[i] : pillarRadius
            radiusByCenter[c] = max(radiusByCenter[c] ?? pillarRadius, r)
        }
        let distinct = Array(radiusByCenter.keys).sorted { ($0.x,$0.y) < ($1.x,$1.y) }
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
        // Small enclosed holes are filled. Anything reachable from the outside, or big enough to be worth the resin, stays open.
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
        // An opening keeps only what a disc three quarters of its own width can sweep out, so pillars standing just inside
        // it round its edge off into one broad curve and don't leave it ragged. That only ever adds base, so every pillar
        // keeps its margin. What's left is kept open only if it's big enough to be worth the resin.
        var openings: [[Int]] = []
        for i in state.indices where state[i] == 0 { openings.append(flood(i)) }
        if !openings.isEmpty {
            var enclosed = [Bool](repeating: false,count: width*rows)
            for hole in openings { for j in hole { enclosed[j] = true } }
            let depth = distances(from: enclosed.map { !$0 },width: width,rows: rows)
            var sweep = [Double](repeating: 0,count: openings.count), middle = [Bool](repeating: false,count: width*rows)
            for (k,hole) in openings.enumerated() {
                sweep[k] = (hole.map { depth[$0] }.max() ?? 0)*rounding*rounding
                for j in hole where depth[j] > sweep[k] { middle[j] = true }
            }
            let reach = distances(from: middle,width: width,rows: rows)
            for (k,hole) in openings.enumerated() {
                let kept = hole.filter { reach[$0] <= sweep[k] }
                for j in hole where Double(kept.count)*pitch*pitch < smallestOpening || reach[j] > sweep[k] { slab[j] = true }
            }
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
        var owned = [[(SIMD2<Double>, Double)]](repeating: [],count: count)
        for (c,home) in zip(distinct,homes) { owned[label[home]].append((c, radiusByCenter[c] ?? pillarRadius)) }
        // Uniform ~40° outward scraper wedge around every edge, while keeping at least a 0.4 mm solid footing
        // around every pillar at z = 0.
        let inset = beveled ? max(0, min(height * 1.2, radius - pillarRadius - 0.4)) : 0
        let rMin = max(0.2, radius - inset)
        let rimMargin = inset + 0.70
        func insideEdges(_ p: SIMD2<Double>, _ edges: [Edge]) -> Bool {
            var winding = 0
            for e in edges where (e.a.y <= p.y) != (e.b.y <= p.y) {
                if e.x(p.y) < p.x { winding += e.b.y > e.a.y ? 1 : -1 }
            }
            return winding != 0
        }
        func clearOfRim(_ p: SIMD2<Double>, margin: Double) -> Bool {
            let fx = (p.x - low.x) / pitch, fy = (p.y - low.y) / pitch
            let x0 = Int(floor(fx)), y0 = Int(floor(fy))
            guard x0 >= 0, y0 >= 0, x0 + 1 < width, y0 + 1 < rows else { return false }
            let need = cells(margin)
            return inward[y0*width+x0] >= need && inward[y0*width+x0+1] >= need
                && inward[(y0+1)*width+x0] >= need && inward[(y0+1)*width+x0+1] >= need
        }
        var pieces: [Piece] = []
        for (outline,pillars) in zip(loops,owned) where !outline.isEmpty && !pillars.isEmpty {
            try check()
            // A pillar on its own stands on a plain round foot.
            if pillars.count == 1 {
                let p0 = pillars[0].0
                let edges = cleanEdges(try boundary(centers: [p0],radius: radius,sides: 32))
                let bottomEdges = offsetEdges(edges, inset: inset)
                let area = polygonArea(edges), bottomArea = polygonArea(bottomEdges)
                pieces.append(Piece(centers: [p0],edges: edges,bottomEdges: bottomEdges,inset: inset,
                                    holes: [],holeRadius: 0,holeRotation: 0,feet: [],cutEdges: [],cutArea: 0,
                                    area: area,bottomArea: bottomArea))
                continue
            }
            // Discs along every edge, close enough to read as a straight line even at z = 0,
            // and a lattice across the middle tight enough to stay pinhole-free at `rMin`.
            var discs = pillars.map(\.0)
            let edgeStep = max(0.15, rMin * 0.2)
            for loop in outline {
                for (a,b) in zip(loop,loop.dropFirst()+[loop[0]]) {
                    let count = max(1,Int(ceil(simd_distance(a,b)/edgeStep)))
                    for k in 0..<count { discs.append(a+(b-a)*(Double(k)/Double(count))) }
                }
            }
            let all = outline.flatMap { $0 }
            let from = all.reduce(all[0],simd_min), to = all.reduce(all[0],simd_max)
            let fillStep = min(radius, rMin * 1.15)
            var y = from.y+fillStep/2
            while y < to.y {
                // Crossings of this row with the outline, paired off left to right.
                var crossings: [Double] = []
                for loop in outline { for (a,b) in zip(loop,loop.dropFirst()+[loop[0]]) where (a.y <= y) != (b.y <= y) {
                    crossings.append(a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y))
                } }
                crossings.sort()
                for pair in stride(from: 0,to: crossings.count-1,by: 2) {
                    var x = (crossings[pair]/fillStep).rounded(.up)*fillStep
                    while x < crossings[pair+1] { discs.append(SIMD2(x,y)); x += fillStep }
                }
                y += fillStep
            }
            let edges = cleanEdges(try boundary(outline: outline,radius: radius))
            let bottomEdges = offsetEdges(edges, inset: inset)
            let area = polygonArea(edges), bottomArea = polygonArea(bottomEdges)
            var holes: [SIMD2<Double>] = []
            var holeRadius = 0.0
            var feet: [Foot] = []
            var cutEdges: [Edge] = []
            var cutArea = 0.0
            if perforated {
                // Continuous high-openness hex honeycomb (matching Photon Workshop's 2.0 mm hex cells with thin
                // flexible webs) plus localized solid circular footings directly under each pillar so pillars never
                // wipe out surrounding holes. Keeps a continuous beveled solid rim (`rimMargin`) around the outside.
                let minX = from.x - radius, maxX = to.x + radius, minY = from.y - radius, maxY = to.y + radius
                let r = 2.0, web = 0.45, halfSqrt3 = sqrt(3) / 2, inradius = r * halfSqrt3
                let hexPitch = r * sqrt(3) + web
                let dy = hexPitch * halfSqrt3
                let hexOffsets: [SIMD2<Double>] = (0..<6).map { k in
                    let a = .pi / 6 + Double(k) * (.pi / 3)
                    return SIMD2(r * cos(a), r * sin(a))
                }
                let candidateFeet = pillars.map { (p, pr) in
                    Foot(center: p, radius: min(pr + 0.35, max(pr + 0.25, rMin - 0.05)))
                }
                func acceptHex(_ candidate: SIMD2<Double>) -> Bool {
                    guard clearOfRim(candidate, margin: rimMargin), insideEdges(candidate, edges) else { return false }
                    for v in hexOffsets {
                        let corner = candidate + v
                        if !clearOfRim(corner, margin: rimMargin) || !insideEdges(corner, edges) { return false }
                    }
                    // Keep any hex cell solid if a pillar foot would sit detached inside it (or weld by < 0.30 mm to the web)
                    // so no floating circular island can remain stuck to the build plate when peeling the base.
                    for f in candidateFeet {
                        let dx = abs(f.center.x - candidate.x), fdy = abs(f.center.y - candidate.y)
                        guard dx < inradius, fdy < r else { continue }
                        let proj = max(dx, 0.5 * dx + halfSqrt3 * fdy)
                        if inradius - proj > f.radius - 0.30 { return false }
                    }
                    return true
                }
                var row = 0
                var hy = minY + rimMargin + r
                while hy <= maxY - rimMargin - r {
                    let offsetX = (row % 2 == 1) ? hexPitch * 0.5 : 0
                    var hx = minX + rimMargin + r + offsetX
                    while hx <= maxX - rimMargin - r {
                        let h = SIMD2(hx, hy)
                        if acceptHex(h) { holes.append(h) }
                        hx += hexPitch
                    }
                    hy += dy; row += 1
                }
                if !holes.isEmpty {
                    holeRadius = r
                    feet = candidateFeet
                    cutEdges = try honeycombCutEdges(holes: holes, holeRadius: r, feet: feet)
                    cutArea = max(0, -cutEdges.reduce(0.0) { $0 + $1.a.x * $1.b.y - $1.b.x * $1.a.y } / 2)
                }
            }
            pieces.append(Piece(centers: discs,edges: edges,bottomEdges: bottomEdges,inset: inset,
                                holes: holes,holeRadius: holeRadius,holeRotation: 0,feet: feet,
                                cutEdges: cutEdges,cutArea: cutArea,area: area,bottomArea: bottomArea))
        }
        return Layout(pieces: pieces,radius: radius,height: height,footprints: footprints,
                      latticeOrigin: latticeOrigin,latticePitch: latticePitch)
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
    /// An opening in the base is rounded to what a disc this fraction of its own half-width can sweep out.
    static let rounding = 0.75
    /// Enclosed openings smaller than this are filled in, in mm².
    static let smallestOpening = 300.0
    /// How far the straightened edge may stray from the exact outline, in mm.
    static let straightening = 0.6
    /// Squared distance, in cells, from every cell to the nearest seed (Felzenszwalb and Huttenlocher's exact transform).
    /// Runs column and row passes in parallel across all cores without per-row allocations.
    static func distances(from seeds: [Bool],width: Int,rows: Int) -> [Double] {
        let far = 1e12
        var field = seeds.map { $0 ? 0 : far }
        @Sendable func pass(_ f: [Double], _ out: inout [Double], _ v: inout [Int], _ z: inout [Double], _ n: Int) {
            var k = 0
            v[0] = 0; z[0] = -Double.infinity; z[1] = .infinity
            for q in 1..<max(n, 1) {
                var s = 0.0
                while true {
                    let p = v[k]
                    s = ((f[q] + Double(q * q)) - (f[p] + Double(p * p))) / Double(2 * q - 2 * p)
                    if s <= z[k] && k > 0 { k -= 1 } else { break }
                }
                k += 1; v[k] = q; z[k] = s; z[k + 1] = .infinity
            }
            k = 0
            for q in 0..<n {
                while z[k + 1] < Double(q) { k += 1 }
                let p = v[k]
                out[q] = Double((q - p) * (q - p)) + f[p]
            }
        }
        if width * rows >= 16_384 {
            let initial = field
            let colChunks = Parallel.ranges(count: width, size: max(16, width / 16))
            let afterCols = (try? Parallel.map(count: colChunks.count) { ci -> (Range<Int>, [Double]) in
                let range = colChunks[ci]
                var buf = [Double](repeating: 0, count: rows), out = buf
                var v = [Int](repeating: 0, count: rows), z = [Double](repeating: 0, count: rows + 1)
                var result = [Double](repeating: 0, count: range.count * rows)
                for (local, x) in range.enumerated() {
                    for y in 0..<rows { buf[y] = initial[y * width + x] }
                    pass(buf, &out, &v, &z, rows)
                    for y in 0..<rows { result[local * rows + y] = out[y] }
                }
                return (range, result)
            }) ?? []
            for (range, block) in afterCols {
                for (local, x) in range.enumerated() {
                    let base = local * rows
                    for y in 0..<rows { field[y * width + x] = block[base + y] }
                }
            }
            let rowChunks = Parallel.ranges(count: rows, size: max(16, rows / 16))
            let source = field
            let afterRows = (try? Parallel.map(count: rowChunks.count) { ri -> (Range<Int>, [Double]) in
                let range = rowChunks[ri]
                var buf = [Double](repeating: 0, count: width), out = buf
                var v = [Int](repeating: 0, count: width), z = [Double](repeating: 0, count: width + 1)
                var result = [Double](repeating: 0, count: range.count * width)
                for (local, y) in range.enumerated() {
                    let rowStart = y * width
                    for x in 0..<width { buf[x] = source[rowStart + x] }
                    pass(buf, &out, &v, &z, width)
                    let dst = local * width
                    for x in 0..<width { result[dst + x] = out[x] }
                }
                return (range, result)
            }) ?? []
            for (range, block) in afterRows {
                for (local, y) in range.enumerated() {
                    let dst = y * width, src = local * width
                    for x in 0..<width { field[dst + x] = block[src + x] }
                }
            }
            return field
        }
        var col = [Double](repeating: 0, count: rows), colOut = col
        var cv = [Int](repeating: 0, count: rows), cz = [Double](repeating: 0, count: rows + 1)
        for x in 0..<width {
            for y in 0..<rows { col[y] = field[y * width + x] }
            pass(col, &colOut, &cv, &cz, rows)
            for y in 0..<rows { field[y * width + x] = colOut[y] }
        }
        var row = [Double](repeating: 0, count: width), rowOut = row
        var rv = [Int](repeating: 0, count: width), rz = [Double](repeating: 0, count: width + 1)
        for y in 0..<rows {
            let base = y * width
            for x in 0..<width { row[x] = field[base + x] }
            pass(row, &rowOut, &rv, &rz, width)
            for x in 0..<width { field[base + x] = rowOut[x] }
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
        let edges = cleanEdges(try boundary(centers: centers,radius: radius,sides: sides))
        return try extrude(edges,bottomEdges: edges,cutEdges: [],bottom: bottom,top: top)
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
    /// Chains contiguous boundary edges into closed vertex loops and removes micro-steps shorter than 1 µm.
    private static func edgeLoops(_ edges: [Edge]) -> [[SIMD2<Double>]] {
        var loops: [[SIMD2<Double>]] = []
        var current: [SIMD2<Double>] = []
        for e in edges {
            if let last = current.last, simd_distance(last, e.a) > 1e-5 {
                if current.count >= 3 { loops.append(current) }
                current = [e.a]
            } else if current.isEmpty {
                current = [e.a]
            }
            if simd_distance(current.last!, e.b) > 1e-4 { current.append(e.b) }
        }
        if current.count >= 3 { loops.append(current) }
        return loops.compactMap { raw in
            var pts = raw
            if pts.count > 1, simd_distance(pts.first!, pts.last!) < 1e-4 { pts.removeLast() }
            return pts.count >= 3 ? pts : nil
        }
    }

    private static func cleanEdges(_ edges: [Edge]) -> [Edge] {
        var out: [Edge] = []
        for pts in edgeLoops(edges) {
            for i in pts.indices { out.append(Edge(a: pts[i], b: pts[(i + 1) % pts.count])) }
        }
        return out
    }

    /// Offsets every loop uniformly inward (left of each directed edge: inward on CCW outer edges,
    /// outward on CW inner openings) by `inset` mm, keeping 1-to-1 edge order for lofting.
    private static func offsetEdges(_ edges: [Edge], inset: Double) -> [Edge] {
        guard inset > 1e-6 else { return edges }
        var out: [Edge] = []
        for pts in edgeLoops(edges) {
            let n = pts.count
            var normals = [SIMD2<Double>](repeating: .zero, count: n)
            for i in 0..<n {
                let d = pts[(i + 1) % n] - pts[i]
                let len = simd_length(d)
                normals[i] = len > 1e-12 ? SIMD2(-d.y / len, d.x / len) : .zero
            }
            var moved = [SIMD2<Double>](repeating: .zero, count: n)
            for i in 0..<n {
                let nPrev = normals[(i + n - 1) % n], nNext = normals[i]
                let bisector = nPrev + nNext
                let denom = simd_dot(nPrev, bisector)
                let offset: SIMD2<Double>
                if denom > 0.25 {
                    offset = bisector * min(inset / denom, inset * 1.45)
                } else {
                    offset = nPrev * inset
                }
                moved[i] = pts[i] + offset
            }
            for i in 0..<n { out.append(Edge(a: moved[i], b: moved[(i + 1) % n])) }
        }
        return out
    }

    /// Net enclosed area of CCW outer loops minus CW inner opening loops.
    private static func polygonArea(_ edges: [Edge]) -> Double {
        max(0, edges.reduce(0.0) { $0 + $1.a.x * $1.b.y - $1.b.x * $1.a.y } / 2)
    }

    /// Builds CW perforation cut loops (CCW enclosed foot islands) from hex holes minus localized pillar footings.
    /// Non-overlapping hexes emit their 6 exact edges directly; only hexes touched by a nearby foot run CoreGraphics
    /// boolean subtraction (in parallel, against just those local feet), avoiding a single large global CGPath op.
    private static func honeycombCutEdges(holes: [SIMD2<Double>], holeRadius r: Double, feet: [Foot]) throws -> [Edge] {
        guard r > 0, !holes.isEmpty else { return [] }
        let hexOffsets: [SIMD2<Double>] = (0..<6).map { k in
            let a = .pi / 6 + Double(k) * (.pi / 3)
            return SIMD2(r * cos(a), r * sin(a))
        }
        let activeFeet = feet.filter { $0.radius > 0 }
        let unitCircle: [SIMD2<Double>] = (0..<16).map { k in
            let a = Double(k) * 2 * .pi / 16.0
            return SIMD2(cos(a), sin(a))
        }
        let perHole = try Parallel.map(count: holes.count) { idx -> [Edge] in
            let c = holes[idx]
            let nearby = activeFeet.filter { f in
                let reach = r + f.radius + 0.02
                return simd_length_squared(f.center - c) < reach * reach
            }
            if nearby.isEmpty {
                // CW loop (-1 winding) for an unobstructed hex hole.
                return (0..<6).reversed().map { k in
                    Edge(a: c + hexOffsets[(k + 1) % 6], b: c + hexOffsets[k])
                }
            }
            let hexPath = CGMutablePath()
            for k in 0..<6 {
                let pt = c + hexOffsets[k]
                let p = CGPoint(x: pt.x, y: pt.y)
                if k == 0 { hexPath.move(to: p) } else { hexPath.addLine(to: p) }
            }
            hexPath.closeSubpath()
            let feetPath = CGMutablePath()
            for f in nearby {
                for k in 0..<unitCircle.count {
                    let pt = f.center + unitCircle[k] * f.radius
                    let p = CGPoint(x: pt.x, y: pt.y)
                    if k == 0 { feetPath.move(to: p) } else { feetPath.addLine(to: p) }
                }
                feetPath.closeSubpath()
            }
            let resultPath = hexPath.subtracting(feetPath.normalized(using: .winding), using: .winding).flattened(threshold: 0.03)
            var raw: [Edge] = [], start = SIMD2<Double>.zero, previous = start
            resultPath.applyWithBlock { element in
                let e = element.pointee
                switch e.type {
                case .moveToPoint:
                    start = SIMD2(Double(e.points[0].x), Double(e.points[0].y)); previous = start
                case .addLineToPoint:
                    let next = SIMD2(Double(e.points[0].x), Double(e.points[0].y))
                    if simd_length_squared(next - previous) > 1e-16 { raw.append(Edge(a: previous, b: next)) }
                    previous = next
                case .closeSubpath:
                    if simd_length_squared(start - previous) > 1e-16 { raw.append(Edge(a: previous, b: start)) }
                    previous = start
                default: break
                }
            }
            var out: [Edge] = []
            for pts in edgeLoops(raw) {
                var loopArea = 0.0
                for i in pts.indices {
                    let a = pts[i], b = pts[(i + 1) % pts.count]
                    loopArea += a.x * b.y - b.x * a.y
                }
                guard abs(loopArea) * 0.5 >= 0.15 else { continue }
                for i in pts.indices.reversed() {
                    out.append(Edge(a: pts[(i + 1) % pts.count], b: pts[i]))
                }
            }
            return out
        }
        return perHole.flatMap { $0 }
    }

    private static func extrude(_ topEdges: [Edge], bottomEdges: [Edge], cutEdges: [Edge],
                                bottom: Double, top: Double) throws -> Mesh {
        var points: [SIMD3<Float>] = [], indices: [UInt32] = []
        func triangle(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>) {
            let aa = SIMD3<Float>(a), bb = SIMD3<Float>(b), cc = SIMD3<Float>(c)
            guard simd_length_squared(simd_cross(bb-aa,cc-aa)) > 1e-16 else { return }
            let base = UInt32(points.count)
            points += [aa,bb,cc]; indices += [base,base+1,base+2]
        }
        // Uniformly beveled outer and opening side walls (1-to-1 with cleaned boundary loops).
        for (te, be) in zip(topEdges, bottomEdges) {
            let a = SIMD3(be.a.x, be.a.y, bottom), b = SIMD3(be.b.x, be.b.y, bottom)
            let c = SIMD3(te.b.x, te.b.y, top), d = SIMD3(te.a.x, te.a.y, top)
            triangle(a, b, c); triangle(a, c, d)
        }
        // Vertical walls for hex honeycomb perforations (and any enclosed pillar-foot islands).
        for e in cutEdges {
            let a = SIMD3(e.a.x, e.a.y, bottom), b = SIMD3(e.b.x, e.b.y, bottom)
            let c = SIMD3(e.b.x, e.b.y, top), d = SIMD3(e.a.x, e.a.y, top)
            triangle(a, b, c); triangle(a, c, d)
        }
        // Active-edge trapezoid sweep for top and bottom caps (handles concavities, openings, and circular holes).
        func addCap(_ edges: [Edge], z: Double, flip: Bool) {
            struct SweepEdge { let edge: Edge; let minY, maxY: Double }
            let sortedEdges = edges.compactMap { e -> SweepEdge? in
                let lo = min(e.a.y, e.b.y), hi = max(e.a.y, e.b.y)
                return hi - lo > 1e-12 ? SweepEdge(edge: e, minY: lo, maxY: hi) : nil
            }.sorted { $0.minY < $1.minY }
            let ys = Set(edges.flatMap { [$0.a.y, $0.b.y] }).sorted()
            var active: [SweepEdge] = [], cursor = 0
            for (low, high) in zip(ys, ys.dropFirst()) where high - low > 1e-9 {
                let mid = (low + high) / 2
                while cursor < sortedEdges.count && sortedEdges[cursor].minY <= mid {
                    if sortedEdges[cursor].maxY > mid { active.append(sortedEdges[cursor]) }
                    cursor += 1
                }
                active.removeAll { $0.maxY <= mid }
                active.sort { $0.edge.x(mid) < $1.edge.x(mid) }
                var winding = 0
                var left: Edge?
                for item in active {
                    let edge = item.edge
                    let before = winding; winding += edge.b.y > edge.a.y ? 1 : -1
                    if before == 0 && winding != 0 { left = edge }
                    if before != 0 && winding == 0, let l = left {
                        let a = SIMD3(l.x(low), low, z), b = SIMD3(edge.x(low), low, z)
                        let c = SIMD3(edge.x(high), high, z), d = SIMD3(l.x(high), high, z)
                        if flip {
                            triangle(a, c, b); triangle(a, d, c)
                        } else {
                            triangle(a, b, c); triangle(a, c, d)
                        }
                    }
                }
            }
        }
        addCap(topEdges + cutEdges, z: top, flip: false)
        addCap(bottomEdges + cutEdges, z: bottom, flip: true)
        return try Mesh(positions: points,indices: indices)
    }
}

import Foundation
import simd

/// Native adaptive V1: geometry/ancestry heuristics with explicit analysis resolution.
/// No mechanical force margins or print-success certification are inferred from connectivity.
enum AdaptiveSupportPlanner {
    struct Candidate { var point: SIMD3<Double>; var downward: Double;var normal:SIMD3<Double>;var patch:Int }
    /// Plans contacts at the spacing and sizes the preset asks for, however large the part is.
    /// `includeCups` and `validate` default to `true` for settled plans and exports; interactive drag previews may set
    /// them to `false` to skip suction-cup scanning and validation re-slicing until drag release.
    static func plan(_ objects:[SceneObject],settings:SLASupports.Settings,thickness:Double,
                     includeCups: Bool = true, validate: Bool = true,
                     isCancelled:@Sendable () -> Bool) throws -> SLASupports.Plan {
        if isCancelled() || Task.isCancelled { throw CancellationError() }
        // The checks below use slices no finer than `checkStep`, so the layer height asked for is vetted here.
        let tallest = objects.map { Double($0.worldBounds.maximum.z) }.max() ?? 0
        guard tallest/thickness <= 20_000 else { throw ModelError.invalid("Adaptive analysis exceeds its layer budget. Check layer height and model size.") }
        // A memoized unedited plan needs no geometry rebuild or analysis lookup.
        let edited = objects.contains { $0.supports?.edits.isEmpty == false }
        if !edited, let known = AdaptivePlanMemo.shared.plan(objects:objects,thickness:thickness,settings:settings) { return known }
        let faces = objects.reduce(0) { $0 + $1.mesh.triangleCount + ($1.innerShell?.triangleCount ?? 0) }
        // Slicing, spatial indexing and topology all read the original mesh. Let
        // them overlap even on smaller parts, but serialize very large scratch buffers.
        let overlap = faces >= 2_000 && faces <= Int(ProcessInfo.processInfo.physicalMemory / 1536)
        let ((world, topology), analysis) = try Parallel.pair(concurrently: overlap, {
            try prepareGeometry(objects, concurrently: overlap, isCancelled: isCancelled)
        }, {
            if includeCups {
                return try AdaptivePlanMemo.shared.analysis(objects:objects,thickness:thickness) {
                    try AdaptiveSupportAnalysis(objects:objects,thickness:max(thickness,checkStep),includeCups:true,isCancelled:isCancelled)
                }
            }
            return try AdaptiveSupportAnalysis(objects:objects,thickness:max(thickness,checkStep),includeCups:false,isCancelled:isCancelled)
        })
        if isCancelled() || Task.isCancelled { throw CancellationError() }
        let unedited = !edited ? objects : objects.map { object in
            var copy = object; copy.supports?.edits = .init(); return copy
        }
        func finished(_ input:SLASupports.Plan) -> SLASupports.Plan {
            var plan = input
            plan.settings = settings
            plan.diagnostics?.contactArea = plan.pillars.filter { !$0.onPart }.reduce(0) { $0 + .pi*pow($1.tipRadius ?? settings.tipRadius,2) }
            let flat = analysis.largestFlat
            plan.diagnostics?.largestFlatStep = flat.area
            plan.diagnostics?.largestFlatPoint = flat.point
            plan.diagnostics?.largeFlatPoints = flat.area > SupportReport.largeFlatLayer ? [flat.point].compactMap { $0 } : []
            plan.diagnostics?.cupPoints = analysis.cups.map(\.point)
            return plan
        }
        // A hand edit changes only what's around it. It starts from the plan the part gets with no edits,
        // because planning again from scratch can move hundreds of unrelated supports.
        var plan: SLASupports.Plan
        if let known = AdaptivePlanMemo.shared.plan(objects:objects,thickness:thickness,settings:settings) {
            guard edited else { return known }
            plan = try contacts(objects,settings:settings,thickness:thickness,world:world,analysis:analysis,topology:topology,base:known.unbundled,validate:validate,isCancelled:isCancelled)
        } else {
            plan = try contacts(unedited,settings:settings,thickness:thickness,world:world,analysis:analysis,topology:topology,validate:validate,isCancelled:isCancelled)
            let base = plan
            if edited { plan = try contacts(objects,settings:settings,thickness:thickness,world:world,analysis:analysis,topology:topology,base:base.unbundled,validate:validate,isCancelled:isCancelled) }
            if includeCups && validate {
                AdaptivePlanMemo.shared.remember(plan:finished(base),objects:objects,thickness:thickness,settings:settings)
            }
        }
        return finished(plan)
    }

    /// Tip and shaft radius. Strength comes mostly from more tips, not bigger ones, with two exceptions (as PreForm does):
    /// a start's tip is a size larger, since it holds everything above it while there's least to hold with, and a tip on
    /// a thin feature a size smaller, so taking it off doesn't break or mark the feature. A tiny start's tip is never
    /// wider than the start itself.
    private static func dimensions(at p:SIMD3<Double>,role:SLASupports.ContactRole,area:Double?,settings s:SLASupports.Settings,
                                   world:SupportGeometry) -> (tip:Double,stem:Double) {
        var size=s.tipRadius
        if role == .anchor { size *= startTipScale }
        else if let above=world.lowestSurface(aboveX:p.x,y:p.y,z:p.z+0.01),above.facesUp,above.z-p.z<thinFeature { size *= thinTipScale }
        let footprint=area.map { sqrt($0/Double.pi)*0.7 } ?? size
        return (min(s.pillarRadius*0.8,min(1,max(0.075,min(size,footprint)))),s.pillarRadius)
    }
    static let startTipScale=1.3,thinTipScale=0.75
    /// A part thinner than this (mm) right above a tip counts as a thin feature.
    static let thinFeature=1.5
    /// How far from a lowest point its ring of six extra tips sits, which is also how far apart they are.
    static let lowestPointRing=2.1
    /// Initial spacing near a sloped local start, easing toward ordinary coverage above it.
    static let startSpacing=2.0
    /// A face this much higher or less, right beside an edge, counts as the same underside carrying on, in mm.
    static let stepHeight=3.0
    /// The part is checked for starts and trapped resin on a half-millimetre grid, so slices closer together than this
    /// add time without finding anything more, in mm.
    static let checkStep=0.1
    /// An unreached patch smaller than this isn't reported, in mm².
    static let smallestGap=6.0
    /// How far a tip may lean from vertical. A conservative start until test prints say otherwise.
    static let maximumTipLean=45.0 * .pi/180
    /// Faces within 28° of vertical (≥ 62° from horizontal) are self-supporting in SLA and don't ask for automatic
    /// supports, keeping exterior housing walls clean on 15°–25° tilted enclosures. Wide 45°–60° cantilevered slabs
    /// still get braced, while narrow (< 8 mm) 45°–62° rims are filtered by in-plane width. Users can still paint/place
    /// supports manually on any wall.
    static let selfSupportingFromVertical=28.0 * .pi/180
    /// Below this, a straight tip already meets the surface squarely enough.
    static let minimumTipLean=10.0 * .pi/180
    /// A support the user placed: the tip leans toward the surface, as far as is printable and clear of the
    /// part, so it can reach sloped faces and side walls. A surface that faces up can't take one.
    /// Samples for an evenly spaced row about half a millimetre inside every edge of each face, outer edges and the rims of
    /// openings alike. Faces steeper than `steepest` and small faces get none: they're reached by ordinary coverage.
    static func perimeterRow(points:[SIMD3<Double>],downward:[Double],patches:[Int],pitch:Double,spacing level:Double,tilted:Double?=nil,
                             steepest:Double=0.98,closest:Double=0) -> [(point:SIMD3<Double>,spacing:Double,leading:Bool,crease:Double)] {
        struct Key:Hashable { let x,y,patch:Int }
        var cells:[Key:Int]=[:]
        for i in points.indices where downward[i]>=steepest {
            cells[Key(x:Int((points[i].x/pitch).rounded()),y:Int((points[i].y/pitch).rounded()),patch:patches[i])]=i
        }
        let sides=[(1,0),(-1,0),(0,1),(0,-1)]
        func neighbour(_ k:Key,_ d:(Int,Int)) -> Key? {
            let n=Key(x:k.x+d.0,y:k.y+d.1,patch:k.patch)
            guard let a=cells[k],let b=cells[n],abs(points[a].z-points[b].z)<=pitch*1.5 else {return nil}
            return n
        }
        // Each connected face, flood filled, with the distance of every cell from its edge.
        var seen=Set<Key>(),row:[(point:SIMD3<Double>,spacing:Double,leading:Bool,crease:Double)]=[]
        let inset=max(1,Int((0.5/pitch).rounded()))
        for start in cells.keys.sorted(by:{($0.patch,$0.y,$0.x)<($1.patch,$1.y,$1.x)}) where !seen.contains(start) {
            seen.insert(start)
            var face=[start],head=0
            while head<face.count {
                let k=face[head];head += 1
                for d in sides { if let n=neighbour(k,d),seen.insert(n).inserted {face.append(n)} }
            }
            // Tips sit further apart along the edge of a tilted face, easing in from level.
            let levelSpacing = level
            let patchMinZ = face.map { points[cells[$0]!].z }.min() ?? 0
            let slope=face.reduce(0) {$0+downward[cells[$1]!]}/Double(face.count)
            let spacing=levelSpacing+((tilted ?? levelSpacing)-levelSpacing)*min(1,max(0,(0.98-slope)/0.13))
            guard Double(face.count)*pitch*pitch>=pow(levelSpacing*3,2) else {continue}
            var depth:[Key:Int]=[:],layer=face.filter {k in sides.contains {neighbour(k,$0)==nil}}
            for k in layer {depth[k]=0}
            var level=0
            while level<inset {
                var next:[Key]=[]
                for k in layer { for d in sides { if let n=neighbour(k,d),depth[n]==nil {depth[n]=level+1;next.append(n)} } }
                layer=next;level += 1
            }
            // Walk each ring cell to cell, then pick evenly spaced points along it.
            var remaining=Set(layer)
            while let first=remaining.min(by:{($0.x+$0.y,$0.x)<($1.x+$1.y,$1.x)}) {
                remaining.remove(first)
                var chain=[first]
                while let last=chain.last {
                    var best:Key?,bestDistance=Int.max
                    for dx in -3...3 { for dy in -3...3 {
                        let n=Key(x:last.x+dx,y:last.y+dy,patch:last.patch),distance=dx*dx+dy*dy
                        if remaining.contains(n),distance<bestDistance || (distance==bestDistance && (n.x,n.y)<(best!.x,best!.y)) {best=n;bestDistance=distance}
                    } }
                    guard let next=best else {break}
                    remaining.remove(next);chain.append(next)
                }
                let path=chain.map {points[cells[$0]!]}
                var along=[0.0]
                for (a,b) in zip(path,path.dropFirst()) {along.append(along.last!+simd_distance(a,b))}
                let closing=simd_distance(path[0],path[path.count-1]),total=along.last!+closing
                guard total>=levelSpacing*2 else {continue}
                // Corners get a tip each, and every straight run between them divides evenly.
                let window=max(2,Int((2/pitch).rounded())),n=path.count
                var turn=[Double](repeating:0,count:n)
                if n>window*2 { for i in 0..<n {
                    let before=path[i]-path[(i-window+n)%n],after=path[(i+window)%n]-path[i]
                    turn[i]=acos(max(-1,min(1,simd_dot(simd_normalize(before),simd_normalize(after)))))
                } }
                var corners:[Int]=[]
                for i in 0..<n where turn[i]>0.6 {
                    let isPeak=(1...window).allSatisfy {turn[i]>=turn[(i+$0)%n] && turn[i]>turn[(i-$0+n)%n]}
                    if isPeak {corners.append(i)}
                }
                // Exact points along the ring, not the nearest sample, so gaps don't snap to the sampling grid.
                func point(at distance:Double) -> SIMD3<Double> {
                    let d=distance.truncatingRemainder(dividingBy:total)
                    guard let next=along.firstIndex(where:{$0>d}),next>0 else {
                        return simd_mix(path[n-1],path[0],SIMD3(repeating:closing>0 ? min(1,max(0,(d-along[n-1])/closing)):0))
                    }
                    return simd_mix(path[next-1],path[next],SIMD3(repeating:(d-along[next-1])/(along[next]-along[next-1])))
                }
                let stops: [Int]
                if corners.isEmpty && spacing > levelSpacing + 0.05 && n >= 16 {
                    // Smooth tilted rims (circles, fillets) have no sharp corners: split into arcs so the
                    // leading lower side tightens while the trailing upper side stays sparse.
                    stops = (0..<8).map { $0 * n / 8 }
                } else {
                    stops = corners.isEmpty ? [0] : corners
                }
                for (k,stop) in stops.enumerated() {
                    let next=stops[(k+1)%stops.count]
                    var run=along[next]-along[stop]
                    if run<=0 {run += total}
                    // Leading edges (printing into open resin, where moving inward onto the face rises in Z)
                    // need tight, uniform support up to ~35° climb, easing out toward tilted spacing by 55°.
                    // Trailing (upper) edges already backed by cured resin keep the wider tilted spacing.
                    var runSpacing = spacing
                    var isLeading = false
                    var crease = 0.0
                    if spacing > levelSpacing + 0.05 {
                        var inwardSum = 0.0, inwardCount = 0
                        let stepCount = next > stop ? next - stop : (n - stop) + next
                        let mStart = stepCount >= 3 ? 1 : 0
                        let mEnd = stepCount >= 3 ? stepCount - 1 : stepCount
                        for m in mStart...mEnd {
                            let idx = (stop + m) % n
                            let cellKey = chain[idx]
                            let edgeZ = points[cells[cellKey]!].z
                            for d in sides {
                                guard let nb = neighbour(cellKey, d) else { continue }
                                if depth[nb] == nil {
                                    // Interior cell deeper inside the face than the inset ring.
                                    inwardSum += points[cells[nb]!].z - edgeZ
                                    inwardCount += 1
                                } else if let nd = depth[nb], nd < inset {
                                    // Outer border cell: moving inward reverses this delta.
                                    inwardSum += edgeZ - points[cells[nb]!].z
                                    inwardCount += 1
                                }
                            }
                        }
                        if inwardCount > 0 && inwardSum / Double(inwardCount) > 0.05 * pitch {
                            let p0 = path[stop], p1 = path[next]
                            let dxy = max(1e-6, hypot(p1.x - p0.x, p1.y - p0.y))
                            let climbDeg = atan(abs(p1.z - p0.z) / dxy) * 180 / .pi
                            // Horizontal lowest edges (climbDeg < 1°) already get a dedicated straight `lowestRows`
                            // line right on the crease. Shallow tilted leading edges (≤ 20° climb) get tight spacing
                            // right on the 90° crease; steeper leading edges (30°–35°+) ease out in spacing and step
                            // back to normal underside inset so crisp side edges stay mark-free.
                            if climbDeg >= 1.0 {
                                isLeading = true
                                let leadMin = min(spacing, max(levelSpacing, closest))
                                // Tighten the very lowest 3–8 mm of shallow leading edges (closest ~1.5 mm on Light)
                                // to suppress L⁴ peel-scalloping on thin starting rims.
                                let segMidZ = (p0.z + p1.z) * 0.5
                                let lowBlend = min(1, max(0, (segMidZ - patchMinZ - 3.0) / 5.0))
                                let tightLead = min(leadMin, max(closest, levelSpacing * 0.72))
                                let baseLead = tightLead + (leadMin - tightLead) * lowBlend
                                let u = min(1, max(0, (climbDeg - 20) / 30))
                                runSpacing = baseLead + (spacing - baseLead) * u
                                crease = min(1, max(0, (30 - climbDeg) / 10))
                            }
                        }
                    }
                    var count=max(1,Int((run/runSpacing).rounded()))
                    // Never closer than their pillars can stand: fewer, evenly spaced, not every other one dropped.
                    if closest>0 {count=max(1,min(count,Int(run/closest)))}
                    // Center leading-edge samples within each straight run so adjacent leading edges meeting at
                    // the lowest corner don't fight over the same shrunk corner cell and both flank the corner evenly.
                    let shift = isLeading ? 0.5 : 0.0
                    for m in 0..<count {row.append((point(at:along[stop]+run*(Double(m)+shift)/Double(count)),runSpacing,isLeading,crease))}
                }
            }
        }
        return row
    }
    /// How far a tip runs into the part at `p`: the preset's depth, less on a thin wall so it can't show through.
    static func tipDepth(at p:SIMD3<Double>,settings s:SLASupports.Settings,world:SupportGeometry) -> Double {
        let above=world.lowestSurface(aboveX:p.x,y:p.y,z:p.z+1e-5)
        return min(s.tipDepth,above.map { max(0.001,($0.z-p.z)*0.3) } ?? s.tipDepth)
    }
    /// The same for a leaning tip, which goes in at an angle and could come out through a nearby face.
    static func leaningTipDepth(at p:SIMD3<Double>,out:SIMD3<Double>,settings s:SLASupports.Settings,world:SupportGeometry) -> Double {
        var depth=tipDepth(at:p,settings:s,world:world)
        while depth>0.05 && !world.contains(p-out*depth) { depth/=2 }
        return depth
    }
    static func placedPillar(at p:SIMD3<Double>,settings s:SLASupports.Settings,world:SupportGeometry,onPart:Bool=false) -> SLASupports.Pillar? {
        guard let normal=world.surfaceNormal(near:p),normal.z<=0.05 else { return nil }
        return leaningPillar(at:p,normal:normal,role:.stabilization,area:nil,settings:s,world:world,onPart:onPart,clearance:0.05)
            ?? pillar(at:p,role:.stabilization,area:nil,settings:s,world:world,onPart:onPart,clearance:0.05)
    }
    /// An automatic support. The tip leans first for overhangs/stabilization so every preset reaches steep faces equally.
    /// Starts and reinforcement prefer a straight vertical load path, falling back to a leaning tip / detour when a
    /// wall or lip blocks the straight path underneath (preventing floating islands on recessed bosses and button slots).
    private static func automaticPillar(at p:SIMD3<Double>,role:SLASupports.ContactRole,area:Double?,settings s:SLASupports.Settings,
                                        world:SupportGeometry,onPart:Bool=false) -> SLASupports.Pillar? {
        guard role == .overhang || role == .stabilization,let normal=world.surfaceNormal(near:p),normal.z<=0.05 else {
            if let straight=pillar(at:p,role:role,area:area,settings:s,world:world,onPart:onPart) { return straight }
            if let normal=world.surfaceNormal(near:p),normal.z<=0.05,
               let leaned=leaningPillar(at:p,normal:normal,role:role,area:area,settings:s,world:world,onPart:onPart) { return leaned }
            if let bent=detour(at:p,role:role,area:area,settings:s,world:world,onPart:onPart) { return bent }
            guard role == .anchor else { return nil }
            // A real floating island inside a tight pocket (e.g. extruded button slot) still needs a clear anchor:
            // try a tighter but non-fusing 0.20 mm wall clearance before giving up.
            let tight = 0.20
            if let straight=pillar(at:p,role:role,area:area,settings:s,world:world,onPart:onPart,clearance:tight) { return straight }
            if let normal=world.surfaceNormal(near:p),normal.z<=0.05,
               let leaned=leaningPillar(at:p,normal:normal,role:role,area:area,settings:s,world:world,onPart:onPart,clearance:tight) { return leaned }
            if let bent=detour(at:p,role:role,area:area,settings:s,world:world,onPart:onPart,clearance:tight) { return bent }
            // A recessed start can sit above a lip wider than a normal tip reaches.
            // Try a longer cone from the plate before resorting to a foot on the
            // part. Keep the same contact, wall clearance and 45° lean limit.
            guard !onPart else { return nil }
            for k in 0..<12 {
                let angle=Double(k) * .pi/6
                if let bent=bentPillar(at:p,toward:SIMD2(cos(angle),sin(angle)),lean:maximumTipLean,
                                       role:role,area:area,settings:s,world:world,clearance:tight,minimumLength:4),
                   !bent.onPart, abs(bent.x)+s.padRadius <= Double(BuildPlate.size.x)/2,
                   abs(bent.y)+s.padRadius <= Double(BuildPlate.size.y)/2 { return bent }
            }
            return nil
        }
        return leaningPillar(at:p,normal:normal,role:role,area:area,settings:s,world:world,onPart:onPart)
            ?? pillar(at:p,role:role,area:area,settings:s,world:world,onPart:onPart)
            ?? detour(at:p,role:role,area:area,settings:s,world:world,onPart:onPart)
    }
    /// When something stands in the way straight below, such as a post or a wall, the tip leans out to the first side
    /// that has room for its pillar.
    private static func detour(at p:SIMD3<Double>,role:SLASupports.ContactRole,area:Double?,settings s:SLASupports.Settings,
                               world:SupportGeometry,onPart:Bool=false,clearance:Double=SupportGeometry.wallClearance,
                               accept:(SLASupports.Pillar) -> Bool={ _ in true }) -> SLASupports.Pillar? {
        for lean in [30.0,45.0] { for k in 0..<8 {
            let angle=Double(k) * .pi/4
            if let bent=bentPillar(at:p,toward:SIMD2(cos(angle),sin(angle)),lean:lean * .pi/180,role:role,area:area,settings:s,world:world,onPart:onPart,clearance:clearance),accept(bent) { return bent }
        } }
        return nil
    }
    /// All of them, in the order `detour` tries them.
    private static func detours(at p:SIMD3<Double>,role:SLASupports.ContactRole,settings s:SLASupports.Settings,world:SupportGeometry) -> [SLASupports.Pillar] {
        var found:[SLASupports.Pillar]=[]
        _=detour(at:p,role:role,area:nil,settings:s,world:world,accept:{ found.append($0);return false })
        return found
    }
    /// Leans as far as the surface asks and the limit allows, then less if that's blocked. Nil means no lean fits or is needed.
    private static func leaningPillar(at p:SIMD3<Double>,normal:SIMD3<Double>,role:SLASupports.ContactRole,area:Double?,
                                      settings s:SLASupports.Settings,world:SupportGeometry,onPart:Bool=false,
                                      clearance:Double=SupportGeometry.wallClearance) -> SLASupports.Pillar? {
        let offVertical=acos(min(1,max(-1,-normal.z))),ideal=min(offVertical,maximumTipLean),degree=Double.pi/180
        guard ideal>=minimumTipLean else { return nil }
        let sideways=simd_normalize(SIMD2(normal.x,normal.y))
        for lean in [ideal]+[30*degree,15*degree].filter({ $0<ideal-degree }) {
            if let bent=bentPillar(at:p,toward:sideways,lean:lean,role:role,area:area,settings:s,world:world,onPart:onPart,clearance:clearance) { return bent }
        }
        return nil
    }
    private static func bentPillar(at p:SIMD3<Double>,toward sideways:SIMD2<Double>,lean:Double,role:SLASupports.ContactRole,area:Double?,
                                   settings s:SLASupports.Settings,world:SupportGeometry,onPart:Bool=false,
                                   clearance:Double=SupportGeometry.wallClearance,minimumLength:Double=0) -> SLASupports.Pillar? {
        let lift=s.padThickness+s.elevation,(tip,stem)=dimensions(at:p,role:role,area:area,settings:s,world:world)
        let shoulder=max(tip,min(stem,stem*0.83))
        let out=SIMD3(sideways.x*sin(lean),sideways.y*sin(lean),-cos(lean)) // From the contact down to the knee.
        let length=max(s.tipLength,shoulder*3.0,minimumLength),knee=p+out*length
        // The tip's shoulder must fit above the pad.
        guard knee.z+lift>s.padThickness+stem,!world.contains(knee) else { return nil }
        // Supports stand on the base, not on the part (it would scar that surface), except inside a hollow, on its floor,
        // and where the planner allows one as a last resort (`onPart`).
        let hit=world.highestSurface(belowX:knee.x,y:knee.y,z:knee.z-0.05,radius:0)
        if hit?.facesDown == true { return nil }
        if hit != nil && !onPart && !world.inCavity(knee) { return nil }
        if let hit,world.inHole(SIMD3(knee.x,knee.y,hit.z),margin:stem) { return nil }
        // Runs a little past the knee so the shaft and the leaning tip join solidly.
        let top=knee.z+lift+shoulder*tan(lean/2),bottom=hit.map { $0.z+lift } ?? s.padThickness
        if hit != nil && top-bottom<0.15 { return nil }
        guard top>bottom+1e-4 else { return nil }
        var pillar=SLASupports.Pillar(x:knee.x,y:knee.y,top:top,bottom:bottom,onPart:hit != nil)
        pillar.tipRadius=tip;pillar.shaftRadius=stem;pillar.role=role;pillar.contactZ=p.z+lift
        let raised=SIMD3<Double>(0,0,lift)
        pillar.head = .init(knee:knee+raised,contact:p+raised,tip:p-out*leaningTipDepth(at:p,out:out,settings:s,world:world)+raised)
        if let hit {
            let lower=world.highestSurface(belowX:knee.x,y:knee.y,z:hit.z-1e-5,radius:0)
            pillar.bottom -= min(0.075,lower.map { max(0.001,(hit.z-$0.z)*0.3) } ?? 0.075)
        }
        let cone=min(s.tipLength,(top-bottom)/(pillar.onPart ? 2:1))
        guard world.isClear(pillar,settings:s,lift:lift,lowerContact:bottom-lift,upperContact:top-lift+cone,clearance:clearance) else { return nil }
        return tipIsClear(from:p,out:out,length:length,tip:tip,stem:shoulder,world:world,clearance:min(0.45,clearance)) ? pillar:nil
    }
    /// Checks a leaning tip against the part, except right at the surface it's meant to touch, keeping a ramped
    /// clearance away from adjacent walls, screw holes, and narrow slots.
    static func tipIsClear(from p:SIMD3<Double>,out:SIMD3<Double>,length:Double,tip:Double,stem:Double,world:SupportGeometry,
                           clearance:Double=0.45) -> Bool {
        let steps=max(2,Int(ceil(length/0.25)))
        let spin=simd_normalize(simd_cross(out,abs(out.z)<0.9 ? SIMD3(0,0,1):SIMD3(1,0,0))),spin2=simd_cross(out,spin)
        let skip=tip*tan(maximumTipLean)+0.15
        for i in 0..<steps {
            let along=length*(1-Double(i)/Double(steps)) // From the knee toward the contact.
            guard along>skip else { break }
            let r=tip+(stem-tip)*along/length,c=p+out*along
            let extra=clearance > 0 ? min(clearance,max(min(0.15,clearance),(along-skip)*0.4)) : 0
            let rOuter=r+extra
            for k in 0..<8 {
                let a=Double(k)*Double.pi/4, dir=spin*cos(a)+spin2*sin(a)
                if world.contains(c+dir*rOuter) { return false }
                if extra > 0.15, world.contains(c+dir*r) { return false }
            }
        }
        return true
    }
    /// Builds one support from a surface point down to the part below or the pad. Nil if it can't stand there.
    static func pillar(at p:SIMD3<Double>,role:SLASupports.ContactRole,area:Double?,settings s:SLASupports.Settings,
                       world:SupportGeometry,onPart:Bool=false,clearance:Double=SupportGeometry.wallClearance) -> SLASupports.Pillar? {
        let lift=s.padThickness+s.elevation
        let (tip,stem)=dimensions(at:p,role:role,area:area,settings:s,world:world)
        // Supports stand on the base, never on the part: one standing on it would scar that surface. With the part in the
        // way straight down, the caller leans the tip around it, or leaves the spot for the user. The one exception is
        // inside a hollow (when asked for), where they stand on its floor, out of sight, and where the planner allows one
        // as a last resort (`onPart`, with Supports on the part turned on).
        let hit=world.highestSurface(belowX:p.x,y:p.y,z:p.z-0.05,radius:0)
        if hit?.facesDown == true { return nil } // Hidden inside an overlapping solid.
        if hit != nil && !onPart && !world.inCavity(p) { return nil }
        // A drain hole where it would land: nothing to stand on, and it would start in mid-air.
        if let hit,world.inHole(SIMD3(p.x,p.y,hit.z),margin:stem) { return nil }
        let top=p.z+lift,bottom=hit.map { $0.z+lift } ?? s.padThickness
        if hit != nil && top-bottom<0.15 { return nil } // A tiny existing gap needs no separate pillar.
        guard top>bottom+1e-4 else { return nil }
        // Extend the tip into the solid, bounded by the local wall thickness.
        let engagement=tipDepth(at:p,settings:s,world:world)
        var pillar=SLASupports.Pillar(x:p.x,y:p.y,top:top+engagement,bottom:bottom,onPart:hit != nil)
        pillar.tipRadius=tip;pillar.shaftRadius=stem;pillar.role=role;pillar.contactZ=top
        if let hit {
            let lower=world.highestSurface(belowX:p.x,y:p.y,z:hit.z-1e-5,radius:0)
            let overlap=min(0.075,lower.map { max(0.001,(hit.z-$0.z)*0.3) } ?? 0.075)
            pillar.bottom -= overlap
        }
        // Check the tapered cross-section, rather than a full-radius shaft
        // at the contact. Short internal supports can be two meeting cones.
        guard world.isClear(pillar,settings:s,lift:lift,lowerContact:bottom-lift,upperContact:p.z,clearance:clearance) else { return nil }
        return pillar
    }

    /// These results depend only on the posed mesh. Keep the original triangle
    /// order and patch IDs so coverage and all contact tie-breaks are unchanged.
    struct Topology: Sendable {
        struct Cluster: Sendable {
            let lo, hi, lowest: SIMD3<Double>
        }
        let clusters: [Cluster]
        let edges: [(SIMD3<Double>, SIMD3<Double>)]
        let patches: [Int32]
        let footprint: SupportRaft.Footprint?

        var byteCount: Int {
            clusters.count * MemoryLayout<Cluster>.stride + edges.count * 64 +
                patches.count * MemoryLayout<Int32>.stride + (footprint?.cells.count ?? 0)
        }
    }

    private static func prepareGeometry(_ objects: [SceneObject], concurrently: Bool,
                                        isCancelled: @Sendable () -> Bool) throws -> (SupportGeometry, Topology) {
        let memo = AdaptivePlanMemo.shared
        if let known = memo.prepared(objects: objects) { return known }
        let triangles = SupportGeometry.Triangles(objects)
        if isCancelled() || Task.isCancelled { throw CancellationError() }
        // Neither adjacency nor the footprint needs the vertical ray index.
        let ((world, footprint), ((clusters, edges), patches)) = try Parallel.pair(concurrently: concurrently, {
            try Parallel.pair(concurrently: concurrently, {
                SupportGeometry(triangles: triangles, optimizeRays: true)
            }, {
                SupportRaft.footprint(of: triangles)
            })
        }, {
            let welded = try SupportGeometry.weldedCorners(objects, isCancelled: isCancelled)
            if isCancelled() || Task.isCancelled { throw CancellationError() }
            return try Parallel.pair(concurrently: concurrently, {
                let minima = SupportGeometry.localMinima(triangles, welded: welded, minimumEdgeLength: 2 * lowestPointRing)
                return (minimumClusters(minima: minima, welded: welded), minima.edges)
            }, {
                try downwardPatches(triangles, welded: welded, isCancelled: isCancelled)
            })
        })
        if isCancelled() || Task.isCancelled { throw CancellationError() }
        let topology = Topology(clusters: clusters, edges: edges, patches: patches, footprint: footprint)
        memo.remember(world: world, topology: topology, objects: objects)
        return (world, topology)
    }

    private static func contacts(_ objects:[SceneObject],settings s:SLASupports.Settings,thickness:Double,
                                 world:SupportGeometry,analysis:AdaptiveSupportAnalysis,topology:Topology,base:[SLASupports.Pillar]?=nil,
                                 validate: Bool = true,
                                 isCancelled:@Sendable () -> Bool) throws -> SLASupports.Plan {
        func check() throws { if isCancelled() || Task.isCancelled { throw CancellationError() } }
        try check()
        let bounds = Bounds(points:objects.flatMap { [$0.worldBounds.minimum,$0.worldBounds.maximum] })
        // Tips can only be as close as their pillars allow, so that limits how far each has to reach.
        let lift=s.padThickness+s.elevation,cover=max(s.spacing*1.05,2*s.pillarRadius+0.3)
        // Tilted faces take tips further apart, easing in so a part tilted a degree or two isn't suddenly sparse.
        // Within a row they sit wider than the rows do going up, because each new row is what holds the layers above it.
        let tiltedCover=max(cover,s.spacing*2.5),tiltedRise=2.0
        @Sendable func tilt(_ downward:Double) -> Double { min(1,max(0,(0.98-downward)/0.13)) }
        func faceCover(_ downward:Double) -> Double { cover+(tiltedCover-cover)*tilt(downward) }
        @Sendable func faceRise(_ downward:Double) -> Double { 1+(tiltedRise-1)*tilt(downward) }
        let origin=SIMD3<Double>(bounds.minimum)
        var points=PointGrid(cell:max(0.5,cover)),pillars:[SLASupports.Pillar]=[]
        var anchorPoints:[SIMD3<Double>]=[]
        var missingStarts=0
        /// Starts no support from the base could reach. Settled once everything else is placed: one already held by tips
        /// around it is fine; otherwise it's held from the part (if allowed) or counted as missing.
        var unreachedStarts:[(point:SIMD3<Double>,area:Double?,counted:Bool)]=[]
        let edits=SupportEditRegions(objects:objects,reach:cover)

        // Shafts in a grid, so tips on a flat face never merge: they're hard to remove. A tilted face packs contacts closer
        // when seen from above and needs them all to be reached; nearby shafts there share a trunk instead.
        let shaftGap=0.3,shaftCell=2*s.pillarRadius+shaftGap
        var shafts:[SIMD2<Int>:[SLASupports.Pillar]]=[:],gridded=0
        func shaftKey(_ p:SLASupports.Pillar) -> SIMD2<Int> { SIMD2(Int(floor(p.x/shaftCell)),Int(floor(p.y/shaftCell))) }
        func hasRoom(_ pillar:SLASupports.Pillar,atAnyHeight:Bool=false) -> Bool {
            while gridded<pillars.count { shafts[shaftKey(pillars[gridded]),default:[]].append(pillars[gridded]);gridded += 1 }
            let home=shaftKey(pillar),radius=pillar.shaftRadius ?? s.pillarRadius
            for dx in -1...1 { for dy in -1...1 { for other in shafts[home &+ SIMD2(dx,dy)] ?? [] {
                let reach=radius+(other.shaftRadius ?? s.pillarRadius)+shaftGap
                if atAnyHeight || abs(pillar.top-other.top)<s.tipLength,max(pillar.bottom,other.bottom)<min(pillar.top,other.top),
                   simd_distance(SIMD2(pillar.x,pillar.y),SIMD2(other.x,other.y))<reach { return false }
            } } }
            return true
        }
        /// How far `p` is from the edge of the surface it's on, and which way that edge is, looking out to `reach` mm.
        /// The surface ends where, carrying on along its own slope, the part isn't there: an opening, a step up or down,
        /// or a turn up the wall.
        @Sendable func nearestEdge(_ p:SIMD3<Double>,within reach:Double) -> (direction:SIMD2<Double>,distance:Double)? {
            guard reach>0,let normal=world.surfaceNormal(near:p),normal.z < -0.2 else { return nil }
            func ends(_ direction:SIMD2<Double>,_ d:Double) -> Bool {
                let q=SIMD2(p.x,p.y)+direction*d
                let expected=p.z-(normal.x*(q.x-p.x)+normal.y*(q.y-p.y))/normal.z
                return world.lowestSurface(aboveX:q.x,y:q.y,z:expected-0.15).map({ $0.facesUp || abs($0.z-expected)>0.1 }) ?? true
            }
            var best:(direction:SIMD2<Double>,distance:Double)?
            for k in 0..<16 {
                let angle=Double(k) * .pi/8,direction=SIMD2(cos(angle),sin(angle))
                // Most spots are nowhere near an edge: a look at the far end settles it, before stepping in.
                guard ends(direction,reach) else { continue }
                var d=0.1
                while d<=reach+1e-9 && d<(best?.distance ?? .infinity) {
                    if ends(direction,d) {
                        var lo=max(0,d-0.1),hi=d
                        for _ in 0..<3 {
                            let mid=(lo+hi)*0.5
                            if ends(direction,mid) { hi=mid } else { lo=mid }
                        }
                        best=(direction,hi);break
                    }
                    d += 0.1
                }
            }
            return best
        }
        /// The same spot moved along its surface by `offset` (x, y), put back on the surface. Nil if it isn't there.
        @Sendable func shifted(_ p:SIMD3<Double>,by offset:SIMD2<Double>) -> SIMD3<Double>? {
            let q=SIMD2(p.x,p.y)+offset
            let zSpan=max(1.0,simd_length(offset)*1.5)
            guard let hit=world.lowestSurface(aboveX:q.x,y:q.y,z:p.z-zSpan),!hit.facesUp,abs(hit.z-p.z)<zSpan else { return nil }
            let moved=SIMD3(q.x,q.y,hit.z)
            if let n0=world.surfaceNormal(near:p),let n1=world.surfaceNormal(near:moved),simd_dot(n0,n1)<0.7 { return nil }
            return moved
        }
        /// Kept `offset` in from the edge of its surface, so taking the support off doesn't chip the edge.
        @Sendable func inFromEdge(_ p:SIMD3<Double>,offset:Double) -> SIMD3<Double> {
            guard offset>0,let first=nearestEdge(p,within:offset) else { return p }
            // In a corner, in from one edge can still be too close to the other: a few steps, each away from the nearest.
            var point=p,edge=first
            for _ in 0..<3 {
                guard let moved=shifted(point,by:-edge.direction*(offset-edge.distance+0.05)) else { break }
                point=moved
                guard let next=nearestEdge(point,within:offset) else { return point }
                edge=next
            }
            // Still too close somewhere: only worth it if it ended up further from an edge than it started.
            return (nearestEdge(point,within:offset)?.distance ?? .infinity)>first.distance ? point:p
        }
        /// Pulls a tip out to `offset` from a nearby geometric edge so coarse grid quantization doesn't strand it
        /// far back inside the face.
        @Sendable func towardEdge(_ p:SIMD3<Double>,offset:Double,pull:Double=1.0) -> SIMD3<Double> {
            guard let edge=nearestEdge(p,within:pull+offset),edge.distance>offset+0.04,
                  let moved=shifted(p,by:edge.direction*(edge.distance-offset-0.02)) else { return p }
            return moved
        }
        let normalThreshold=cos(s.overhangAngle * .pi/180)
        /// Distance and direction to the nearest descending vertical wall below an overhang underside (a concave
        /// inside corner, like the inside of a housing lip), within `reach` mm. Nil over open air / outside edges.
        @Sendable func nearestConcaveWall(_ p:SIMD3<Double>,within reach:Double) -> (direction:SIMD2<Double>,distance:Double)? {
            guard reach>0,let normal=world.surfaceNormal(near:p),-normal.z>=normalThreshold else { return nil }
            func hitsWall(_ direction:SIMD2<Double>,_ d:Double) -> Bool {
                let q=SIMD2(p.x,p.y)+direction*d
                let expected=p.z-(normal.x*(q.x-p.x)+normal.y*(q.y-p.y))/normal.z
                return world.contains(SIMD3(q.x,q.y,expected-0.8)) || world.contains(SIMD3(q.x,q.y,expected-1.6))
            }
            var best:(direction:SIMD2<Double>,distance:Double)?
            for k in 0..<16 {
                let angle=Double(k) * .pi/8,direction=SIMD2(cos(angle),sin(angle))
                guard hitsWall(direction,reach) || hitsWall(direction,reach*0.5) else { continue }
                var d=0.15
                while d<=reach+1e-9 && d<(best?.distance ?? .infinity) {
                    if hitsWall(direction,d) { best=(direction,d); break }
                    d += 0.15
                }
            }
            return best
        }
        /// Moves an underside tip inward from a descending concave inside wall so its pillar stands straight with
        /// full wall clearance (instead of leaning 45° into a tight corner where removal leverage is poor).
        @Sendable func awayFromConcaveWall(_ p:SIMD3<Double>,clearance:Double) -> SIMD3<Double> {
            guard clearance>0,let first=nearestConcaveWall(p,within:clearance) else { return p }
            var point=p,wall=first
            for _ in 0..<3 {
                guard let moved=shifted(point,by:-wall.direction*(clearance-wall.distance+0.05)) else { break }
                point=moved
                guard let next=nearestConcaveWall(point,within:clearance) else { return point }
                wall=next
            }
            return (nearestConcaveWall(point,within:clearance)?.distance ?? .infinity)>first.distance ? point:p
        }
        /// The support for a spot, from the part's shape alone. A tip has to meet the underside of the part right here. A
        /// point worked out along an edge or between samples can land over an opening or on a face that looks up, and a
        /// pillar there would hold nothing.
        @Sendable func buildSupport(at p:SIMD3<Double>,role:SLASupports.ContactRole,area:Double?=nil,pinned:Bool=false,straight:Bool=false,onPart:Bool) -> SLASupports.Pillar? {
            if !pinned && !edits.moreSupports.contains(p) {
                guard let above=world.lowestSurface(aboveX:p.x,y:p.y,z:p.z-0.05),!above.facesUp,above.z-p.z<0.1 else { return nil }
            }
            return pinned ? placedPillar(at:p,settings:s,world:world,onPart:onPart)
                : (straight ? self.pillar(at:p,role:role,area:area,settings:s,world:world,onPart:onPart):nil)
                    ?? automaticPillar(at:p,role:role,area:area,settings:s,world:world,onPart:onPart)
        }
        /// Where a tip meant for `spot` goes to keep in from edges, or on a flat face to a nearby one, and whether it was
        /// in the corner of a wall.
        @Sendable func settled(_ spot:SIMD3<Double>,preferEdge:Bool,edgeMargin:Double?,edgePull:Double) -> (point:SIMD3<Double>,corner:Bool) {
            let margin=edgeMargin ?? s.edgeOffset
            let wallInset=s.pillarRadius+SupportGeometry.wallClearance+0.15
            var moved=inFromEdge(preferEdge ? towardEdge(spot,offset:margin,pull:edgePull):spot,offset:margin)
            var wasInWallCorner=false
            if !edits.moreSupports.contains(moved) {
                let cleared=awayFromConcaveWall(moved,clearance:wallInset)
                if cleared != moved {
                    wasInWallCorner=true
                    moved=inFromEdge(cleared,offset:margin)
                }
            }
            return (moved,wasInWallCorner)
        }
        /// Everything about trying a spot that doesn't depend on the supports placed so far, so it can be worked out ahead
        /// of its turn and on any core. What to do with it is still decided one spot at a time, in order.
        struct Attempt:Sendable {
            let role:SLASupports.ContactRole,preferEdge:Bool,edgeMargin:Double?,edgePull:Double
            var pillar:SLASupports.Pillar?,moved=SIMD3<Double>.zero,corner=false,other:SLASupports.Pillar?
            /// Every way to lean out from `leaned`, in order of preference, for when a neighbour's pillar is in the way.
            var leaned:SIMD3<Double>?,leans:[SLASupports.Pillar]=[]
        }
        @Sendable func attempt(_ spot:SIMD3<Double>,role:SLASupports.ContactRole,preferEdge:Bool=false,edgeMargin:Double?=nil,edgePull:Double=1.0) -> Attempt {
            var result=Attempt(role:role,preferEdge:preferEdge,edgeMargin:edgeMargin,edgePull:edgePull)
            guard let pillar=buildSupport(at:spot,role:role,onPart:false) else { return result }
            result.pillar=pillar
            (result.moved,result.corner)=settled(spot,preferEdge:preferEdge,edgeMargin:edgeMargin,edgePull:edgePull)
            if result.moved != spot { result.other=buildSupport(at:result.moved,role:role,onPart:pillar.onPart) }
            return result
        }
        /// Where the last support `add` placed actually touches (it can move a little toward or away from an edge).
        var lastPlaced=SIMD3<Double>.zero
        /// Set when `add` failed purely because no pillar from the build plate could geometrically clear the part at `spot`.
        var lastBuildBlocked=false
        /// Whether a tip may go here at all, given those already placed.
        func mayPlace(_ p:SIMD3<Double>,role:SLASupports.ContactRole,distance:Double,pinned:Bool=false) -> Bool {
            if !pinned && edits.blocks(p,anchor:role == .anchor) { return false }
            // Supports sealed inside a hollow can never come out. Ones the user places still go where they're put.
            if !pinned && !s.insideHollow && world.inCavity(p) { return false }
            // Too close to a tip that's already there: checked first, because it rules out most spots and costs almost
            // nothing, where working out a pillar for the spot means testing it against the part all the way down.
            return points.hasRoom(for:p,minimumDistance:distance)
        }
        /// `lastResort`: if no support from the base fits, one may stand on the part (only with Supports on the part on).
        @discardableResult func add(_ spot:SIMD3<Double>,role:SLASupports.ContactRole,distance:Double,area:Double?=nil,pinned:Bool=false,flat:Bool=false,clear:Bool=false,straight:Bool=false,lastResort:Bool=false,preferEdge:Bool=false,edgeMargin:Double?=nil,edgePull:Double=1.0,prepared:Attempt?=nil) -> Bool {
            lastBuildBlocked=false
            func allowed(_ p:SIMD3<Double>) -> Bool { mayPlace(p,role:role,distance:distance,pinned:pinned) }
            guard allowed(spot) else { return false }
            func build(at p:SIMD3<Double>,_ onPart:Bool) -> SLASupports.Pillar? {
                buildSupport(at:p,role:role,area:area,pinned:pinned,straight:straight,onPart:onPart)
            }
            // Only for exactly this kind of attempt.
            let ready=prepared.flatMap { !pinned && !straight && area == nil && role != .anchor && $0.role == role
                && $0.preferEdge == preferEdge && $0.edgeMargin == edgeMargin && $0.edgePull == edgePull ? $0:nil }
            var p=spot
            guard var pillar=(ready == nil ? build(at:spot,false):ready!.pillar) ?? ((lastResort || pinned) && s.onPart ? build(at:spot,true):nil) else {
                if !lastResort && !pinned { lastBuildBlocked=true }
                return false
            }
            // A start stays exactly at its lowest point, a row along a lowest edge right on it (`straight`), and a placed
            // support where the user put it. Others keep in from edges, and on a flat face go to a nearby one. Looked for
            // only once a support fits here, and kept only if one fits there too.
            if !pinned && !straight && role != .anchor {
                let known=ready.flatMap { $0.pillar == nil ? nil:$0 }
                let (moved,wasInWallCorner)=known.map { ($0.moved,$0.corner) }
                    ?? settled(spot,preferEdge:preferEdge,edgeMargin:edgeMargin,edgePull:edgePull)
                if moved != spot {
                    if allowed(moved),let other=known == nil ? build(at:moved,pillar.onPart):known!.other { p=moved;pillar=other }
                    else if wasInWallCorner && !allowed(moved) { return false }
                }
            }
            // Only flat faces are spaced. A start still gets its anchor, and where the user placed or painted, they decide.
            if !pinned && role != .anchor && !edits.moreSupports.contains(p) {
                if flat && !hasRoom(pillar) { return false }
                if clear && !hasRoom(pillar,atAnyHeight:true) {
                    // A neighbour's pillar is in the way: lean to a side that has room before giving the spot up.
                    guard !flat,let other=ready?.leaned == p ? ready!.leans.first(where:{ hasRoom($0,atAnyHeight:true) })
                        : AdaptiveSupportPlanner.detour(at:p,role:role,area:area,settings:s,world:world,accept:{ hasRoom($0,atAnyHeight:true) }) else { return false }
                    pillar=other
                }
            }
            guard points.insert(p,minimumDistance:distance) else { return false }
            lastPlaced=p
            pillars.append(pillar)
            return true
        }

        // The user's own supports come first, so nothing automatic takes their place.
        var rejectedPins=0
        for pin in edits.pins where !add(pin,role:.stabilization,distance:0.02,pinned:true) { rejectedPins += 1 }
        // The app's own fixes for pieces starting in mid-air: automatic anchors, so a deleted one stays deleted.
        for fix in edits.fixes { add(fix,role:.anchor,distance:0.02,straight:true) }
        let pinnedCount=pillars.count

        var deleted:[SIMD3<Double>]=[]
        var lowestRows:[(points:[SIMD3<Double>],along:SIMD3<Double>)]=[]
        // Only a real crease counts as a lowest edge: one where the part rises away on both sides. A line between two
        // triangles of the same level face is just how the mesh happens to be cut up, and so is the rim of a flat bottom.
        // Checked on the surface itself, a little to each side, so the answer doesn't depend on the triangulation.
        let edgePieces = Parallel.pieces(count: topology.edges.count, minimum: 64)
        let isCrease = try Parallel.map(count: edgePieces.count) { piece in
            topology.edges[edgePieces[piece]].map { (a, b) -> Bool in
                let middle = (a + b) / 2, along = SIMD2(b.x - a.x, b.y - a.y)
                guard simd_length(along) > 1e-9 else { return true }
                let side = SIMD2(-along.y, along.x) / simd_length(along) * 0.3
                return ![side, -side].contains { offset in
                    world.lowestSurface(aboveX: middle.x + offset.x, y: middle.y + offset.y, z: middle.z - 0.05).map { abs($0.z - middle.z) < 0.02 } ?? false
                }
            }
        }.flatMap { $0 }
        let hasLowestCrease = isCrease.contains(true)
        if let base {
            // Keep everything the edits don't touch. Coverage below fills only what's newly uncovered.
            for pillar in base {
                let p=pillar.contactPoint-SIMD3(0,0,lift),anchor=pillar.role == .anchor
                if edits.blocks(p,anchor:anchor) {
                    if !edits.noSupports.contains(p) { deleted.append(p) }
                    continue
                }
                guard points.insert(p,minimumDistance:0.02) else { continue }
                pillars.append(pillar)
                if anchor { anchorPoints.append(p) }
            }
        } else {
        // Collapse flat minimum patches before placing their first anchor. Triangle
        // tessellation vertices on one plateau must not become independent anchors.
        // Also collapse closely spaced tessellation minima along the same continuous curved rim (sorted lowest-Z
        // first so a higher minimum never suppresses a lower island start).
        let anchorClusterGap = max(2 * s.pillarRadius + 0.5, 1.8)
        func sameContinuousRim(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Bool {
            let dxy = hypot(a.x - b.x, a.y - b.y)
            guard dxy < anchorClusterGap, a.z <= b.z + 0.05, b.z - a.z < 0.20 else { return false }
            let mid = (a + b) * 0.5
            guard let hit = world.lowestSurface(aboveX: mid.x, y: mid.y, z: min(a.z, b.z) - 0.5),
                  !hit.facesUp, abs(hit.z - mid.z) < 0.35 else { return false }
            // Two low points on either side of a shallow recess can be close in
            // space but still start several exposures before the rim joins them.
            let firstLayer = ceil((max(a.z, b.z) + lift) / thickness - 0.5)
            return hit.z <= (firstLayer + 0.5) * thickness - lift + 1e-6
        }
        let clusters = topology.clusters, clusterPieces = Parallel.pieces(count: clusters.count, minimum: 512)
        let sortedClusters = try Parallel.map(count: clusterPieces.count) { piece in clusters[clusterPieces[piece]].map { cluster -> (rep: SIMD3<Double>, footprint: Double) in
            let lo=cluster.lo,hi=cluster.hi
            let center=(lo+hi)/2
            let representative:SIMD3<Double>
            if let hit=world.lowestSurface(aboveX:center.x,y:center.y,z:center.z-0.001),!hit.facesUp,abs(hit.z-center.z)<0.002 {
                representative=SIMD3(center.x,center.y,hit.z)
            } else {
                representative=cluster.lowest
            }
            return (representative, (hi.x-lo.x)*(hi.y-lo.y))
        } }.flatMap { $0 }.sorted { ($0.rep.z, $0.rep.y, $0.rep.x) < ($1.rep.z, $1.rep.y, $1.rep.x) }
        for item in sortedClusters {
            try check()
            let representative = item.rep, footprint = item.footprint
            if anchorPoints.contains(where: { sameContinuousRim($0, representative) }) { continue }
            if add(representative,role:.anchor,distance:0.02,area:footprint>1e-8 ? footprint:nil) { anchorPoints.append(representative) }
            else { unreachedStarts.append((representative,footprint>1e-8 ? footprint:nil,false)) }
        }
        // A separate island beginning above the plate gets an essential contact too.
        // Coarse-grid births are snapped back to actual downward mesh surfaces.
        for root in analysis.roots {
            try check()
            let p=root.birth
            guard let hit=world.highestSurface(belowX:p.x,y:p.y,z:p.z+1e-5,radius:0),hit.facesDown else { continue }
            let contact=SIMD3(p.x,p.y,hit.z)
            if anchorPoints.contains(where:{ simd_distance($0,contact)<analysis.pitch*1.5 || sameContinuousRim($0, contact) }) { continue }
            if add(contact,role:.anchor,distance:0.02,area:root.initialArea) { anchorPoints.append(contact) }
            else { unreachedStarts.append((contact,root.initialArea,true)) }
        }

        // A long lowest edge prints first as a thin strip, and one anchor would hold it only at its centre.
        // Give it a protected row of contacts. Edges of flat bottoms are left to surface coverage below.
        for ((a,b),crease) in zip(topology.edges,isCrease) where crease {
            try check()
            // Straight pillars right under the edge, inset from its ends. An even number of gaps puts the middle tip on the start anchor.
            // (An edge only a few millimetres long is held by its start tip: a row there would crowd tips on top of each other.)
            let length=simd_distance(a,b),inset=min(0.5,length/4),start=a+(b-a)*(inset/length),run=length-2*inset
            var steps=max(2,2*Int((run/(2*lowestPointRing)).rounded()))
            if steps>2 && run/Double(steps)<2*s.pillarRadius+0.3 { steps -= 2 }
            let row=(0...steps).map { start+(b-a)*(run/length*Double($0)/Double(steps)) }
            for point in row { add(point,role:.stabilization,distance:max(1,min(1.5,run/Double(steps)*0.9)),clear:true,straight:true) }
            lowestRows.append((row,simd_normalize(b-a)))
        }

        }

        // Physical surface sampling, not one seed per triangle.
        // Same planar surface with a different triangulation gets the same samples.
        let samplePitch=min(0.75,cover/2)
        struct SampleKey:Hashable {var point:SIMD3<Int64>;var patch:Int}
        var samples:[SampleKey:Candidate]=[:],sampleWork=0
        let paintsMore=edits.paintsMore
        // Working out where the samples fall is independent for each triangle. They're merged in mesh order, a batch at a time.
        struct Hit:Sendable { let index:Int32,work:Int32,p:SIMD3<Double>,down:Double,normal:SIMD3<Double> }
        let workLimit=20_000_000
        @Sendable func overworked() -> ModelError { ModelError.invalid("Adaptive surface sampling exceeds its work budget. Split the model or reduce its scale.") }
        for batch in Parallel.ranges(count:world.triangles.count,size:1<<21) {
            try check()
            let pieces=Parallel.pieces(count:batch.count,minimum:4096,limit:64)
            let found=try Parallel.map(count:pieces.count) { piece -> [Hit] in
                var hits:[Hit]=[],spent=0
                for offset in pieces[piece] {
                    let index=batch.lowerBound+offset,t=world.triangles[index]
                    if offset.isMultiple(of:65_536) && isCancelled() { throw CancellationError() }
                    let n=simd_cross(t.1-t.0,t.2-t.0),length=simd_length(n)
                    guard length>1e-12 else { continue }
                    let down = -n.z/length
                    // Side walls only ask for supports where the user painted for more.
                    guard down>1e-4 || (paintsMore && down > -0.05) else { continue }
                    // Sample on the dominant plane so steep faces get the same physical
                    // sampling density as horizontal faces, independent of triangulation.
                    let axis=abs(n.x)>abs(n.y) ? (abs(n.x)>abs(n.z) ? 0:2):(abs(n.y)>abs(n.z) ? 1:2)
                    let u=(axis+1)%3,v=(axis+2)%3
                    func permute(_ p:SIMD3<Double>) -> SIMD3<Double> {SIMD3(p[u],p[v],p[axis])}
                    let triangle=(permute(t.0),permute(t.1),permute(t.2))
                    let lo=simd_min(simd_min(triangle.0,triangle.1),triangle.2),hi=simd_max(simd_max(triangle.0,triangle.1),triangle.2)
                    let x0=Int(ceil((lo.x-origin[u])/samplePitch)),x1=Int(floor((hi.x-origin[u])/samplePitch))
                    let y0=Int(ceil((lo.y-origin[v])/samplePitch)),y1=Int(floor((hi.y-origin[v])/samplePitch))
                    guard x0<=x1,y0<=y1 else {continue}
                    let work=Double(x1-x0+1)*Double(y1-y0+1)
                    guard work<=Double(workLimit-spent) else {throw overworked()}
                    spent += Int(work)
                    var share=Int32(work) // Counted once, on the triangle's first entry.
                    for x in x0...x1 {for y in y0...y1 {
                        let xy=SIMD2(origin[u]+Double(x)*samplePitch,origin[v]+Double(y)*samplePitch)
                        if let z=SupportGeometry.height(of:triangle,x:xy.x,y:xy.y) {
                            var p=SIMD3<Double>.zero;p[u]=xy.x;p[v]=xy.y;p[axis]=z
                            if down<=1e-4 && !edits.moreSupports.contains(p) {continue}
                            hits.append(Hit(index:Int32(index),work:share,p:p,down:down,normal:n/length));share=0
                        }
                    }}
                    if share>0 { hits.append(Hit(index:-1,work:share,p:.zero,down:0,normal:.zero)) }
                }
                return hits
            }
            for hits in found { for hit in hits {
                sampleWork += Int(hit.work)
                guard sampleWork<=workLimit else {throw overworked()}
                guard hit.index>=0 else { continue }
                if samples.count.isMultiple(of:1024) {try check()}
                let p=hit.p,patch=Int(topology.patches[Int(hit.index)])
                let key=SampleKey(point:SIMD3(Int64((p.x*100_000).rounded()),Int64((p.y*100_000).rounded()),Int64((p.z*100_000).rounded())),patch:patch)
                if samples[key]?.downward ?? -1 < hit.down {samples[key]=Candidate(point:p,downward:hit.down,normal:hit.normal,patch:patch)}
                guard samples.count<=1_000_000 else {throw ModelError.invalid("Adaptive surface coverage exceeds its sample budget. Split the model.")}
            } }
        }
        // Steep faces beyond `overhangAngle` (e.g. 45°–65° from horizontal) are self-supporting in SLA.
        // Tall cantilevered steep slabs still need sparse stabilization, but thin side walls / rims
        // (narrow in-plane width < 8 mm) should stay support-free so grazing side tips don't leave nibs.
        let candidates = Array(samples.values)
        samples.removeAll()
        var steepPatchSamples:[Int:[Candidate]]=[:]
        for candidate in candidates {
            if candidate.downward >= sin(selfSupportingFromVertical) && candidate.downward < normalThreshold {
                steepPatchSamples[candidate.patch,default:[]].append(candidate)
            }
        }
        var skipSteepPatches=Set<Int>()
        for (patch,pts) in steepPatchSamples {
            let count=Double(pts.count)
            guard count>0 else { continue }
            var center=SIMD3<Double>.zero,avgNormal=SIMD3<Double>.zero
            for c in pts { center += c.point; avgNormal += c.normal }
            center /= count
            let nLen=simd_length(avgNormal)
            guard nLen>1e-9 else { continue }
            let n=avgNormal/nLen
            let ref=abs(n.z)<0.9 ? SIMD3<Double>(0,0,1) : SIMD3<Double>(1,0,0)
            let u=simd_normalize(simd_cross(n,ref)),v=simd_cross(n,u)
            var cxx=0.0,cxy=0.0,cyy=0.0
            for c in pts {
                let d=c.point-center
                let x=simd_dot(d,u),y=simd_dot(d,v)
                cxx += x*x; cxy += x*y; cyy += y*y
            }
            cxx /= count; cxy /= count; cyy /= count
            let disc=sqrt(max(0,(cxx-cyy)*(cxx-cyy)+4*cxy*cxy))
            let minVar=max(0,0.5*((cxx+cyy)-disc))
            let approxWidth=2*sqrt(3*minVar)
            if approxWidth < 8.0 { skipSteepPatches.insert(patch) }
        }
        // A sample inside a concave bore (screw hole, button hole, narrow slot) faces an opposite wall along its
        // outward normal. Steep self-supporting bores (<= 8 mm across) and tiny enclosed holes (<= 3 mm across,
        // walled on both sides) bridge cleanly in SLA and should not receive automatic supports that plug them.
        @Sendable func hitsAlongNormal(_ p: SIMD3<Double>, _ n: SIMD3<Double>, maxDist: Double) -> Bool {
            var d = 0.5
            while d <= maxDist + 1e-9 {
                if world.contains(p + n * d) { return true }
                d += 0.5
            }
            return false
        }
        @Sendable func inTinyHole(_ p: SIMD3<Double>, _ n: SIMD3<Double>) -> Bool {
            guard hitsAlongNormal(p, n, maxDist: 3.0) else { return false }
            let side = SIMD3<Double>(-n.y, n.x, 0)
            let len = simd_length(side)
            guard len > 1e-6 else { return false }
            let u = side / len, q = p + n * 0.5
            return world.contains(q + u * 1.6) && world.contains(q - u * 1.6)
        }
        // Only this read-only eligibility pass is independent. Join in sample order
        // before sorting so placement, including equal-key ties, stays sequential.
        let ranges = Parallel.ranges(count: candidates.count, size: 512)
        let groups = try Parallel.map(count: ranges.count) { [skipSteepPatches] batch in
            if isCancelled() || Task.isCancelled { throw CancellationError() }
            var eligible = [Candidate](), exempted = [Candidate]()
            for candidate in candidates[ranges[batch]] {
                let p = candidate.point
                // Painted walls can be reached with a leaning tip.
                if !edits.moreSupports.contains(p) {
                    if candidate.downward < sin(selfSupportingFromVertical) { continue }
                    if let hit = world.highestSurface(belowX: p.x, y: p.y, z: p.z-0.05, radius: 0),
                       hit.facesDown || p.z-hit.z < 0.15 { continue }
                    if candidate.downward < normalThreshold {
                        if skipSteepPatches.contains(candidate.patch) || hitsAlongNormal(p, candidate.normal, maxDist: 8) { continue }
                        // A clear 8 mm probe also rules out the 3 mm tiny-hole test.
                    } else if candidate.downward < 0.95 && inTinyHole(p, candidate.normal) { continue }
                }
                if edits.holes.contains(p) || (!s.insideHollow && world.inCavity(p)) { continue }
                // Keep deleted samples for paths through them to the surface beyond.
                let blocked = edits.noSupports.contains(p)
                if blocked || edits.removedReach.contains(p) { exempted.append(candidate) }
                if !blocked { eligible.append(candidate) }
            }
            return (eligible, exempted)
        }
        try check()
        let exempted = groups.flatMap { $0.1 }
        let ordered = groups.flatMap { $0.0 }.sorted { a, b in
            (a.point.z,a.point.y,a.point.x,a.patch)<(b.point.z,b.point.y,b.point.x,b.patch)
        }
        var reinforced:[SIMD3<Double>]=[]
        // Which face each start is on, and the lowest start of each face. Small dips higher up, like the rim of a hole,
        // are starts too, but only the lowest is where the face begins printing.
        var nearby:[SIMD2<Int>:[Int]]=[:]
        if !anchorPoints.isEmpty { for i in ordered.indices { nearby[SIMD2(Int(floor(ordered[i].point.x)),Int(floor(ordered[i].point.y))),default:[]].append(i) } }
        func face(_ p:SIMD3<Double>) -> Int? {
            var best:Int?,distance=1.0
            for dx in -1...1 { for dy in -1...1 { for i in nearby[SIMD2(Int(floor(p.x))+dx,Int(floor(p.y))+dy)] ?? [] {
                let d=simd_distance(ordered[i].point,p)
                if d<distance { distance=d;best=ordered[i].patch }
            } } }
            return best
        }
        let faces=anchorPoints.map(face)
        var lowest:[Int:Double]=[:]
        for (anchor,face) in zip(anchorPoints,faces) { if let face { lowest[face]=min(lowest[face] ?? .infinity,anchor.z) } }
        // The first few millimetres of a face hold everything above them while there's the least to hold with, so tips
        // there sit closer together, whatever the slope.
        // Higher local starts on the same patch also get their own transition. Spatial buckets
        // bound the search; disconnected sheets never inherit another sheet's minimum.
        let transition = SupportNeighborhood.transitionHeight
        var starts: [SIMD3<Int>: [SIMD3<Double>]] = [:]
        for (anchor, patch) in zip(anchorPoints, faces) {
            if let patch { starts[SIMD3(Int(floor(anchor.x/transition)),Int(floor(anchor.y/transition)),patch),default:[]].append(anchor) }
        }
        func startRise(_ c: Candidate) -> Double? {
            var bottom = lowest[c.patch]
            let cell = SIMD2(Int(floor(c.point.x/transition)),Int(floor(c.point.y/transition)))
            for dx in -1...1 { for dy in -1...1 {
                for a in starts[SIMD3(cell.x+dx,cell.y+dy,c.patch)] ?? [] where a.z <= c.point.z+0.01 {
                    if simd_length_squared(SIMD2(a.x-c.point.x,a.y-c.point.y)) <= transition*transition {
                        bottom = max(bottom ?? a.z,a.z)
                    }
                }
            } }
            return bottom.map { max(0,c.point.z-$0) }
        }
        var neighborhood = SupportNeighborhood(world: world, origin: SIMD2(origin.x,origin.y))
        neighborhood.prefetch(points: ordered.map(\.point))
        var localReach: [Double] = []
        localReach.reserveCapacity(ordered.count)
        for (i,c) in ordered.enumerated() {
            if i.isMultiple(of:256) { try check() }
            let slope = 1+1.5*max(0,1-c.downward/normalThreshold)
            let ordinary = faceCover(c.downward)*slope
            // Keep flat-bottom coverage and its protected edge rows. Sloped starts ease out
            // continuously instead of a dense extra pass ending abruptly at 3 mm. On tilted curved starts
            // (without a straight horizontal `lowestRows` crease), cap sideways start reach so thin curved
            // leading rims don't scallop between widely spaced tips.
            let rise = c.downward < 0.98 ? startRise(c) : nil
            let startSpace = !hasLowestCrease
                ? min(startSpacing, max(2 * s.pillarRadius + shaftGap, s.spacing * 0.52))
                : min(startSpacing, s.spacing * 0.65)
            let startSpread = !hasLowestCrease ? 1 + (faceRise(c.downward) - 1) * 0.5 : faceRise(c.downward)
            let reach = SupportNeighborhood.transitionReach(ordinary: ordinary, start: startSpace * startSpread, rise: rise)
            localReach.append(reach*neighborhood.multiplier(at: c.point))
        }
        // Peeling starts at a flat face's edge, so each gets an even row of tips just inside it. Automatic supports that
        // would crowd the row give way to it: its tips hold those places. A hand edit keeps what's there.
        // Two thirds of the spacing the user chose, so the row tightens and loosens with it: 2 mm at the usual 3 mm.
        let edgeSpacing=s.spacing*2/3
        // Keeps tips across a flat face from clumping. Reach is measured along the sampling grid, so it reads a little long:
        // this stays well under it, so an uncovered spot always has room for one.
        let flatDistance=min(s.spacing*2/3,cover*0.85)
        // Edge tracing and the coverage graph both read the same settled samples.
        // Keep their scratch storage serial for very large sample sets.
        let overlap = base == nil && (512...100_000).contains(ordered.count)
        let (edgeRows, graph) = try Parallel.pair(concurrently: overlap, {
            base != nil ? [] : perimeterRow(points:ordered.map(\.point),downward:ordered.map(\.downward),patches:ordered.map(\.patch),
                                            pitch:samplePitch,spacing:edgeSpacing,tilted:s.spacing*2,
                                            steepest:cos(50.0 * .pi/180),closest:2*s.pillarRadius+shaftGap)
        }, { [localReach] in
            try AdaptiveSurfaceCoverage(samples:ordered.enumerated().map { i,c in
                let density=edits.moreSupports.contains(c.point) ? 0.5:1
                return .init(point:c.point,normal:c.normal,patch:c.patch,reach:localReach[i]*density,rise:faceRise(c.downward))
            },pitch:samplePitch,isCancelled:isCancelled)
        })
        let edgeRow=edgeRows.map(\.point)
        if !edgeRow.isEmpty {
            let room=edgeSpacing*0.75
            pillars=Array(pillars.prefix(pinnedCount))+pillars.dropFirst(pinnedCount).filter {pillar in
                let contact=pillar.contactPoint-SIMD3(0,0,lift)
                // On a slight tilt a start marks the very lowest point, which the row sits above and can't replace.
                return !edgeRow.contains {simd_distance($0,contact)<room && abs($0.z-contact.z)<0.01}
            }
            shafts=[:];gridded=0
        }
        var coverage = graph
        for p in pillars {try coverage.register(p.contactPoint-SIMD3(0,0,lift),everySheet:base != nil,isCancelled:isCancelled)}
        // What a deleted support covered stays as the user left it, or coverage would just put another one back.
        for p in deleted {try coverage.register(p,everySheet:true,isCancelled:isCancelled)}
        // Along the edge of a level face each tip keeps a pillar of its own, so the pillars stand in a line that follows the
        // edge too. On a tilt the pillars are tall, and sharing them saves far more resin than the line is worth.
        // Where each goes and whether it's wanted depends only on the part, so that's worked out for all of them first.
        struct EdgeSpot:Sendable { let point:SIMD3<Double>,level:Bool,margin:Double,attempt:Attempt }
        let edgeSpots=try Parallel.map(count:edgeRows.count) { k -> EdgeSpot? in
            let row=edgeRows[k]
            var point=row.point
            // Put it exactly on the surface: a point between samples on a tilted or curved face sits a little off it.
            if let hit=world.lowestSurface(aboveX:point.x,y:point.y,z:point.z-0.4),!hit.facesUp,abs(hit.z-point.z)<0.8 { point.z=hit.z }
            let normal=world.surfaceNormal(near:point) ?? SIMD3(0,0,-1),level=normal.z <= -0.98
            // An edge row belongs where the underside ends over open space, seen from above. Looking a little way out in
            // every direction, it's left out when all that's there is more underside: the same surface carrying on, a step
            // up to a face a few millimetres higher, or a face lower down whose wall holds this edge by the time it prints.
            // A 90° outer side wall overhanging a tilted leading edge has a perpendicular normal (dot < 0.5) and does NOT
            // count as more underside carrying on.
            var free=false
            for k in 0..<8 where !free {
                let angle=Double(k) * .pi/4,dx=1.6*cos(angle),dy=1.6*sin(angle)
                let expected=point.z-(normal.x*dx+normal.y*dy)/min(normal.z,-0.2)
                if let hit=world.lowestSurface(aboveX:point.x+dx,y:point.y+dy,z:expected-0.05),
                   !hit.facesUp,hit.z-expected<stepHeight,
                   let hitNormal=world.surfaceNormal(near:SIMD3(point.x+dx,point.y+dy,hit.z)),
                   simd_dot(normal,hitNormal)>0.5 { continue }
                if world.highestSurface(belowX:point.x+dx,y:point.y+dy,z:expected-0.05,radius:0)?.facesDown == true { continue }
                free=true
            }
            if !free { return nil }
            let creaseMargin = min(s.edgeOffset * 0.2, 0.08)
            let margin = s.edgeOffset + (creaseMargin - s.edgeOffset) * row.crease
            return EdgeSpot(point:point,level:level,margin:margin,
                            attempt:attempt(point,role:.stabilization,preferEdge:row.leading,edgeMargin:margin,edgePull:1.8))
        }
        try check()
        for (row,spot) in zip(edgeRows,edgeSpots) {
            guard let spot else { continue }
            let point=spot.point,level=spot.level,margin=spot.margin
            let edgeDist = level ? 0.02 : (row.leading ? max(0.85, min(row.spacing * 0.55, 1.05)) : row.spacing * 0.6)
            if add(point,role:.stabilization,distance:edgeDist,flat:level,clear:!level,preferEdge:row.leading,edgeMargin:margin,edgePull:1.8,prepared:spot.attempt) {
                try coverage.register(lastPlaced,isCancelled:isCancelled)
                if level {pillars[pillars.count-1].ownPillar=true}
            }
        }
        // A lowest point carries the most pull for the least resin, so a ring of ordinary tips surrounds it. Exact points
        // rather than the sampling grid, so the ring stays even. It only reaches surfaces no steeper than its own tilt limit.
        if base == nil {
            let ring=max(2*s.pillarRadius+shaftGap+0.05,min(lowestPointRing,s.spacing*0.75))
            // Steep self-supporting narrow side walls (rising < 4 mm along their slope) don't get lowest-ring/flank tips.
            func isThinSteepWall(at p:SIMD3<Double>,normal:SIMD3<Double>) -> Bool {
                guard -normal.z < normalThreshold else { return false }
                let up = SIMD3<Double>(0,0,1) - normal * normal.z
                let uLen = simd_length(up)
                guard uLen > 1e-6 else { return false }
                let probe = p + (up / uLen) * 4.0
                guard let hit = world.lowestSurface(aboveX: probe.x, y: probe.y, z: probe.z - 0.5),
                      !hit.facesUp, abs(hit.z - probe.z) < 0.5,
                      let n2 = world.surfaceNormal(near: SIMD3(probe.x, probe.y, hit.z)),
                      simd_dot(normal, n2) > 0.8 else { return true }
                return false
            }
            // A lowest edge also gets a row up each face beside it, this far along the surface.
            for row in lowestRows {
                let side=simd_normalize(SIMD3(-row.along.y,row.along.x,0))
                for point in row.points { for sign in [1.0,-1.0] {
                    try check()
                    let probe=point+side*sign*0.5
                    guard let near=world.lowestSurface(aboveX:probe.x,y:probe.y,z:point.z-0.001),!near.facesUp else { continue }
                    let target=point+side*sign*(ring/sqrt(1+pow((near.z-point.z)/0.5,2)))
                    guard let hit=world.lowestSurface(aboveX:target.x,y:target.y,z:point.z-0.001),!hit.facesUp else { continue }
                    let contact=SIMD3(target.x,target.y,hit.z)
                    guard let normal=world.surfaceNormal(near:contact),-normal.z>=sin(selfSupportingFromVertical),
                          !isThinSteepWall(at: contact, normal: normal) else { continue }
                    if add(contact,role:.stabilization,distance:ring*0.9,clear:true) { try coverage.register(lastPlaced,isCancelled:isCancelled) }
                } }
            }
            for (anchor,face) in zip(anchorPoints,faces) where face.flatMap({ lowest[$0] }).map({ anchor.z<=$0+0.5 }) ?? true {
                try check()
                for k in 0..<6 {
                    let angle=Double(k) * .pi/3,x=anchor.x+ring*cos(angle),y=anchor.y+ring*sin(angle)
                    guard let hit=world.lowestSurface(aboveX:x,y:y,z:anchor.z-0.001),!hit.facesUp,hit.z-anchor.z<=ring,
                          let normal=world.surfaceNormal(near:SIMD3(x,y,hit.z)),
                          -normal.z>=sin(selfSupportingFromVertical),
                          !isThinSteepWall(at: SIMD3(x,y,hit.z), normal: normal) else { continue }
                    let point=SIMD3(x,y,hit.z)
                    if add(point,role:.stabilization,distance:ring*0.9,flat:normal.z <= -0.98,clear:true) { try coverage.register(lastPlaced,isCancelled:isCancelled) }
                }
            }
        }
        // In print order: lowest first, and along each height from one side to the other.
        let printOrder=ordered.indices.sorted {a,b in
            let p=ordered[a].point,q=ordered[b].point,pz=(p.z/0.2).rounded(.down),qz=(q.z/0.2).rounded(.down)
            return (pz,p.y,p.x,a)<(qz,q.y,q.x,b)
        }
        // Samples already proven unreachable by any build-plate overhang pillar (straight, leaning, or detour)
        // never need to be re-probed across neighboring uncovered samples or subsequent fallback attempts.
        var blockedFromBase=Array(repeating:false,count:ordered.count)
        /// Attempts worked out ahead of their turn, by sample.
        var ready:[Int:Attempt]=[:]
        let cores=ProcessInfo.processInfo.activeProcessorCount
        // Where few spots can take a support, nearly all get tried, so it pays to look further ahead.
        var ahead=2*cores
        // On a simple shape an attempt costs less than handing it to another core.
        let looksAhead=world.triangles.count>=2_000
        struct Kind { var role:SLASupports.ContactRole,preferEdge:Bool,distance:Double,flat:Bool,clear:Bool }
        /// The point a ready attempt would lean out from, if a pillar already placed is in its way and that isn't done yet.
        /// Pillars are only ever added, so one in the way stays in the way.
        func crowded(_ i:Int,_ kind:Kind) -> SIMD3<Double>? {
            guard kind.clear,!kind.flat,let made=ready[i],let own=made.pillar else { return nil }
            let spot=ordered[i].point
            var p=spot,pillar=own
            if made.moved != spot {
                if let other=made.other,mayPlace(made.moved,role:kind.role,distance:kind.distance) { p=made.moved;pillar=other }
                else if made.corner && made.other != nil { return nil }
            }
            return made.leaned == p || edits.moreSupports.contains(p) || hasRoom(pillar,atAnyHeight:true) ? nil:p
        }
        func usable(_ i:Int,_ kind:Kind) -> Bool { ready[i].map { $0.role == kind.role && $0.preferEdge == kind.preferEdge } ?? false }
        /// Whether trying sample `i` still has work that could be done ahead.
        func unready(_ i:Int,_ kind:Kind) -> Bool {
            mayPlace(ordered[i].point,role:kind.role,distance:kind.distance) && (!usable(i,kind) || crowded(i,kind) != nil)
        }
        func prepare(_ next:[(Int,Kind)]) throws {
            let missing=next.filter { !usable($0.0,$0.1) }.map { ($0.0,$0.1.role,$0.1.preferEdge) }
            let made=try Parallel.map(count:missing.count) { k -> Attempt in
                attempt(ordered[missing[k].0].point,role:missing[k].1,preferEdge:missing[k].2)
            }
            for (item,value) in zip(missing,made) { ready[item.0]=value }
            if !made.isEmpty { ahead=made.filter { $0.pillar == nil }.count*2>made.count ? min(ahead*2,16*cores):2*cores }
            let blocked=next.compactMap { i,kind in crowded(i,kind).map { (i,$0,kind.role) } }
            let leans=try Parallel.map(count:blocked.count) { k in detours(at:blocked[k].1,role:blocked[k].2,settings:s,world:world) }
            for (item,value) in zip(blocked,leans) { ready[item.0]!.leaned=item.1;ready[item.0]!.leans=value }
        }
        try coverage.fill(inOrder:printOrder,isCancelled:isCancelled) { index,step,counts in
            /// What sort of support a sample takes, and how close it may stand to another.
            func plan(_ index:Int) -> Kind {
                let p=ordered[index].point,demand=analysis.demand(at:p)
                let nearStart=anchorPoints.contains {simd_distance_squared($0,p)<pow(max(3,s.spacing*1.5),2)}
                let role:SLASupports.ContactRole
                // Fast growth is reinforced everywhere. A large part that starts at full size doesn't grow, so
                // it gets an evenly spaced set of stronger contacts across its first layers instead.
                let spaced=demand.growth>2 || !reinforced.contains {simd_distance_squared($0,p)<pow(s.spacing*2,2)}
                if nearStart || (ordered[index].downward < 0.98 && (startRise(ordered[index]).map { $0 < transition } ?? false)) {role = .stabilization}
                else if demand.early && demand.peakArea>100 && spaced {role = .reinforcement}
                else {role = .overhang}
                let downward=ordered[index].downward,flat=downward>=0.98
                let painted=edits.moreSupports.contains(p)
                let distance=painted ? (flat ? cover*0.4:0.02):flat ? min(flatDistance,localReach[index]*0.85):max(1,localReach[index]/(faceRise(downward)*(1+1.5*max(0,1-downward/normalThreshold)))*0.85)
                return Kind(role:role,preferEdge:flat && !painted,distance:distance,flat:flat,clear:true)
            }
            let p=ordered[index].point,own=plan(index),role=own.role
            if looksAhead && unready(index,own) {
                var next=[(index,own)]
                for i in printOrder[(step+1)..<min(step+2048,printOrder.count)] where counts[i] == 0 {
                    if next.count >= ahead { break }
                    let kind=plan(i)
                    if unready(i,kind) { next.append((i,kind)) }
                }
                try prepare(next)
            }
            // A shaft that would overlap a neighbour waits: the fallback below still reaches anything left uncovered.
            let placed=add(p,role:role,distance:own.distance,flat:own.flat,clear:true,preferEdge:own.preferEdge,prepared:ready[index])
            if !placed && lastBuildBlocked && role == .overhang { blockedFromBase[index] = true }
            if placed && role == .reinforcement {reinforced.append(p)}
            return placed ? lastPlaced:nil
        }
        // A witness beside a wall may reject a vertical shaft although a nearby
        // point on the same surface can carry it. Try bounded alternative landings.
        // First keeping a level face's usual spacing. If a spot is still unreached, a tip may stand as close as 1 mm to
        // another: a ledge beside a step can have a tip right next to it on the other level that doesn't hold it. That
        // is tried with its pillar clear of the others, and only then wherever it fits.
        var routeAttempts=0
        var nearest:[Int:[Int]]=[:]
        /// Nearby samples to try for `i`, worked out along with those for the next few still unreached.
        func alternatives(for i:Int) throws -> [Int] {
            if let known=nearest[i] { return known }
            var next:[Int]=[]
            for j in i..<min(i+4096,ordered.count) where coverage.counts[j]==0 && nearest[j]==nil && next.count<256 { next.append(j) }
            for (j,found) in zip(next,try coverage.alternatives(for:next,limit:96,isCancelled:isCancelled)) { nearest[j]=found }
            return nearest[i]!
        }
        for pass in 0..<3 {
            let strict=pass==0
            var tried=Array(repeating:false,count:ordered.count),queued=tried,upcoming=0
            for i in ordered.indices where coverage.counts[i]==0 && routeAttempts<30_000 {
                try check()
                let nearby=try alternatives(for:i)
                for (place,j) in nearby.enumerated() {
                    if blockedFromBase[j] || tried[j] { continue }
                    func kind(_ j:Int) -> Kind {
                        let level=strict && ordered[j].downward>=0.98
                        return Kind(role:.overhang,preferEdge:false,distance:level ? flatDistance:1,flat:level,clear:pass==1)
                    }
                    if looksAhead && unready(j,kind(j)) {
                        // Neighbouring spots share most of their alternatives, so this one's alone are often only a few.
                        var next=[(j,kind(j))]
                        queued[j]=true
                        func gather(_ list:ArraySlice<Int>) {
                            for k in list where !queued[k] && !blockedFromBase[k] && !tried[k] && next.count<ahead {
                                queued[k]=true
                                if unready(k,kind(k)) { next.append((k,kind(k))) }
                            }
                        }
                        gather(nearby[(place+1)...])
                        upcoming=max(upcoming,i+1)
                        while upcoming<ordered.count && next.count<ahead {
                            if coverage.counts[upcoming]==0 { gather(try alternatives(for:upcoming)[...]) }
                            if next.count<ahead { upcoming += 1 }
                        }
                        try prepare(next)
                    }
                    tried[j] = true
                    routeAttempts += 1
                    let p=ordered[j].point,level=strict && ordered[j].downward>=0.98
                    // Never right beside another tip: two that close print as one wide contact, which is hard to break off.
                    if add(p,role:.overhang,distance:level ? flatDistance:1,flat:level,clear:pass==1,prepared:ready[j]) {
                        try coverage.register(lastPlaced,sample:lastPlaced==p ? j:nil,isCancelled:isCancelled)
                        if coverage.counts[i]>0 {break}
                    } else if lastBuildBlocked {
                        blockedFromBase[j] = true
                    }
                    if routeAttempts>=30_000 {break}
                }
            }
        }
        // With Supports on the part on, an underside nothing from the base reaches, big enough to warn about, is held from
        // the part below. Try each uncovered spot and its nearby alternatives so a tight corner still finds open room on a lip.
        if s.onPart {
            for gap in try coverage.unresolvedRegions(overhangDown:normalThreshold,minimumArea:smallestGap,isCancelled:isCancelled) {
                try check()
                if add(gap,role:.overhang,distance:1,lastResort:true) { try coverage.register(lastPlaced,isCancelled:isCancelled) }
            }
            var onPartAttempts = 0
            var triedOnPart = Array(repeating: false, count: ordered.count)
            for i in ordered.indices where coverage.counts[i]==0 && ordered[i].downward>=normalThreshold && onPartAttempts<8_000 {
                try check()
                for j in try alternatives(for:i).prefix(48) {
                    if triedOnPart[j] { continue }
                    triedOnPart[j] = true
                    onPartAttempts += 1
                    let p=ordered[j].point
                    if add(p,role:.overhang,distance:1,lastResort:true,prepared:ready[j]) {
                        try coverage.register(lastPlaced,sample:lastPlaced==p ? j:nil,isCancelled:isCancelled)
                        if coverage.counts[i]>0 { break }
                    }
                    if onPartAttempts>=8_000 { break }
                }
            }
        }
        for start in unreachedStarts {
            try check()
            if points.all.contains(where:{ hypot($0.x-start.point.x,$0.y-start.point.y)<0.5 && $0.z<=start.point.z+0.10 }) { continue }
            if add(start.point,role:.anchor,distance:0.02,area:start.area,lastResort:true) {
                anchorPoints.append(start.point); try coverage.register(start.point,isCancelled:isCancelled)
            } else if start.counted { missingStarts += 1 }
        }
        let unprunedCount=pillars.count
        // Pruning would take away a neighbour the user didn't touch.
        if base == nil { pillars=try coverage.prune(pillars,isCancelled:isCancelled) }
        let prunedCount=unprunedCount-pillars.count
        // Rebuild the contact grid after pruning before bounded island repairs.
        points=PointGrid(cell:max(0.5,cover))
        for p in pillars {points.insert(p.contactPoint-SIMD3(0,0,lift),minimumDistance:0)}
        // With edits this can be what the user asked for, and the warnings below say what it leaves.
        guard !pillars.isEmpty || edits.hasRemovals else { throw ModelError.invalid("Adaptive supports could not find printable contacts. Check mesh winding and orientation.") }
        guard pillars.count<=50_000 else { throw ModelError.invalid("This part would need more than 50,000 adaptive supports.") }
        // Re-slice the actual model together with its pillar profiles. Repair
        // missed starts once, then independently check the replacement result.
        let separate=pillars
        let bundled:(pillars:[SLASupports.Pillar],trunks:[SLASupports.Pillar],branches:[SLASupports.Brace])
        switch s.structure {
        case .lattice: bundled=SupportLattice.build(separate,keepAlone:edits.pins,objects:objects,settings:s,world:world)
        case .branched: bundled=SupportBranches.build(separate,keepAlone:edits.pins,objects:objects,settings:s,world:world)
        case .classic:
            bundled = s.bundling ? SupportBundler.bundle(separate,keepAlone:edits.pins,objects:objects,settings:s,world:world) : (separate,[],[])
        }
        var provisional=SLASupports.Plan(settings:s,lift:lift,pillars:bundled.pillars)
        provisional.trunks=bundled.trunks;provisional.branches=bundled.branches
        let issues = validate ? try AdaptiveSupportValidation.inspect(objects:objects,plan:provisional,thickness:max(thickness,checkStep),pitch:analysis.pitch,starts:analysis.roots.map(\.birth.z),slicer:analysis.slicer,isCancelled:isCancelled) : []
        var repairs=0
        for issue in issues {
            try check()
            let p=issue.point
            guard let hit=world.highestSurface(belowX:p.x,y:p.y,z:p.z+1e-5,radius:0),hit.facesDown else { continue }
            if add(SIMD3(p.x,p.y,hit.z),role:.anchor,distance:0.02,lastResort:true) { repairs += 1;try coverage.register(SIMD3(p.x,p.y,hit.z),isCancelled:isCancelled) }
        }
        // Repairs are extra anchors, added after bundling and never joined to a trunk.
        // Branching and Lattice already route contacts onto regular grids and settle shaft collisions. Classic
        // crowded-sharing would inject off-grid trunks into the grid and corrupt lattice neighbour indexing.
        let routed = bundled.pillars + pillars.dropFirst(separate.count)
        let shared = s.structure == .classic
            ? SupportBundler.sharingWhereCrowded(routed,trunks:bundled.trunks,keepAlone:edits.pins,settings:s,world:world)
            : (pillars: routed, trunks: bundled.trunks)
        var plan=SLASupports.Plan(settings:s,lift:lift,pillars:shared.pillars)
        plan.trunks=shared.trunks;plan.branches=bundled.branches;plan.unbundled=pillars
        // Only a repair or a re-routed shaft changes the validated cross sections.
        let remaining: [AdaptiveSupportValidation.Issue]
        if issues.isEmpty || (repairs == 0 && shared.pillars == bundled.pillars && shared.trunks == bundled.trunks) {
            remaining = issues
        } else {
            remaining = try AdaptiveSupportValidation.inspect(objects: objects, plan: plan, thickness: max(thickness,checkStep),
                pitch: analysis.pitch, starts: analysis.roots.map(\.birth.z), slicer: analysis.slicer, isCancelled: isCancelled)
        }
        missingStarts=remaining.count
        // A patch this small is at most a millimetre or so from where it joins the part, which prints without a tip.
        // One that starts in mid-air is caught separately, whatever its size.
        let gaps=try coverage.unresolvedRegions(overhangDown:normalThreshold,minimumArea:smallestGap,isCancelled:isCancelled)
        let tips=SupportEditRegions.Zones(pillars.map { ($0.contactPoint-SIMD3(0,0,lift),cover) })
        let skipped=exempted.filter { $0.downward>=normalThreshold && !tips.contains($0.point) }
        let skippedClusters=try Self.skippedRegions(from:skipped,pitch:samplePitch,minimumArea:smallestGap,isCancelled:isCancelled)
        plan.objectIDs=Set(objects.map(\.id))
        plan.diagnostics = .init(analysisPitch:analysis.pitch,analyzedLayers:analysis.layers.count,unresolvedStarts:missingStarts,repairedStarts:repairs,unresolvedPoints:remaining.map(\.point),unresolvedSurfaceRegions:gaps.count,unresolvedSurfacePoints:gaps,prunedContacts:prunedCount)
        plan.diagnostics?.skippedOverhangArea=skippedClusters.area
        plan.diagnostics?.skippedOverhangPoints=skippedClusters.points
        plan.diagnostics?.rejectedPins=rejectedPins
        guard !pillars.isEmpty else { return plan }
        let groundedShafts = plan.shafts.filter { !$0.onPart }
        let latticeOrigin: SIMD2<Double>? = s.structure == .lattice ? {
            let b = Bounds(points: objects.flatMap { [$0.worldBounds.minimum, $0.worldBounds.maximum] })
            return SIMD2(Double(b.minimum.x), Double(b.minimum.y))
        }() : nil
        plan.pad=try SupportRaft.layout(centers:groundedShafts.map { SIMD2($0.x,$0.y) },radius:s.padRadius,
                                       height:s.padThickness,pillarRadius:s.pillarRadius,beveled:s.padBevel,
                                       perforated:s.padPerforated,
                                       pillarRadii:groundedShafts.map { $0.shaftRadius ?? s.pillarRadius },
                                       footprints:topology.footprint.map { [$0] } ?? [],
                                       latticeOrigin:latticeOrigin,
                                       latticePitch:s.structure == .lattice ? s.latticeSize : nil,
                                       isCancelled:isCancelled)
        if s.structure == .lattice {
            // The grid braced cell by cell, with standalone pillars (anchors, pins) tied into nearby grid trunks.
            plan.braces=SupportLattice.braces(plan.trunks,standalone:s.bracing ? plan.pillars.filter { !$0.joined } : [],settings:s,lift:lift,world:world)
        } else if s.structure == .branched {
            if s.bracing { plan.braces=SupportBranches.braces(plan.shafts,settings:s,lift:lift,world:world) }
        } else if s.bracing { plan.braces=SLASupports.braces(for:plan.shafts,settings:s,lift:lift,world:world) }
        if s.structure == .branched && s.bracing {
            let grounded = plan
            if SupportBranches.supportCrowns(&plan,world:world) > 0, validate {
                let crownIssues = try AdaptiveSupportValidation.inspect(objects:objects,plan:plan,thickness:max(thickness,checkStep),pitch:analysis.pitch,starts:analysis.roots.map(\.birth.z),slicer:analysis.slicer,isCancelled:isCancelled)
                // Fail closed if the actual resulting layer geometry introduces an unsupported start.
                if !crownIssues.isEmpty { plan = grounded }
            }
        }
        try check()
        return plan
    }

    /// Topology identity prevents contacts on adjacent disconnected sheets being
    /// treated as interchangeable. Quantized vertices also support unwelded STL/OBJ and split edges.
    static func downwardPatches(_ triangles:SupportGeometry.Triangles,welded:SupportGeometry.WeldedCorners,isCancelled:@Sendable () -> Bool) throws -> [Int32] {
        // Every root is the lowest triangle number in its patch, whatever order the joins happen in.
        // Welded vertices are numbered as they're first met, so those a piece of the mesh meets first are a run of numbers
        // only it writes. Joins through a vertex an earlier piece met are few, and wait until the pieces are done.
        let ids=welded.ids,pieces=Parallel.pieces(count:triangles.count)
        let highest=try Parallel.map(count:pieces.count) { piece -> Int32 in
            var top:Int32 = -1
            for corner in pieces[piece].lowerBound*3..<pieces[piece].upperBound*3 { top=max(top,ids[corner]) }
            return top
        }
        var bases:[Int32]=[],next:Int32=0
        for top in highest { bases.append(next);next=max(next,top+1) }
        let begins=bases
        var parent:[Int32]=Parallel.array(count:triangles.count) { range,out in for i in range { out[i]=Int32(i) } }
        var first=[Int32](repeating:-1,count:welded.vertexCount)
        @Sendable func root(_ i:Int32,_ parent:UnsafeMutablePointer<Int32>) -> Int32 {
            var i=i
            while parent[Int(i)] != i { parent[Int(i)]=parent[Int(parent[Int(i)])];i=parent[Int(i)] }
            return i
        }
        @Sendable func join(_ i:Int32,_ vertex:Int,_ parent:UnsafeMutablePointer<Int32>,_ first:UnsafeMutablePointer<Int32>) {
            if first[vertex] >= 0 { let x=root(i,parent),y=root(first[vertex],parent);parent[Int(max(x,y))]=min(x,y) } else { first[vertex]=i }
        }
        let count=triangles.count
        try parent.withUnsafeMutableBufferPointer { parentBuffer in try first.withUnsafeMutableBufferPointer { firstBuffer in
            guard let parentBase=parentBuffer.baseAddress,let firstBase=firstBuffer.baseAddress else { return }
            let parents=Parallel.Shared(parentBase),firsts=Parallel.Shared(firstBase)
            let waiting=try Parallel.map(count:pieces.count) { piece -> [(Int32,Int32)] in
                var later:[(Int32,Int32)]=[]
                for i in pieces[piece] {
                    if i.isMultiple(of:65_536) && isCancelled() {throw CancellationError()}
                    let t=triangles[i]
                    guard simd_cross(t.1-t.0,t.2-t.0).z < -1e-12 else { continue }
                    for corner in 3*i..<3*i+3 {
                        if ids[corner]<begins[piece] { later.append((Int32(i),ids[corner])) }
                        else { join(Int32(i),Int(ids[corner]),parents.pointer,firsts.pointer) }
                    }
                }
                return later
            }
            if isCancelled() || Task.isCancelled {throw CancellationError()}
            for (i,vertex) in waiting.joined() { join(i,Int(vertex),parentBase,firstBase) }
            // A parent never has a higher number, so by the time a triangle is reached its parent already points at the root.
            for i in 0..<count { parentBase[i]=parentBase[Int(parentBase[i])] }
        } }
        return parent
    }

    private static func minimumClusters(minima:SupportGeometry.LocalMinima,welded:SupportGeometry.WeldedCorners) -> [Topology.Cluster] {
        var parent=Array(minima.points.indices)
        func root(_ x:Int) -> Int { var x=x;while parent[x] != x { parent[x]=parent[parent[x]];x=parent[x] };return x }
        for n in minima.joined.lazy.map({ Int($0) }) {
            for (i,j) in [(0,1),(1,2),(2,0)] {
                let a=Int(minima.index[Int(welded.ids[3*n+i])]),b=Int(minima.index[Int(welded.ids[3*n+j])])
                if a >= 0 && b >= 0 { let x=root(a),y=root(b);parent[max(x,y)]=min(x,y) }
            }
        }
        // A group's root is its lowest member, so it's always met first and groups come out in the order of their roots.
        var groups: [Topology.Cluster] = [], place = [Int32](repeating: -1, count: parent.count)
        for i in minima.points.indices {
            let key = root(i), p = minima.points[i]
            if place[key] < 0 {
                place[key] = Int32(groups.count)
                groups.append(.init(lo: p, hi: p, lowest: p))
            } else {
                let group = groups[Int(place[key])], q = group.lowest
                let lowest = (p.z,p.y,p.x) < (q.z,q.y,q.x) ? p : q
                groups[Int(place[key])] = .init(lo: simd_min(group.lo,p), hi: simd_max(group.hi,p), lowest: lowest)
            }
        }
        return groups
    }
    /// Groups overhang samples left unsupported by user edits into connected patches, keeping only patches at least
    /// `minimumArea` mm² (matching automatic overhang checks) and returning each patch's lowest point and total area.
    private static func skippedRegions(from skipped: [Candidate], pitch: Double, minimumArea: Double,
                                       isCancelled: () -> Bool) throws -> (points: [SIMD3<Double>], area: Double) {
        guard !skipped.isEmpty else { return ([], 0) }
        let ordered = skipped.sorted { ($0.point.z, $0.point.y, $0.point.x, $0.patch) < ($1.point.z, $1.point.y, $1.point.x, $1.patch) }
        let link = max(pitch * 2.2, 0.5)
        func cell(_ p: SIMD3<Double>) -> SIMD3<Int> {
            SIMD3(Int(floor(p.x / link)), Int(floor(p.y / link)), Int(floor(p.z / link)))
        }
        var grid: [SIMD3<Int>: [Int]] = [:]
        grid.reserveCapacity(ordered.count)
        for (i, c) in ordered.enumerated() { grid[cell(c.point), default: []].append(i) }
        var visited = Array(repeating: false, count: ordered.count)
        var points: [SIMD3<Double>] = [], area = 0.0, steps = 0
        for start in ordered.indices where !visited[start] {
            if isCancelled() || Task.isCancelled { throw CancellationError() }
            visited[start] = true
            var stack = [start], count = 0, lowest = ordered[start].point
            while let i = stack.popLast() {
                steps += 1
                if steps.isMultiple(of: 1024) && (isCancelled() || Task.isCancelled) { throw CancellationError() }
                count += 1
                let a = ordered[i]
                if (a.point.z, a.point.y, a.point.x) < (lowest.z, lowest.y, lowest.x) { lowest = a.point }
                let g = cell(a.point)
                for dx in -1...1 { for dy in -1...1 { for dz in -1...1 {
                    for j in grid[SIMD3(g.x + dx, g.y + dy, g.z + dz)] ?? [] where !visited[j] {
                        let b = ordered[j]
                        if simd_distance(a.point, b.point) <= link && simd_dot(a.normal, b.normal) > 0.3 {
                            visited[j] = true; stack.append(j)
                        }
                    }
                } } }
            }
            let patchArea = Double(count) * pitch * pitch
            if patchArea >= minimumArea {
                points.append(lowest)
                area += patchArea
            }
        }
        return (points, area)
    }
}

/// Remembers unedited plans. A separate copy can use the same contacts translated
/// in XY. Slicers and the analysis grids themselves stay in their original frame.
final class AdaptivePlanMemo: @unchecked Sendable {
    static let shared = AdaptivePlanMemo()
    // Keep the pose key, without retaining the source meshes and all their
    // spatial indices for every previously planned part.
    private struct Part: Equatable {
        let id, geometry: UUID
        let shell: UUID?
        let transform: Transform
        let adjustments: PartAdjustments
        let visible: Bool

        init(_ part: SceneObject) {
            id = part.id
            geometry = part.mesh.geometryID
            shell = part.innerShell?.geometryID
            transform = part.transform
            adjustments = part.adjustments
            visible = part.isVisible
        }
    }
    private struct Item {
        var parts: [Part], thickness: Double, analysis: AdaptiveSupportAnalysis
        var plans: [(settings: SLASupports.Settings,plan: SLASupports.Plan)] = []
        func matches(_ objects: [SceneObject], _ thickness: Double) -> Bool {
            self.thickness == thickness && parts.count == objects.count && zip(parts,objects).allSatisfy {
                !$1.hollowIsPending && $0 == Part($1)
            }
        }
    }
    private var items: [Item] = [], lock = NSLock()
    // A preset change or a drag settling at the same pose needs the same ray
    // index and topology. Keep at most one, capped at 1/32 of RAM and 512 MiB.
    private typealias Prepared = (SupportGeometry, AdaptiveSupportPlanner.Topology)
    private var lastGeometry: (parts: [Part], value: Prepared)?
    func prepared(objects: [SceneObject]) -> (SupportGeometry, AdaptiveSupportPlanner.Topology)? {
        guard !objects.contains(where: { $0.hollowIsPending }) else { return nil }
        let parts = objects.map(Part.init)
        return lock.withLock {
            if lastGeometry?.parts != parts { lastGeometry = nil }
            return lastGeometry?.value
        }
    }
    func remember(world: SupportGeometry, topology: AdaptiveSupportPlanner.Topology, objects: [SceneObject]) {
        let limit = min(512 * 1024 * 1024, Int(ProcessInfo.processInfo.physicalMemory / 32))
        guard world.byteCount + topology.byteCount <= limit, !objects.contains(where: { $0.hollowIsPending }) else { return }
        let parts = objects.map(Part.init)
        lock.withLock { lastGeometry = (parts, (world, topology)) }
    }
    private static let capacity = 4
    func analysis(objects: [SceneObject], thickness: Double, compute: () throws -> AdaptiveSupportAnalysis) throws -> AdaptiveSupportAnalysis {
        lock.lock()
        let known = items.first { $0.matches(objects,thickness) }?.analysis
        lock.unlock()
        if let known { return known }
        let value = try compute()
        lock.lock(); defer { lock.unlock() }
        if !items.contains(where: { $0.matches(objects,thickness) }) {
            items.append(Item(parts: objects.map(Part.init), thickness: thickness, analysis: value))
            // A four-pose cache of dense plates can retain gigabytes. Always keep
            // the current analysis for hand edits, and evict older heavy poses first.
            while items.count > 1 && (items.count > Self.capacity ||
                items.reduce(0, { $0 + $1.analysis.slicer.indexBytes }) > 192 * 1024 * 1024) {
                items.removeFirst()
            }
        }
        return value
    }
    // An exact match lets the layer preview share the support analysis geometry.
    // No layer data is reused: preview resolution and physical heights remain independent.
    func slicer(objects: [SceneObject], thickness: Double) -> MeshSlicer? {
        lock.lock(); defer { lock.unlock() }
        return items.first { $0.matches(objects, thickness) }?.analysis.slicer
    }
    /// The plan this part gets with no edits.
    func plan(objects: [SceneObject], thickness: Double, settings: SLASupports.Settings) -> SLASupports.Plan? {
        let match = lock.withLock { () -> (SLASupports.Plan, SIMD3<Float>?)? in
            if let known = items.first(where: { $0.matches(objects,thickness) })?.plans.first(where: { $0.settings == settings }) {
                return (known.plan, nil)
            }
            // Only independent, single-part groups can move without changing
            // their neighbours. Compare the actual geometry, including any shell.
            guard objects.count == 1, !objects[0].hollowIsPending else { return nil }
            let copy = Part(objects[0])
            for item in items where item.thickness == thickness && item.parts.count == 1 {
                let source = item.parts[0]
                guard source.id != copy.id, source.geometry == copy.geometry, source.shell == copy.shell,
                      source.adjustments == copy.adjustments, source.visible == copy.visible,
                      let known = item.plans.first(where: { $0.settings == settings }) else { continue }
                var moved = source.transform
                moved.position.x = copy.transform.position.x
                moved.position.y = copy.transform.position.y
                guard moved == copy.transform else { continue }
                return (known.plan, moved.position - source.transform.position)
            }
            return nil
        }
        guard let (base, translation) = match else { return nil }
        guard let translation else { return base }
        var plan = base.placed(by: SupportPlacement(translation: translation))
        // Near an edge a different route may be needed to keep the feet on the plate.
        let half = BuildPlate.size / 2
        guard plan.shafts.allSatisfy({ p in
            p.onPart || (abs(p.x) + settings.padRadius <= Double(half.x) && abs(p.y) + settings.padRadius <= Double(half.y))
        }) else { return nil }
        plan.objectIDs = [objects[0].id]
        return plan
    }
    func remember(plan: SLASupports.Plan, objects: [SceneObject], thickness: Double, settings: SLASupports.Settings) {
        lock.lock(); defer { lock.unlock() }
        guard let i = items.firstIndex(where: { $0.matches(objects,thickness) }),
              !items[i].plans.contains(where: { $0.settings == settings }) else { return }
        items[i].plans.append((settings,plan))
        if items[i].plans.count > Self.capacity { items[i].plans.removeFirst() }
    }
}

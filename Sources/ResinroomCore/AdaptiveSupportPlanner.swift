import Foundation
import simd

/// Native adaptive V1: geometry/ancestry heuristics with explicit analysis resolution.
/// No mechanical force margins or print-success certification are inferred from connectivity.
enum AdaptiveSupportPlanner {
    struct Candidate { var point: SIMD3<Double>; var downward: Double;var normal:SIMD3<Double>;var patch:Int }
    /// Plans contacts, then raises them until the supports reaching the pad meet the area target for the
    /// part's largest layer. Half the increase goes to tip size and half to density. The target is a
    /// provisional geometric ratio, not a force calculation.
    static func plan(_ objects:[SceneObject],settings:SLASupports.Settings,thickness:Double,
                     isCancelled:@Sendable () -> Bool) throws -> SLASupports.Plan {
        if isCancelled() || Task.isCancelled { throw CancellationError() }
        let world = SupportGeometry(objects)
        let analysis = try AdaptiveSupportAnalysis(objects:objects,thickness:thickness,isCancelled:isCancelled)
        let target = analysis.peakLayerArea/settings.contactAreaRatio
        var effective = settings
        // Density is settled from the part alone, so one hand edit can't reshuffle every other support.
        let edited = objects.contains { $0.supports?.edits.isEmpty == false }
        let unedited = !edited ? objects : objects.map { object in
            var copy = object; copy.supports?.edits = .init(); return copy
        }
        var plan = try contacts(unedited,settings:effective,thickness:thickness,world:world,analysis:analysis,isCancelled:isCancelled)
        func area(_ plan:SLASupports.Plan) -> Double {
            plan.pillars.filter { !$0.onPart }.reduce(0) { $0 + .pi*pow($1.tipRadius ?? settings.tipRadius,2) }
        }
        // Within 5% is close enough for a provisional target, and each pass replans the part.
        for _ in 0..<3 where area(plan)<target*0.95 && effective.spacing>minimumSpacing {
            let step = pow(target/max(area(plan),1e-6),0.25)
            effective.tipRadius = min(effective.pillarRadius*0.8,effective.tipRadius*step)
            effective.spacing = max(minimumSpacing,effective.spacing/step)
            plan = try contacts(unedited,settings:effective,thickness:thickness,world:world,analysis:analysis,isCancelled:isCancelled)
        }
        if edited { plan = try contacts(objects,settings:effective,thickness:thickness,world:world,analysis:analysis,isCancelled:isCancelled) }
        plan.settings = settings // Consumers and caches key on what the user chose.
        let contactArea = area(plan)
        plan.diagnostics?.contactArea = contactArea
        plan.diagnostics?.contactAreaTarget = target
        plan.diagnostics?.largestFlatStep = analysis.largestFlatStep
        return plan
    }
    static let minimumSpacing = 1.5

    private static func contacts(_ objects:[SceneObject],settings s:SLASupports.Settings,thickness:Double,
                                 world:SupportGeometry,analysis:AdaptiveSupportAnalysis,
                                 isCancelled:@Sendable () -> Bool) throws -> SLASupports.Plan {
        func check() throws { if isCancelled() || Task.isCancelled { throw CancellationError() } }
        try check()
        let bounds = Bounds(points:objects.flatMap { [$0.worldBounds.minimum,$0.worldBounds.maximum] })
        let lift=s.padThickness+s.elevation,cover=s.spacing*0.75
        let origin=SIMD3<Double>(bounds.minimum)
        var points=PointGrid(cell:max(0.5,cover)),pillars:[SLASupports.Pillar]=[]
        var anchorPoints:[SIMD3<Double>]=[]
        var missingStarts=0
        let edits=SupportEditRegions(objects:objects,reach:cover)

        @discardableResult func add(_ p:SIMD3<Double>,role:SLASupports.ContactRole,distance:Double,area:Double?=nil,pinned:Bool=false) -> Bool {
            let anchor=role == .anchor, strong=anchor || role == .reinforcement
            if !pinned && edits.blocks(p,anchor:anchor) { return false }
            let tipBase = strong ? max(0.3,s.tipRadius*1.5) : (role == .stabilization ? s.tipRadius:s.tipRadius*0.75)
            let stemBase = strong ? s.maximumPillarRadius : (role == .stabilization ? s.pillarRadius:s.pillarRadius*0.8)
            let stem=min(s.maximumPillarRadius,max(0.35,stemBase)+min(0.15,max(0,p.z)*0.0015))
            // A tiny start should not acquire a touchpoint wider than its own sampled footprint.
            let tip=min(stem*0.8,min(1,max(0.075,min(tipBase,area.map { sqrt($0/Double.pi)*0.7 } ?? tipBase))))
            let hit=world.highestSurface(belowX:p.x,y:p.y,z:p.z-0.05,radius:0)
            if hit?.facesDown == true { return false } // Hidden inside an overlapping solid.
            let top=p.z+lift,bottom=hit.map { $0.z+lift } ?? s.padThickness
            if hit != nil && top-bottom<0.15 { return false } // A tiny existing gap needs no separate pillar.
            guard top>bottom+1e-4 else { return false }
            // Extend the tip into the solid, bounded by the local wall thickness.
            let above=world.lowestSurface(aboveX:p.x,y:p.y,z:p.z+1e-5)
            let engagement=min(0.1,min(thickness*1.5,above.map { max(0.001,($0.z-p.z)*0.3) } ?? 0.1))
            var pillar=SLASupports.Pillar(x:p.x,y:p.y,top:top+engagement,bottom:bottom,onPart:hit != nil)
            pillar.tipRadius=tip;pillar.shaftRadius=stem;pillar.role=role;pillar.contactZ=top
            if let hit {
                let lower=world.highestSurface(belowX:p.x,y:p.y,z:hit.z-1e-5,radius:0)
                let overlap=min(0.075,lower.map { max(0.001,(hit.z-$0.z)*0.3) } ?? 0.075)
                pillar.bottom -= overlap
            }
            // Check the tapered cross-section, rather than a full-radius shaft
            // at the contact. Short internal supports can be two meeting cones.
            guard world.isClear(pillar,settings:s,lift:lift,lowerContact:bottom-lift,upperContact:p.z) else { return false }
            guard points.insert(p,minimumDistance:distance) else { return false }
            pillars.append(pillar)
            return true
        }

        // The user's own supports come first, so nothing automatic takes their place.
        var rejectedPins=0
        for pin in edits.pins where !add(pin,role:.stabilization,distance:0.02,pinned:true) { rejectedPins += 1 }

        // Collapse flat minimum patches before placing their first anchor. Triangle
        // tessellation vertices on one plateau must not become independent anchors.
        for cluster in minimumClusters(world) {
            try check()
            let lo=cluster.reduce(cluster[0],simd_min),hi=cluster.reduce(cluster[0],simd_max)
            let center=(lo+hi)/2
            let representative:SIMD3<Double>
            if let hit=world.lowestSurface(aboveX:center.x,y:center.y,z:center.z-0.001),!hit.facesUp,abs(hit.z-center.z)<0.002 {
                representative=SIMD3(center.x,center.y,hit.z)
            } else {
                representative=cluster.min { ($0.z,$0.y,$0.x)<($1.z,$1.y,$1.x) }!
            }
            let footprint=(hi.x-lo.x)*(hi.y-lo.y)
            if add(representative,role:.anchor,distance:0.02,area:footprint>1e-8 ? footprint:nil) { anchorPoints.append(representative) }
        }
        // A separate island beginning above the plate gets an essential contact too.
        // Coarse-grid births are snapped back to actual downward mesh surfaces.
        for root in analysis.roots {
            try check()
            let p=root.birth
            guard let hit=world.highestSurface(belowX:p.x,y:p.y,z:p.z+1e-5,radius:0),hit.facesDown else { continue }
            let contact=SIMD3(p.x,p.y,hit.z)
            if anchorPoints.contains(where:{ simd_distance($0,contact)<analysis.pitch*1.5 }) { continue }
            if add(contact,role:.anchor,distance:0.02,area:root.initialArea) { anchorPoints.append(contact) }
            else if !points.all.contains(where:{simd_distance($0,contact)<s.spacing}) { missingStarts += 1 }
        }

        // A long lowest edge prints first as a thin strip, and one anchor would hold it only at its centre.
        // Give it a protected row of contacts. Edges of flat bottoms are left to surface coverage below.
        let flatFaces=world.triangles.filter { t in
            let n=simd_cross(t.1-t.0,t.2-t.0),length=simd_length(n)
            return length>1e-12 && -n.z/length>cos(5.0 * .pi/180)
        }
        for (a,b) in world.localMinima().edges {
            try check()
            // Geometric, so a flat bottom gets the same supports however it is triangulated.
            let middle=(a+b)/2
            if flatFaces.contains(where:{ SupportGeometry.height(of:$0,x:middle.x,y:middle.y).map { abs($0-middle.z)<1e-4 } ?? false }) { continue }
            let steps=max(Int((simd_distance(a,b)/s.spacing).rounded(.up)),1)
            for i in 0...steps { add(a+(b-a)*(Double(i)/Double(steps)),role:.stabilization,distance:s.spacing/2) }
        }

        // Physical surface sampling, not one seed per triangle.
        // Same planar surface with a different triangulation gets the same samples.
        let samplePitch=min(0.75,cover/2),normalThreshold=cos(s.overhangAngle * .pi/180)
        let patches=try downwardPatches(world,isCancelled:isCancelled)
        struct SampleKey:Hashable {var point:SIMD3<Int64>;var patch:Int}
        var samples:[SampleKey:Candidate]=[:],sampleWork=0
        for (index,t) in world.triangles.enumerated() {
            if index.isMultiple(of:1024) { try check() }
            let n=simd_cross(t.1-t.0,t.2-t.0),length=simd_length(n)
            guard length>1e-12 else { continue }
            let down = -n.z/length
            guard down>1e-4 else { continue }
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
            guard work<=20_000_000-Double(sampleWork) else {throw ModelError.invalid("Adaptive surface sampling exceeds its work budget. Split the model or reduce its scale.")}
            sampleWork += Int(work)
            for x in x0...x1 {for y in y0...y1 {
                if samples.count.isMultiple(of:1024) {try check()}
                guard samples.count<=1_000_000 else {throw ModelError.invalid("Adaptive surface coverage exceeds its sample budget. Split the model.")}
                let xy=SIMD2(origin[u]+Double(x)*samplePitch,origin[v]+Double(y)*samplePitch)
                if let z=SupportGeometry.height(of:triangle,x:xy.x,y:xy.y) {
                    var p=SIMD3<Double>.zero;p[u]=xy.x;p[v]=xy.y;p[axis]=z
                    let key=SampleKey(point:SIMD3(Int64((p.x*100_000).rounded()),Int64((p.y*100_000).rounded()),Int64((p.z*100_000).rounded())),patch:patches[index])
                    if samples[key]?.downward ?? -1 < down {samples[key]=Candidate(point:p,downward:down,normal:n/length,patch:patches[index])}
                }
            }}
            guard samples.count<=1_000_000 else { throw ModelError.invalid("Adaptive surface coverage exceeds its work budget. Split the part or use a larger spacing.") }
        }
        var eligible:[Candidate]=[],exempted:[Candidate]=[]
        for (i,candidate) in samples.values.enumerated() {
            if i.isMultiple(of:1024) {try check()}
            let p=candidate.point
            if let hit=world.highestSurface(belowX:p.x,y:p.y,z:p.z-0.05,radius:0),hit.facesDown || p.z-hit.z<0.15 {continue}
            if edits.exempts(p) { exempted.append(candidate) } else { eligible.append(candidate) }
        }
        let ordered=eligible.sorted {a,b in
            (a.point.z,a.point.y,a.point.x,a.patch)<(b.point.z,b.point.y,b.point.x,b.patch)
        }
        var reinforced:[SIMD3<Double>]=[]
        var coverage=try AdaptiveSurfaceCoverage(samples:ordered.map { c in
            let slope=1+1.5*max(0,1-c.downward/normalThreshold)
            let density=edits.moreSupports.contains(c.point) ? 0.5:1
            return .init(point:c.point,normal:c.normal,patch:c.patch,reach:cover*slope*density)
        },pitch:samplePitch,isCancelled:isCancelled)
        for p in pillars {try coverage.register(SIMD3(p.x,p.y,(p.contactZ ?? p.top)-lift),isCancelled:isCancelled)}
        try coverage.fill(isCancelled:isCancelled) { index in
            let p=ordered[index].point,demand=analysis.demand(at:p)
            let nearStart=anchorPoints.contains {simd_distance_squared($0,p)<pow(max(3,s.spacing*1.5),2)}
            let role:SLASupports.ContactRole
            // Fast growth is reinforced everywhere. A large part that starts at full size doesn't grow, so
            // it gets an evenly spaced set of stronger contacts across its first layers instead.
            let spaced=demand.growth>2 || !reinforced.contains {simd_distance_squared($0,p)<pow(s.spacing*2,2)}
            if nearStart {role = .stabilization}
            else if demand.early && demand.peakArea>100 && spaced {role = .reinforcement}
            else {role = .overhang}
            let placed=add(p,role:role,distance:0.02)
            if placed && role == .reinforcement {reinforced.append(p)}
            return placed
        }
        // A witness beside a wall may reject a vertical shaft although a nearby
        // point on the same surface can carry it. Try bounded alternative landings.
        var routeAttempts=0
        for i in ordered.indices where coverage.counts[i]==0 && routeAttempts<20_000 {
            try check()
            for j in try coverage.alternatives(for:i,isCancelled:isCancelled).prefix(32) {
                routeAttempts += 1
                let p=ordered[j].point
                if add(p,role:.overhang,distance:0.02) {
                    try coverage.register(p,sample:j,isCancelled:isCancelled)
                    if coverage.counts[i]>0 {break}
                }
                if routeAttempts>=20_000 {break}
            }
        }
        let unprunedCount=pillars.count
        pillars=try coverage.prune(pillars,isCancelled:isCancelled)
        let prunedCount=unprunedCount-pillars.count
        // Rebuild the contact grid after pruning before bounded island repairs.
        points=PointGrid(cell:max(0.5,cover))
        for p in pillars {points.insert(SIMD3(p.x,p.y,(p.contactZ ?? p.top)-lift),minimumDistance:0)}
        // With edits this can be what the user asked for, and the warnings below say what it leaves.
        guard !pillars.isEmpty || edits.hasRemovals else { throw ModelError.invalid("Adaptive supports could not find printable contacts. Check mesh winding and orientation.") }
        guard pillars.count<=50_000 else { throw ModelError.invalid("This part would need more than 50,000 adaptive supports.") }
        // Re-slice the actual model together with its pillar profiles. Repair
        // missed starts once, then independently check the replacement result.
        let provisional=SLASupports.Plan(settings:s,lift:lift,pillars:pillars)
        let issues=try AdaptiveSupportValidation.inspect(objects:objects,plan:provisional,thickness:thickness,pitch:analysis.pitch,isCancelled:isCancelled)
        var repairs=0
        for issue in issues {
            try check()
            let p=issue.point
            guard let hit=world.highestSurface(belowX:p.x,y:p.y,z:p.z+1e-5,radius:0),hit.facesDown else { continue }
            if add(SIMD3(p.x,p.y,hit.z),role:.anchor,distance:0.02) { repairs += 1;try coverage.register(SIMD3(p.x,p.y,hit.z),isCancelled:isCancelled) }
        }
        var plan=SLASupports.Plan(settings:s,lift:lift,pillars:pillars)
        let remaining = issues.isEmpty ? [] : try AdaptiveSupportValidation.inspect(objects:objects,plan:plan,thickness:thickness,pitch:analysis.pitch,isCancelled:isCancelled)
        missingStarts=remaining.count
        let gaps=try coverage.unresolvedRegions(isCancelled:isCancelled)
        let tips=SupportEditRegions.Zones(pillars.map { (SIMD3($0.x,$0.y,($0.contactZ ?? $0.top)-lift),cover) })
        let skipped=exempted.filter { $0.downward>=normalThreshold && !tips.contains($0.point) }
        plan.objectIDs=Set(objects.map(\.id))
        plan.diagnostics = .init(analysisPitch:analysis.pitch,analyzedLayers:analysis.layers.count,unresolvedStarts:missingStarts,repairedStarts:repairs,unresolvedPoints:remaining.map(\.point),unresolvedSurfaceRegions:gaps.count,unresolvedSurfacePoints:gaps,prunedContacts:prunedCount)
        plan.diagnostics?.skippedOverhangArea=Double(skipped.count)*samplePitch*samplePitch
        plan.diagnostics?.rejectedPins=rejectedPins
        guard !pillars.isEmpty else { return plan }
        plan.pad=try SupportRaft.layout(centers:pillars.filter { !$0.onPart }.map { SIMD2($0.x,$0.y) },radius:s.padRadius,
                                       height:s.padThickness,pillarRadius:s.maximumPillarRadius,beveled:s.padBevel,isCancelled:isCancelled)
        if s.bracing { plan.braces=SLASupports.braces(for:pillars,settings:s,lift:lift,world:world) }
        try check()
        return plan
    }

    /// Topology identity prevents contacts on adjacent disconnected sheets being
    /// treated as interchangeable. Quantized vertices also support unwelded STL/OBJ and split edges.
    private static func downwardPatches(_ world:SupportGeometry,isCancelled:() -> Bool) throws -> [Int] {
        func key(_ p:SIMD3<Double>) -> SIMD3<Int64> {SIMD3(Int64((p.x*1e4).rounded()),Int64((p.y*1e4).rounded()),Int64((p.z*1e4).rounded()))}
        var parent=Array(world.triangles.indices),vertices:[SIMD3<Int64>:Int]=[:]
        func root(_ i:Int) -> Int {var i=i;while parent[i] != i {i=parent[i]};return i}
        for (i,t) in world.triangles.enumerated() where simd_cross(t.1-t.0,t.2-t.0).z < -1e-12 {
            if i.isMultiple(of:1024) && (isCancelled() || Task.isCancelled) {throw CancellationError()}
            for p in [t.0,t.1,t.2] {
                let vertex=key(p)
                if let j=vertices[vertex] {let x=root(i),y=root(j);parent[max(x,y)]=min(x,y)} else {vertices[vertex]=i}
            }
        }
        return parent.indices.map {root($0)}
    }

    private static func minimumClusters(_ world:SupportGeometry) -> [[SIMD3<Double>]] {
        let minima=world.localMinima()
        func key(_ p:SIMD3<Double>) -> SIMD3<Int64> { SIMD3(Int64((p.x*1e4).rounded()),Int64((p.y*1e4).rounded()),Int64((p.z*1e4).rounded())) }
        let indices=Dictionary(uniqueKeysWithValues:minima.points.enumerated().map { (key($0.element),$0.offset) })
        var parent=Array(minima.points.indices)
        func root(_ x:Int) -> Int { var x=x;while parent[x] != x { x=parent[x] };return x }
        for triangle in world.triangles {
            for (a,b) in [(triangle.0,triangle.1),(triangle.1,triangle.2),(triangle.2,triangle.0)] {
                if let a=indices[key(a)],let b=indices[key(b)] { let x=root(a),y=root(b);parent[max(x,y)]=min(x,y) }
            }
        }
        var groups:[Int:[SIMD3<Double>]]=[:]
        for i in minima.points.indices { groups[root(i),default:[]].append(minima.points[i]) }
        return groups.keys.sorted().map { groups[$0]! }
    }
}

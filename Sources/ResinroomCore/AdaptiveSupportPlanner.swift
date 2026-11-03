import Foundation
import simd

/// Native adaptive V1: geometry/ancestry heuristics with explicit analysis resolution.
/// No mechanical force margins or print-success certification are inferred from connectivity.
enum AdaptiveSupportPlanner {
    struct Candidate { var point: SIMD3<Double>; var downward: Double }
    static func plan(_ objects:[SceneObject],settings s:SLASupports.Settings,thickness:Double,
                     isCancelled:@Sendable () -> Bool) throws -> SLASupports.Plan {
        func check() throws { if isCancelled() || Task.isCancelled { throw CancellationError() } }
        try check()
        let world = SupportGeometry(objects)
        let analysis = try AdaptiveSupportAnalysis(objects:objects,thickness:thickness,isCancelled:isCancelled)
        let bounds = Bounds(points:objects.flatMap { [$0.worldBounds.minimum,$0.worldBounds.maximum] })
        let lift=s.padThickness+s.elevation,cover=s.spacing*0.75
        let origin=SIMD2(Double(bounds.minimum.x),Double(bounds.minimum.y))
        var points=PointGrid(cell:max(0.5,cover)),pillars:[SLASupports.Pillar]=[]
        var anchorPoints:[SIMD3<Double>]=[]
        var missingStarts=0

        @discardableResult func add(_ p:SIMD3<Double>,role:SLASupports.ContactRole,distance:Double,area:Double?=nil) -> Bool {
            let anchor=role == .anchor, strong=anchor || role == .reinforcement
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

        // Physical XY sampling of downward surfaces, not one seed per triangle.
        // Same planar surface with a different triangulation gets the same samples.
        let samplePitch=min(0.75,cover/2),normalThreshold=cos(s.overhangAngle * .pi/180)
        var samples:[SIMD3<Int64>:Candidate]=[:]
        for (index,t) in world.triangles.enumerated() {
            if index.isMultiple(of:1024) { try check() }
            let n=simd_cross(t.1-t.0,t.2-t.0),length=simd_length(n)
            guard length>1e-12 else { continue }
            let down = -n.z/length
            guard down>1e-4 else { continue }
            let lo=simd_min(simd_min(t.0,t.1),t.2),hi=simd_max(simd_max(t.0,t.1),t.2)
            let x0=Int(ceil((lo.x-origin.x)/samplePitch)),x1=Int(floor((hi.x-origin.x)/samplePitch))
            let y0=Int(ceil((lo.y-origin.y)/samplePitch)),y1=Int(floor((hi.y-origin.y)/samplePitch))
            guard x0<=x1,y0<=y1 else { continue }
            for x in x0...x1 { for y in y0...y1 {
                let xy=origin+SIMD2(Double(x),Double(y))*samplePitch
                if let z=SupportGeometry.height(of:t,x:xy.x,y:xy.y) {
                    let key=SIMD3(Int64(x),Int64(y),Int64((z*100_000).rounded()))
                    if samples[key]?.downward ?? -1 < down { samples[key]=Candidate(point:SIMD3(xy.x,xy.y,z),downward:down) }
                }
            } }
            guard samples.count<=1_000_000 else { throw ModelError.invalid("Adaptive surface coverage exceeds its work budget. Split the part or use a larger spacing.") }
        }
        let ordered=samples.values.sorted { a,b in
            (a.point.z,a.point.y,a.point.x)<(b.point.z,b.point.y,b.point.x)
        }
        for (index,candidate) in ordered.enumerated() {
            if index.isMultiple(of:1024) { try check() }
            let p=candidate.point,demand=analysis.demand(at:p)
            let nearStart=anchorPoints.contains { simd_distance_squared($0,p)<pow(max(3,s.spacing*1.5),2) }
            let role:SLASupports.ContactRole
            if nearStart { role = .stabilization }
            else if demand.early && demand.peakArea>100 && demand.growth>2 { role = .reinforcement }
            else { role = .overhang }
            let slope=1+1.5*max(0,1-candidate.downward/normalThreshold)
            let separation=role == .stabilization ? min(cover,1.5) : (role == .reinforcement ? cover*0.8:cover*slope)
            add(p,role:role,distance:separation)
        }
        guard !pillars.isEmpty else { throw ModelError.invalid("Adaptive supports could not find printable contacts. Check mesh winding and orientation.") }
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
            if add(SIMD3(p.x,p.y,hit.z),role:.anchor,distance:0.02) { repairs += 1 }
        }
        var plan=SLASupports.Plan(settings:s,lift:lift,pillars:pillars)
        let remaining = issues.isEmpty ? [] : try AdaptiveSupportValidation.inspect(objects:objects,plan:plan,thickness:thickness,pitch:analysis.pitch,isCancelled:isCancelled)
        missingStarts=remaining.count
        plan.objectIDs=Set(objects.map(\.id))
        plan.diagnostics = .init(analysisPitch:analysis.pitch,analyzedLayers:analysis.layers.count,unresolvedStarts:missingStarts,repairedStarts:repairs,unresolvedPoints:remaining.map(\.point))
        plan.pad=try SupportRaft.layout(centers:pillars.filter { !$0.onPart }.map { SIMD2($0.x,$0.y) },radius:s.padRadius,
                                       height:s.padThickness,pillarRadius:s.maximumPillarRadius,beveled:s.padBevel,isCancelled:isCancelled)
        if s.bracing { plan.braces=SLASupports.braces(for:pillars,settings:s,lift:lift,world:world) }
        try check()
        return plan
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

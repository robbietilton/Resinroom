import Foundation
import simd

/// Lets nearby tall supports share one trunk: each tip runs from its contact down to a trunk on a hexagonal grid.
/// Fewer shafts means less resin, a smaller pad and easier removal. Contacts don't move, so surface coverage is
/// unaffected. A trunk is the same width as any other pillar. Member count and reach are provisional until test prints.
enum SupportBundler {
    /// Below this, a shaft costs little and a straight support is simpler.
    static let minimumHeight = 8.0
    static let maximumMembers = 6
    /// Shared pillars stand at least this far apart, in mm.
    static let gridPitch = 9.0
    /// Tips lean at most this far from vertical on the way to a trunk.
    static let lean = 45.0 * .pi/180
    /// How far off square to the surface a fallback tip may arrive (tightened to 45° so cones never graze slopes and weld tags).
    static let maximumOffSquare = 45.0 * .pi/180

    static func bundle(_ pillars: [SLASupports.Pillar], keepAlone pinned: [SIMD3<Double>], objects: [SceneObject],
                       settings s: SLASupports.Settings, world: SupportGeometry)
    -> (pillars: [SLASupports.Pillar], trunks: [SLASupports.Pillar], branches: [SLASupports.Brace]) {
        guard pillars.count >= 2 else { return (pillars,[],[]) }
        let lift = s.padThickness+s.elevation, down = SIMD3<Double>(0,0,lift)
        // Anchored to the parts, not the plate, so moving them doesn't change the result.
        let bounds = Bounds(points: objects.flatMap { [$0.worldBounds.minimum,$0.worldBounds.maximum] })
        let origin = SIMD2(Double(bounds.minimum.x),Double(bounds.minimum.y)), pitch = max(s.spacing*2,gridPitch), rowPitch = pitch*sqrt(3)/2
        func center(_ row: Int, _ column: Int) -> SIMD2<Double> {
            origin+SIMD2((Double(column)+(row.isMultiple(of: 2) ? 0:0.5))*pitch,Double(row)*rowPitch)
        }
        func cell(_ p: SIMD2<Double>) -> SIMD2<Int> {
            let nearRow = Int(((p.y-origin.y)/rowPitch).rounded())
            var best = SIMD2(nearRow,0), distance = Double.infinity
            for row in nearRow-1...nearRow+1 {
                let column = Int(((p.x-origin.x)/pitch-(row.isMultiple(of: 2) ? 0:0.5)).rounded())
                let d = simd_distance_squared(center(row,column),p)
                if d < distance { distance = d; best = SIMD2(row,column) }
            }
            return best
        }
        // Keep the planner's crisp 2 mm normal-aligned tip cone and run a full-diameter branch rod down to the hex
        // trunk at ≤ 45°, falling back to a single direct leaning cone only when height or clearance prevents it.
        func route(_ p: SLASupports.Pillar, to axis: SIMD2<Double>) -> (tip: SLASupports.Pillar, rods: [SLASupports.Brace], trunkTop: Double)? {
            let f = SupportBranches.foot(p, settings: s)
            let run = hypot(axis.x - f.x, axis.y - f.y)
            let stem = p.tipShoulderRadius(settings: s)
            let joinZ = f.z - max(run / tan(lean), run < 0.05 ? 0 : 0.8)
            if joinZ > s.padThickness + minimumHeight / 2 {
                var rods: [SLASupports.Brace] = []
                var clear = true
                if let stub = SupportBranches.stubRod(p, settings: s) {
                    let l = simd_distance(stub.low, stub.high)
                    var checked = stub
                    if l > 1e-6 { checked.high -= (stub.high - stub.low) / l * min(0.6, l / 2) }
                    if world.isClear(checked, radius: stem + 0.45, lift: lift) { rods.append(stub) }
                    else { clear = false }
                }
                if clear && (run >= 0.05 || f.z - joinZ > 1e-6) {
                    let rod = SLASupports.Brace(low: SIMD3(axis.x, axis.y, joinZ), high: f, radius: stem)
                    let l = simd_distance(rod.low, rod.high)
                    var checked = rod
                    if p.head == nil, l > 1e-6 { checked.high -= (rod.high - rod.low) / l * min(0.6, l / 2) }
                    if world.isClear(checked, radius: stem + 0.45, lift: lift) { rods.append(rod) }
                    else { clear = false }
                }
                if clear {
                    var joinedTip = SupportBranches.joined(p, at: f, settings: s)
                    if rods.isEmpty { joinedTip.x = axis.x; joinedTip.y = axis.y }
                    return (joinedTip, rods, joinZ)
                }
            }
            if let direct = branch(p, to: axis, settings: s, world: world), direct.top > s.padThickness + minimumHeight / 2 {
                return (direct, [], direct.top)
            }
            return nil
        }
        struct Member { var index: Int, tip: SLASupports.Pillar, rods: [SLASupports.Brace], trunkTop: Double, reach: Double }
        var cells: [SIMD2<Int>: [Member]] = [:]
        for (i,p) in pillars.enumerated() where !p.onPart && !p.ownPillar && (p.role == .overhang || p.role == .stabilization) {
            let contact = p.contactPoint, surface = contact-down
            guard contact.z-s.padThickness >= minimumHeight,
                  !pinned.contains(where: { simd_distance($0,surface) < 0.01 }) else { continue }
            let key = cell(SIMD2(contact.x,contact.y)), axis = center(key.x,key.y)
            let reach = simd_distance(axis,SIMD2(contact.x,contact.y))
            guard let routed = route(p, to: axis) else { continue }
            cells[key,default: []].append(Member(index: i,tip: routed.tip,rods: routed.rods,trunkTop: routed.trunkTop,reach: reach))
        }
        var result = pillars, trunks: [SLASupports.Pillar] = [], branches: [SLASupports.Brace] = []
        // Where every pillar stands, so a shared one is never put where it would overlap a pillar that isn't joining it.
        let room = 4*s.pillarRadius
        var standing: [SIMD2<Int>: [Int]] = [:]
        for (i,p) in pillars.enumerated() where !p.onPart { standing[SIMD2(Int(floor(p.x/room)),Int(floor(p.y/room))),default: []].append(i) }
        for key in cells.keys.sorted(by: { ($0.x,$0.y) < ($1.x,$1.y) }) {
            let members = cells[key]!.sorted { ($0.reach,$0.index) < ($1.reach,$1.index) }.prefix(maximumMembers)
            guard members.count >= 2 else { continue }
            let axis = center(key.x,key.y), stem = members.map { pillars[$0.index].shaftRadius ?? s.pillarRadius }.max() ?? s.pillarRadius
            let radius = stem
            let high = members.map(\.trunkTop).max()!+radius*0.5
            let joining = Set(members.map(\.index)), home = SIMD2(Int(floor(axis.x/room)),Int(floor(axis.y/room)))
            var crowded = false
            for dx in -1...1 { for dy in -1...1 { for i in standing[home &+ SIMD2(dx,dy)] ?? [] where !joining.contains(i) {
                if hypot(pillars[i].x-axis.x,pillars[i].y-axis.y) < radius+(pillars[i].shaftRadius ?? s.pillarRadius) { crowded = true }
            } } }
            if crowded { continue }
            let halfX = Double(BuildPlate.size.x/2), halfY = Double(BuildPlate.size.y/2)
            guard abs(axis.x)+s.padRadius <= halfX,abs(axis.y)+s.padRadius <= halfY,
                  world.highestSurface(belowX: axis.x,y: axis.y,z: high-lift,radius: 0) == nil else { continue }
            var trunk = SLASupports.Pillar(x: axis.x,y: axis.y,top: high,bottom: s.padThickness,onPart: false)
            trunk.shaftRadius = radius; trunk.tipRadius = radius; trunk.isTrunk = true
            guard world.isClear(trunk,settings: s,lift: lift,lowerContact: s.padThickness-lift,upperContact: high-lift+s.tipLength) else { continue }
            trunks.append(trunk)
            for member in members {
                result[member.index] = member.tip
                branches += member.rods
            }
        }
        return (result,trunks,branches)
    }
    /// A tip rebuilt as a branch running to a shared pillar at `axis`. Nil if it can't get there within the lean limit
    /// or would approach the surface at too steep a grazing angle.
    static func branch(_ p: SLASupports.Pillar, to axis: SIMD2<Double>, settings s: SLASupports.Settings, world: SupportGeometry) -> SLASupports.Pillar? {
        let lift = s.padThickness+s.elevation, down = SIMD3<Double>(0,0,lift)
        let contact = p.contactPoint, surface = contact-down
        let reach = simd_distance(axis,SIMD2(contact.x,contact.y))
        let stem = p.tipShoulderRadius(settings: s), tip = p.tipRadius ?? s.tipRadius, length = max(s.tipLength,stem*3.0)
        let drop = max(reach/tan(lean),sqrt(max(0,length*length-reach*reach)))
        let knee = SIMD3(axis.x,axis.y,surface.z-drop), out = simd_normalize(knee-surface)
        if let normal = world.surfaceNormal(near: surface), simd_dot(out, normal) < cos(maximumOffSquare) { return nil }
        guard knee.z+lift > s.padThickness+0.5,
              AdaptiveSupportPlanner.tipIsClear(from: surface,out: out,length: simd_distance(knee,surface),tip: tip,stem: stem,world: world) else { return nil }
        var q = p
        q.x = axis.x; q.y = axis.y; q.top = knee.z+lift; q.bottom = q.top; q.joined = true; q.contactZ = contact.z
        q.head = .init(knee: knee+down,contact: contact,tip: contact-out*AdaptiveSupportPlanner.leaningTipDepth(at: surface,out: out,settings: s,world: world))
        return q
    }
    /// Pillars that would stand overlapping fuse into a lump that's hard to break off. Each such group becomes one
    /// pillar instead, with every tip a short branch from it. This runs whether or not sharing is turned on.
    static func sharingWhereCrowded(_ pillars: [SLASupports.Pillar], trunks: [SLASupports.Pillar], keepAlone pinned: [SIMD3<Double>] = [],
                                    settings s: SLASupports.Settings, world: SupportGeometry) -> (pillars: [SLASupports.Pillar], trunks: [SLASupports.Pillar]) {
        var pillars = pillars, trunks = trunks
        let lift = s.padThickness+s.elevation, cellSize = 4*s.pillarRadius
        struct Shaft { var pillar: Int?, trunk: Int?, at: SIMD2<Double>, radius: Double }
        for _ in 0..<4 {
            var shafts: [Shaft] = []
            // Manual contacts and load-bearing starts keep their original load path.
            // Crowded sharing must not tilt an anchor away from its first printed layer.
            for (i,p) in pillars.enumerated() where !p.joined && !p.onPart && p.role != .anchor && p.role != .reinforcement && !pinned.contains(where: { simd_distance($0,p.contactPoint-SIMD3(0,0,lift)) < 0.01 }) { shafts.append(Shaft(pillar: i,trunk: nil,at: SIMD2(p.x,p.y),radius: p.shaftRadius ?? s.pillarRadius)) }
            for (i,t) in trunks.enumerated() { shafts.append(Shaft(pillar: nil,trunk: i,at: SIMD2(t.x,t.y),radius: t.shaftRadius ?? s.pillarRadius)) }
            var parent = Array(shafts.indices), cells: [SIMD2<Int>: [Int]] = [:]
            func root(_ index: Int) -> Int { var i = index; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
            for (i,a) in shafts.enumerated() {
                let home = SIMD2(Int(floor(a.at.x/cellSize)),Int(floor(a.at.y/cellSize)))
                for dx in -1...1 { for dy in -1...1 { for j in cells[home &+ SIMD2(dx,dy)] ?? []
                where simd_distance(a.at,shafts[j].at) < a.radius+shafts[j].radius {
                    let x = root(i), y = root(j); if x != y { parent[max(x,y)] = min(x,y) }
                } } }
                cells[home,default: []].append(i)
            }
            var groups: [Int: [Int]] = [:]
            for i in shafts.indices { groups[root(i),default: []].append(i) }
            var changed = false
            for key in groups.keys.sorted() where groups[key]!.count > 1 {
                let group = groups[key]!, hosts = group.compactMap { shafts[$0].trunk }, members = group.compactMap { shafts[$0].pillar }
                guard hosts.count <= 1 else { continue }
                // The shared pillar goes where one of them already stands, earliest placed first: those are the ones in rows
                // along an edge, and keeping them put keeps the row of pillars straight. Between them is the last resort.
                let places = hosts.first.map { [SIMD2(trunks[$0].x,trunks[$0].y)] }
                    ?? members.map { SIMD2(pillars[$0].x,pillars[$0].y) }+[members.reduce(SIMD2<Double>.zero) { $0+SIMD2(pillars[$1].x,pillars[$1].y) }/Double(members.count)]
                var axis = places[0], branches: [(Int,SLASupports.Pillar)] = []
                for place in places where branches.count < members.count {
                    let found = members.compactMap { m in branch(pillars[m],to: place,settings: s,world: world).map { (m,$0) } }
                    if found.count > branches.count { axis = place; branches = found }
                }
                // Leaning tips whose pillars landed almost on the same spot: one pillar there carries them all, and each tip
                // stays exactly as it was, since its foot already sits on that pillar.
                var standsWhereOneStood = false
                // The usual way works only if the tips can reach the shared pillar and that pillar has room to stand.
                var usual = branches.count >= (hosts.isEmpty ? 2:1)
                if usual, hosts.isEmpty {
                    let top = branches.map(\.1.top).max()!+s.pillarRadius*0.5
                    var trial = SLASupports.Pillar(x: axis.x,y: axis.y,top: top,bottom: s.padThickness,onPart: false)
                    trial.shaftRadius = s.pillarRadius; trial.tipRadius = s.pillarRadius; trial.isTrunk = true
                    usual = world.highestSurface(belowX: axis.x,y: axis.y,z: top-lift,radius: 0) == nil &&
                        world.isClear(trial,settings: s,lift: lift,lowerContact: s.padThickness-lift,upperContact: top-lift+s.tipLength)
                }
                if !usual, hosts.isEmpty {
                    branches = []
                    // It stands where the most central of them already stood, which is known to be clear.
                    let middle = places[places.count-1]
                    let leaning = members.filter { pillars[$0].head != nil }
                    if let host = leaning.min(by: { hypot(pillars[$0].x-middle.x,pillars[$0].y-middle.y) < hypot(pillars[$1].x-middle.x,pillars[$1].y-middle.y) }) {
                        let spot = SIMD2(pillars[host].x,pillars[host].y)
                        let near = leaning.filter { hypot(pillars[$0].x-spot.x,pillars[$0].y-spot.y) <= s.pillarRadius*0.75 }
                        if near.count >= 2 {
                            axis = spot; standsWhereOneStood = true
                            branches = near.map { m in
                                var q = pillars[m]
                                q.x = spot.x; q.y = spot.y; q.top = q.head!.knee.z; q.bottom = q.top; q.joined = true
                                return (m,q)
                            }
                        }
                    }
                }
                guard branches.count >= (hosts.isEmpty ? 2:1) else { continue }
                let high = branches.map(\.1.top).max()!+s.pillarRadius*0.5
                if let host = hosts.first {
                    var taller = trunks[host]; taller.top = max(taller.top,high)
                    guard world.isClear(taller,settings: s,lift: lift,lowerContact: s.padThickness-lift,upperContact: taller.top-lift+s.tipLength) else { continue }
                    trunks[host] = taller
                } else {
                    var trunk = SLASupports.Pillar(x: axis.x,y: axis.y,top: high,bottom: s.padThickness,onPart: false)
                    trunk.shaftRadius = s.pillarRadius; trunk.tipRadius = s.pillarRadius; trunk.isTrunk = true
                    guard standsWhereOneStood || (world.highestSurface(belowX: axis.x,y: axis.y,z: high-lift,radius: 0) == nil &&
                          world.isClear(trunk,settings: s,lift: lift,lowerContact: s.padThickness-lift,upperContact: high-lift+s.tipLength)) else { continue }
                    trunks.append(trunk)
                }
                for (m,joined) in branches { pillars[m] = joined }
                changed = true
            }
            if !changed { break }
        }
        return (pillars,trunks)
    }
}

import Foundation
import simd

/// The Lattice structure (Supports › Advanced › Structure): pillars stand on an even square grid under the part, each
/// tip branches to its nearest one, and neighbouring pillars are braced to each other all the way up. It crushes and
/// snaps off easily, so supports come away quickly and are less likely to take the part's surface with them. Tips stay
/// where planning put them, so coverage is the same as Classic. Grid size is provisional until test prints.
enum SupportLattice {
    /// Tips lower than this (mm above the pad) keep a straight pillar of their own: there's no room to branch.
    static let minimumHeight = 3.0

    static func build(_ pillars: [SLASupports.Pillar], keepAlone pinned: [SIMD3<Double>], objects: [SceneObject],
                      settings s: SLASupports.Settings, world: SupportGeometry)
    -> (pillars: [SLASupports.Pillar], trunks: [SLASupports.Pillar]) {
        guard !pillars.isEmpty else { return (pillars, []) }
        let lift = s.padThickness+s.elevation, down = SIMD3<Double>(0,0,lift), size = s.latticeSize
        // Anchored to the parts, not the plate, so moving them doesn't change the result.
        let bounds = Bounds(points: objects.flatMap { [$0.worldBounds.minimum,$0.worldBounds.maximum] })
        let origin = SIMD2(Double(bounds.minimum.x),Double(bounds.minimum.y))
        func node(_ key: SIMD2<Int>) -> SIMD2<Double> { origin+SIMD2(Double(key.x),Double(key.y))*size }
        func key(_ p: SIMD2<Double>) -> SIMD2<Int> { SIMD2(Int(((p.x-origin.x)/size).rounded()),Int(((p.y-origin.y)/size).rounded())) }
        // Each tip that can branches to its nearest grid pillar, the row along an edge too. Starts carry the most, so
        // they keep their own pillar, as do placed supports, supports standing on the part, and ones too low to branch.
        var members: [SIMD2<Int>: [(index: Int, branch: SLASupports.Pillar)]] = [:]
        for (i,p) in pillars.enumerated() where !p.onPart && p.role != .anchor && !p.joined && !p.isTrunk {
            let contact = p.contactPoint
            guard contact.z-s.padThickness >= minimumHeight,
                  !pinned.contains(where: { simd_distance($0,contact-down) < 0.01 }) else { continue }
            let home = key(SIMD2(contact.x,contact.y))
            guard let branch = SupportBundler.branch(p,to: node(home),settings: s,world: world) else { continue }
            members[home,default: []].append((i,branch))
        }
        var result = pillars, trunks: [SLASupports.Pillar] = []
        // A grid pillar never stands overlapping a pillar that stays: one not branching to any grid pillar.
        let room = 4*s.pillarRadius, branching = Set(members.values.flatMap { $0.map(\.index) })
        var standing: [SIMD2<Int>: [Int]] = [:]
        for (i,p) in pillars.enumerated() where !p.onPart && !branching.contains(i) {
            standing[SIMD2(Int(floor(p.x/room)),Int(floor(p.y/room))),default: []].append(i)
        }
        let halfX = Double(BuildPlate.size.x/2), halfY = Double(BuildPlate.size.y/2)
        for home in members.keys.sorted(by: { ($0.x,$0.y) < ($1.x,$1.y) }) {
            let group = members[home]!, axis = node(home), radius = s.pillarRadius
            let joining = Set(group.map(\.index)), cell = SIMD2(Int(floor(axis.x/room)),Int(floor(axis.y/room)))
            var crowded = false
            for dx in -1...1 { for dy in -1...1 { for i in standing[cell &+ SIMD2(dx,dy)] ?? [] where !joining.contains(i) {
                if hypot(pillars[i].x-axis.x,pillars[i].y-axis.y) < radius+(pillars[i].shaftRadius ?? s.pillarRadius) { crowded = true }
            } } }
            let high = group.map(\.branch.top).max()!+radius*0.5
            guard !crowded,abs(axis.x)+s.padRadius <= halfX,abs(axis.y)+s.padRadius <= halfY,
                  world.highestSurface(belowX: axis.x,y: axis.y,z: high-lift,radius: 0) == nil else { continue }
            var trunk = SLASupports.Pillar(x: axis.x,y: axis.y,top: high,bottom: s.padThickness,onPart: false)
            trunk.shaftRadius = radius; trunk.tipRadius = radius; trunk.isTrunk = true
            guard world.isClear(trunk,settings: s,lift: lift,lowerContact: s.padThickness-lift,upperContact: high-lift+s.tipLength) else { continue }
            trunks.append(trunk)
            for member in group { result[member.index] = member.branch; result[member.index].ownPillar = false }
        }
        return (result,trunks)
    }

    /// Every pair of neighbouring grid pillars braced to each other all the way up, each brace one lattice cell high.
    static func braces(_ trunks: [SLASupports.Pillar], settings s: SLASupports.Settings, lift: Double, world: SupportGeometry) -> [SLASupports.Brace] {
        var at: [SIMD2<Int>: Int] = [:]
        for (i,t) in trunks.enumerated() { at[SIMD2(Int((t.x/s.latticeSize).rounded()),Int((t.y/s.latticeSize).rounded()))] = i }
        var pairs: [(Int,Int)] = []
        for (cell,i) in at.sorted(by: { ($0.key.x,$0.key.y) < ($1.key.x,$1.key.y) }) {
            for step in [SIMD2(1,0),SIMD2(0,1)] { if let j = at[cell &+ step] { pairs.append((i,j)) } }
        }
        return pairs.flatMap { SLASupports.braces(between: trunks[$0.0],trunks[$0.1],settings: s,lift: lift,world: world,minimumHeight: s.latticeSize) }
    }
}

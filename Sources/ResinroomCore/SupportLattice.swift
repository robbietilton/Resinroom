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
        // Validate trunks before replacing any original shaft. A rejected group keeps its original
        // pillars, which can in turn block another group. Resolve those dependencies to a fixed point.
        let homes = members.keys.sorted { ($0.x,$0.y) < ($1.x,$1.y) }
        var candidates: [SIMD2<Int>: SLASupports.Pillar] = [:]
        let halfX = Double(BuildPlate.size.x/2), halfY = Double(BuildPlate.size.y/2)
        for home in homes {
            let group = members[home]!, axis = node(home)
            let radius = max(s.pillarRadius,group.map { pillars[$0.index].shaftRadius ?? s.pillarRadius }.max() ?? s.pillarRadius)
            let high = group.map(\.branch.top).max()!+radius*0.5
            guard abs(axis.x)+s.padRadius <= halfX,abs(axis.y)+s.padRadius <= halfY,
                  world.highestSurface(belowX: axis.x,y: axis.y,z: high-lift,radius: 0) == nil else { continue }
            var trunk = SLASupports.Pillar(x: axis.x,y: axis.y,top: high,bottom: s.padThickness,onPart: false)
            trunk.shaftRadius = radius; trunk.tipRadius = radius; trunk.isTrunk = true
            guard world.isClear(trunk,settings: s,lift: lift,lowerContact: s.padThickness-lift,upperContact: high-lift+s.tipLength) else { continue }
            candidates[home] = trunk
        }
        let maxRadius = max(s.pillarRadius,pillars.map { $0.shaftRadius ?? s.pillarRadius }.max() ?? s.pillarRadius)
        let room = max(0.01,2*maxRadius)
        func cell(_ x: Double, _ y: Double) -> SIMD2<Int> { SIMD2(Int(floor(x/room)),Int(floor(y/room))) }
        var standing: [SIMD2<Int>: [Int]] = [:], owner: [Int: SIMD2<Int>] = [:]
        for home in homes where candidates[home] != nil {
            for member in members[home]! { owner[member.index] = home }
        }
        for (i,p) in pillars.enumerated() where !p.onPart && !p.joined {
            standing[cell(p.x,p.y),default: []].append(i)
        }
        var dependents: [SIMD2<Int>: Set<SIMD2<Int>>] = [:], rejected = Set<SIMD2<Int>>()
        for home in homes {
            guard let trunk = candidates[home] else { continue }
            let c = cell(trunk.x,trunk.y), radius = trunk.shaftRadius!
            for dx in -1...1 { for dy in -1...1 { for i in standing[c &+ SIMD2(dx,dy)] ?? [] {
                let p = pillars[i]
                guard owner[i] != home,
                      hypot(p.x-trunk.x,p.y-trunk.y) < radius+(p.shaftRadius ?? s.pillarRadius) else { continue }
                if let other = owner[i] { dependents[other,default: []].insert(home) }
                else { rejected.insert(home) }
            } } }
        }
        var queue = homes.filter { rejected.contains($0) }, cursor = 0
        while cursor < queue.count {
            let home = queue[cursor]; cursor += 1
            for other in dependents[home] ?? [] where rejected.insert(other).inserted { queue.append(other) }
        }
        var result = pillars, trunks: [SLASupports.Pillar] = []
        for home in homes where !rejected.contains(home) {
            guard let trunk = candidates[home] else { continue }
            trunks.append(trunk)
            for member in members[home]! { result[member.index] = member.branch; result[member.index].ownPillar = false }
        }
        return (result,trunks)
    }

    /// Internal target vertical brace-cell height, independent of horizontal lattice pitch.
    /// This is conservative initial calibration, not a Formlabs material profile.
    static let verticalCellHeight = 4.0

    /// Neighboring grid pillars are braced at the independent height target, subject to a minimum brace angle.
    static func braces(_ trunks: [SLASupports.Pillar], settings s: SLASupports.Settings, lift: Double, world: SupportGeometry) -> [SLASupports.Brace] {
        guard let first = trunks.first else { return [] }
        // Subtract a grid node before rounding. World-space half-cell ties on opposite sides of
        // zero round apart and used to break a neighbour connection when the model was translated.
        var at: [SIMD2<Int>: Int] = [:]
        for (i,t) in trunks.enumerated() {
            at[SIMD2(Int(((t.x-first.x)/s.latticeSize).rounded()),Int(((t.y-first.y)/s.latticeSize).rounded()))] = i
        }
        var pairs: [(Int,Int)] = []
        for (cell,i) in at.sorted(by: { ($0.key.x,$0.key.y) < ($1.key.x,$1.key.y) }) {
            for step in [SIMD2(1,0),SIMD2(0,1)] { if let j = at[cell &+ step] { pairs.append((i,j)) } }
        }
        return pairs.flatMap { SLASupports.braces(between: trunks[$0.0],trunks[$0.1],settings: s,lift: lift,world: world,minimumHeight: min(s.latticeSize, verticalCellHeight), maximumCellHeight: verticalCellHeight) }
    }
}

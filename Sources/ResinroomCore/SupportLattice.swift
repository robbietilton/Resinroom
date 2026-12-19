import Foundation
import simd

/// The Lattice structure, the only one the app uses: pillars stand on an even square grid under the part, each
/// tip branches to its nearest clear grid pillar (keeping its crisp normal-aligned tip cone whenever height allows),
/// neighbouring grid pillars are braced all the way up to `braceGap` below the part, and tall standalone pillars
/// (anchors, manual pins) are tied directly into the adjacent grid trunks.
enum SupportLattice {
    /// Tips lower than this (mm above the pad) keep a straight pillar of their own: there's no room to branch.
    static let minimumHeight = 3.0
    /// Branches from a grid trunk to a tip's foot lean at most 45° from vertical.
    static let branchLean = 45.0 * .pi / 180
    /// Internal target vertical brace-cell height, independent of horizontal lattice pitch.
    static let verticalCellHeight = 4.0
    /// Minimum brace inclination above horizontal (40°). Prevents drooping 30° rods on wider lattice pitches.
    static let minimumBraceAngle = 40.0 * .pi / 180

    private struct RoutedMember {
        var index: Int
        var tip: SLASupports.Pillar
        var rods: [SLASupports.Brace]
        var trunkTop: Double
    }

    static func build(_ pillars: [SLASupports.Pillar], keepAlone pinned: [SIMD3<Double>], objects: [SceneObject],
                      settings s: SLASupports.Settings, world: SupportGeometry)
    -> (pillars: [SLASupports.Pillar], trunks: [SLASupports.Pillar], branches: [SLASupports.Brace]) {
        guard !pillars.isEmpty else { return (pillars, [], []) }
        let lift = s.padThickness + s.elevation, down = SIMD3<Double>(0, 0, lift), size = s.latticeSize
        // Anchored to the parts, not the plate, so moving them doesn't change the result.
        let bounds = Bounds(points: objects.flatMap { [$0.worldBounds.minimum, $0.worldBounds.maximum] })
        let origin = SIMD2(Double(bounds.minimum.x), Double(bounds.minimum.y))
        func node(_ key: SIMD2<Int>) -> SIMD2<Double> { origin + SIMD2(Double(key.x), Double(key.y)) * size }
        func key(_ p: SIMD2<Double>) -> SIMD2<Int> { SIMD2(Int(((p.x - origin.x) / size).rounded()), Int(((p.y - origin.y) / size).rounded())) }
        let halfX = Double(BuildPlate.size.x / 2), halfY = Double(BuildPlate.size.y / 2)

        /// Routes `p` to grid node `axis`. Prefers keeping `p`'s normal-aligned short tip cone with a full-diameter
        /// branch rod from `axis` to `foot(p)` (PreForm-style); falls back to a direct leaning cone when the contact is
        /// too close to the pad for a separate rod (e.g. flat undersides at default 4.5 mm elevation).
        func route(_ p: SLASupports.Pillar, to axis: SIMD2<Double>) -> (tip: SLASupports.Pillar, rods: [SLASupports.Brace], trunkTop: Double)? {
            let f = SupportBranches.foot(p, settings: s)
            let stem = p.tipShoulderRadius(settings: s)
            let run = hypot(axis.x - f.x, axis.y - f.y)
            let joinZ = run < 0.05 ? f.z : f.z - max(0.5, run / tan(branchLean))
            if joinZ >= s.padThickness + 1.0 {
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
                    let joinedTip = SupportBranches.joined(p, at: f, settings: s)
                    // When the tip sits directly on the grid axis with no diagonal rod, record the trunk axis on the tip
                    // so pruning and direct-shaft checks know which trunk holds it.
                    if rods.isEmpty {
                        var direct = joinedTip
                        direct.x = axis.x; direct.y = axis.y
                        return (direct, [], joinZ)
                    }
                    return (joinedTip, rods, joinZ)
                }
            }
            if let direct = SupportBundler.branch(p, to: axis, settings: s, world: world) {
                return (direct, [], direct.top)
            }
            return nil
        }

        // Candidate grid keys for a contact: nearest first, then the other 3 corners of its enclosing grid square
        // (only used if the nearest node is blocked by the part or off-square, never jumping across unrelated cells).
        func candidateHomes(for p: SIMD2<Double>) -> [SIMD2<Int>] {
            let primary = key(p)
            let fx = (p.x - origin.x) / size, fy = (p.y - origin.y) / size
            let sx = fx >= Double(primary.x) ? 1 : -1, sy = fy >= Double(primary.y) ? 1 : -1
            let others = [SIMD2(primary.x + sx, primary.y), SIMD2(primary.x, primary.y + sy), SIMD2(primary.x + sx, primary.y + sy)]
                .filter { simd_distance(node($0), p) <= size * 0.9 }
                .sorted { simd_distance_squared(node($0), p) < simd_distance_squared(node($1), p) }
            return [primary] + others
        }

        // Each tip that can branches to its nearest clear grid pillar, the row along an edge too. Primary lowest
        // starts keep their own straight load path; high secondary starts (>= 4 mm above the lowest contact and
        // >= 10 mm above the pad) branch onto the braced lattice grid just like Branched does, preventing walls of
        // unbundled vertical needles along tall upper rims.
        let firstContact = pillars.map { $0.contactPoint.z }.min() ?? 0
        func isSecondaryAnchor(_ p: SLASupports.Pillar) -> Bool {
            p.role == .anchor && p.contactPoint.z >= firstContact + 4.0 && p.contactPoint.z - s.padThickness >= 10.0
        }
        var members: [SIMD2<Int>: [RoutedMember]] = [:]
        for (i, p) in pillars.enumerated() where !p.onPart && !p.joined && !p.isTrunk && (p.role != .anchor || isSecondaryAnchor(p)) {
            let contact = p.contactPoint
            guard contact.z - s.padThickness >= minimumHeight,
                  !pinned.contains(where: { simd_distance($0, contact - down) < 0.01 }) else { continue }
            for home in candidateHomes(for: SIMD2(contact.x, contact.y)) {
                let axis = node(home)
                guard abs(axis.x) + s.padRadius <= halfX, abs(axis.y) + s.padRadius <= halfY,
                      let routed = route(p, to: axis),
                      world.highestSurface(belowX: axis.x, y: axis.y, z: routed.trunkTop - lift, radius: 0) == nil else { continue }
                members[home, default: []].append(RoutedMember(index: i, tip: routed.tip, rods: routed.rods, trunkTop: routed.trunkTop))
                break
            }
        }

        // Validate trunks before replacing any original shaft. A rejected group keeps its original
        // pillars, which can in turn block another group. Resolve those dependencies to a fixed point.
        let homes = members.keys.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        var candidates: [SIMD2<Int>: SLASupports.Pillar] = [:]
        for home in homes {
            let group = members[home]!, axis = node(home)
            let radius = max(s.pillarRadius, group.map { pillars[$0.index].shaftRadius ?? s.pillarRadius }.max() ?? s.pillarRadius)
            let high = group.map(\.trunkTop).max()! + radius * 0.5
            guard abs(axis.x) + s.padRadius <= halfX, abs(axis.y) + s.padRadius <= halfY,
                  world.highestSurface(belowX: axis.x, y: axis.y, z: high - lift, radius: 0) == nil else { continue }
            var trunk = SLASupports.Pillar(x: axis.x, y: axis.y, top: high, bottom: s.padThickness, onPart: false)
            trunk.shaftRadius = radius; trunk.tipRadius = radius; trunk.isTrunk = true
            guard world.isClear(trunk, settings: s, lift: lift, lowerContact: s.padThickness - lift, upperContact: high - lift + s.tipLength) else { continue }
            candidates[home] = trunk
        }

        let maxRadius = max(s.pillarRadius, pillars.map { $0.shaftRadius ?? s.pillarRadius }.max() ?? s.pillarRadius)
        let room = max(0.01, 2 * maxRadius)
        func cell(_ x: Double, _ y: Double) -> SIMD2<Int> { SIMD2(Int(floor(x / room)), Int(floor(y / room))) }
        var standing: [SIMD2<Int>: [Int]] = [:], owner: [Int: SIMD2<Int>] = [:]
        for home in homes where candidates[home] != nil {
            for member in members[home]! { owner[member.index] = home }
        }
        for (i, p) in pillars.enumerated() where !p.onPart && !p.joined {
            standing[cell(p.x, p.y), default: []].append(i)
        }
        var dependents: [SIMD2<Int>: Set<SIMD2<Int>>] = [:], rejected = Set<SIMD2<Int>>()
        for home in homes {
            guard let trunk = candidates[home] else { continue }
            let c = cell(trunk.x, trunk.y), radius = trunk.shaftRadius!
            for dx in -1...1 { for dy in -1...1 { for i in standing[c &+ SIMD2(dx, dy)] ?? [] {
                let p = pillars[i]
                guard owner[i] != home,
                      hypot(p.x - trunk.x, p.y - trunk.y) < radius + (p.shaftRadius ?? s.pillarRadius) else { continue }
                if let other = owner[i] { dependents[other, default: []].insert(home) }
                else { rejected.insert(home) }
            } } }
        }
        var queue = homes.filter { rejected.contains($0) }, cursor = 0
        while cursor < queue.count {
            let home = queue[cursor]; cursor += 1
            for other in dependents[home] ?? [] where rejected.insert(other).inserted { queue.append(other) }
        }

        var result = pillars, trunks: [SLASupports.Pillar] = [], branches: [SLASupports.Brace] = []
        for home in homes where !rejected.contains(home) {
            guard let trunk = candidates[home] else { continue }
            trunks.append(trunk)
            for member in members[home]! {
                result[member.index] = member.tip
                result[member.index].ownPillar = false
                branches += member.rods
            }
        }
        // Any tall non-pinned tip whose local grid node couldn't host a trunk (e.g. blocked by a wall or rejected
        // by a nearby fixed start) leans onto the nearest already-accepted lattice trunk rather than dropping a
        // redundant full-height standalone shaft beside the grid.
        if !trunks.isEmpty {
            let leftovers = result.indices.filter { i in
                let p = result[i]
                return !p.onPart && !p.joined && !p.isTrunk
                    && (p.role != .anchor || isSecondaryAnchor(p))
                    && p.contactPoint.z - s.padThickness >= 6.0
                    && !pinned.contains(where: { simd_distance($0, p.contactPoint - down) < 0.01 })
            }
            for i in leftovers {
                let p = result[i]
                let f = SupportBranches.foot(p, settings: s)
                let obstacles = result.indices.compactMap { j -> SLASupports.Pillar? in
                    j != i && !result[j].onPart && !result[j].joined ? result[j] : nil
                }
                guard let rods = SupportBranches.lean(p, onto: trunks, avoiding: obstacles, settings: s, world: world,
                                                      terminalStem: p.role == .anchor ? 3 : 0),
                      !rods.isEmpty else { continue }
                // Extend the target trunk if the lean attaches above its current top, only if still clear.
                let attach = rods[0].low
                if let ti = trunks.firstIndex(where: { hypot($0.x - attach.x, $0.y - attach.y) < 1e-4 }) {
                    let needed = attach.z + (trunks[ti].shaftRadius ?? s.pillarRadius) * 0.5
                    if needed > trunks[ti].top {
                        var taller = trunks[ti]; taller.top = needed
                        guard world.isClear(taller, settings: s, lift: lift, lowerContact: s.padThickness - lift, upperContact: needed - lift + s.tipLength) else { continue }
                        trunks[ti] = taller
                    }
                }
                result[i] = SupportBranches.joined(p, at: f, settings: s)
                result[i].ownPillar = false
                branches += rods
            }
        }
        return (result, trunks, branches)
    }

    /// Neighboring grid pillars are braced cell-by-cell up to `braceGap` below the part (in parallel across all cores),
    /// and any tall standalone pillars (anchors, placed pins, fallback shafts) are tied into their nearest grid trunks.
    static func braces(_ trunks: [SLASupports.Pillar], standalone: [SLASupports.Pillar] = [],
                       settings s: SLASupports.Settings, lift: Double, world: SupportGeometry) -> [SLASupports.Brace] {
        // Trunks have no tip cone at `top` (branches start there); let bracing climb up to `top - braceRadius` while
        // `braces(between:)` still enforces `braceGap` below the part underside.
        let braceTrunks = trunks.map { t -> SLASupports.Pillar in
            var copy = t
            copy.top += s.tipLength + 1 - s.braceRadius
            return copy
        }
        let own = standalone.filter { !$0.onPart && !$0.joined }
        let all = braceTrunks + own
        var pairSet = Set<SIMD2<Int>>()

        if let first = braceTrunks.first {
            // Subtract a grid node before rounding so translation across half-cell ties never breaks neighbours.
            var at: [SIMD2<Int>: Int] = [:]
            for (i, t) in braceTrunks.enumerated() {
                let gx = ((t.x - first.x) / s.latticeSize).rounded(), gy = ((t.y - first.y) / s.latticeSize).rounded()
                guard abs((t.x - first.x) - gx * s.latticeSize) < 0.05,
                      abs((t.y - first.y) - gy * s.latticeSize) < 0.05 else { continue }
                at[SIMD2(Int(gx), Int(gy))] = i
            }
            for (cell, i) in at.sorted(by: { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }) {
                for step in [SIMD2(1, 0), SIMD2(0, 1)] {
                    if let j = at[cell &+ step] { pairSet.insert(SIMD2(min(i, j), max(i, j))) }
                }
            }
        }

        // Tie every standalone pillar (anchors, manual pins, fallback shafts) into its nearest 1–2 grid trunks
        // (at least 60° apart in direction) so critical starts never stand as unbraced tall needles.
        let tieReach = max(s.latticeSize * 1.8, s.braceSpan)
        let separation = 60.0 * .pi / 180
        func distance(_ i: Int, _ j: Int) -> Double { hypot(all[i].x - all[j].x, all[i].y - all[j].y) }
        func apart(_ i: Int, _ j: Int) -> Bool {
            distance(i, j) > (all[i].shaftRadius ?? s.pillarRadius) + (all[j].shaftRadius ?? s.pillarRadius)
        }
        func direction(_ i: Int, _ j: Int) -> Double { atan2(all[j].y - all[i].y, all[j].x - all[i].x) }

        // Distant pillars cannot tie. Use the same exact distances and index
        // tie-breaks on nearby candidates, even across a cell boundary.
        let cellSize = 2 * tieReach
        func cell(_ i: Int) -> SIMD2<Int> {
            SIMD2(Int(floor(all[i].x / cellSize)), Int(floor(all[i].y / cellSize)))
        }
        let bins = Dictionary(grouping: all.indices, by: cell)
        for offset in own.indices {
            let i = braceTrunks.count + offset
            let origin = cell(i)
            var nearby: [Int] = []
            for y in -1...1 { for x in -1...1 {
                if let indices = bins[origin &+ SIMD2(x, y)] { nearby += indices }
            } }
            let trunkCandidates = nearby
                .filter { $0 < braceTrunks.count && apart(i, $0) && distance(i, $0) <= tieReach }
                .sorted { let da = distance(i, $0), db = distance(i, $1); return da == db ? $0 < $1 : da < db }
            var chosen: [Int] = []
            for j in trunkCandidates where chosen.count < 2 {
                let turn = { (k: Int) -> Double in let d = abs(direction(i, j) - direction(i, k)); return min(d, 2 * .pi - d) }
                if chosen.allSatisfy({ turn($0) >= separation }) { chosen.append(j) }
            }
            if chosen.isEmpty {
                let fallback = nearby
                    .filter { $0 >= braceTrunks.count && $0 != i && apart(i, $0) && distance(i, $0) <= s.braceSpan }
                    .sorted { let da = distance(i, $0), db = distance(i, $1); return da == db ? $0 < $1 : da < db }
                chosen = Array(fallback.prefix(2))
            }
            for j in chosen { pairSet.insert(SIMD2(min(i, j), max(i, j))) }
        }

        let ordered = pairSet.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        let minHeight = min(s.latticeSize, verticalCellHeight)
        let found = (try? Parallel.map(count: ordered.count) { index -> [SLASupports.Brace] in
            let pair = ordered[index]
            return SLASupports.braces(between: all[pair.x], all[pair.y], settings: s, lift: lift, world: world,
                                      minimumHeight: minHeight, maximumCellHeight: verticalCellHeight,
                                      minimumAngle: minimumBraceAngle)
        }) ?? []
        return found.flatMap { $0 }
    }
}

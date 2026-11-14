import Foundation
import simd

/// The Branched structure (Supports › Advanced › Structure): straight pillars whose tops fork, two levels, out to the
/// tips. A pillar stands under the middle of a group of nearby tips; its top splits into a few branches, one for each
/// direction its tips lie in; each branch ends at a junction, and the tips run from there to the part. Tips stay exactly
/// where planning put them, so the part is held where it was, by far fewer pillars: less resin, a smaller base, and
/// supports that come away together. Starts keep a straight pillar of their own.
///
/// Every number here is a starting guess, to be tuned by test prints, not a target: pillar spacing, tips per pillar and
/// per branch, how far branches and tips lean, how thick a pillar gets for what it carries.
enum SupportBranches {
    /// Pillars stand about this far apart (mm): tips are grouped by squares of this size.
    static let pitch = 11.0
    static let tipsPerPillar = 10
    static let tipsPerBranch = 3
    /// Branches and tips lean at most this far from vertical.
    static let branchLean = 45.0 * .pi / 180
    static let tipLean = AdaptiveSupportPlanner.maximumTipLean
    /// How far off square to the surface a tip may arrive.
    static let maximumOffSquare = 60.0 * .pi / 180
    /// A tip needs this much height above the pad (mm) to branch; lower ones keep their own pillar.
    static let minimumHeight = 6.0
    /// A pillar's radius grows with the tips it carries, up to this many times the settings' pillar radius.
    static let fullTreeScale = 1.5

    static func trunkRadius(tips: Int, settings s: SLASupports.Settings) -> Double {
        s.pillarRadius * (1 + (fullTreeScale - 1) * min(1, Double(max(0, tips - 1)) / Double(tipsPerPillar - 1)))
    }

    struct Tree {
        var members: [Int]
        var trunk: SLASupports.Pillar
        var tips: [Int: SLASupports.Pillar]
        var branches: [SLASupports.Brace]
    }

    static func build(_ pillars: [SLASupports.Pillar], keepAlone pinned: [SIMD3<Double>], objects: [SceneObject],
                      settings s: SLASupports.Settings, world: SupportGeometry)
    -> (pillars: [SLASupports.Pillar], trunks: [SLASupports.Pillar], branches: [SLASupports.Brace]) {
        let lift = s.padThickness + s.elevation, down = SIMD3<Double>(0, 0, lift)
        let eligible = pillars.indices.filter { i in
            let p = pillars[i], contact = p.contactPoint
            return !p.onPart && !p.joined && !p.isTrunk && p.role != .anchor && contact.z - s.padThickness >= minimumHeight
                && !pinned.contains { simd_distance($0, contact - down) < 0.01 }
        }
        guard eligible.count >= 2 else { return (pillars, [], []) }
        // Grouped by squares anchored to the parts, not the plate, so moving them doesn't change the result.
        let bounds = Bounds(points: objects.flatMap { [$0.worldBounds.minimum, $0.worldBounds.maximum] })
        let origin = SIMD2(Double(bounds.minimum.x), Double(bounds.minimum.y))
        var cells: [SIMD2<Int>: [Int]] = [:]
        for i in eligible {
            let c = foot(pillars[i])
            cells[SIMD2(Int(floor((c.x - origin.x) / pitch)), Int(floor((c.y - origin.y) / pitch))), default: []].append(i)
        }
        var groups: [[Int]] = []
        for key in cells.keys.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }) { groups += split(cells[key]!, pillars) }

        // Pillars that stay where they are whatever happens (starts, placed ones, low ones): trees go around them.
        let candidates = Set(eligible)
        let fixed = pillars.indices.filter { !candidates.contains($0) && !pillars[$0].onPart && !pillars[$0].joined }.map { pillars[$0] }
        var trees: [Tree] = []
        for group in groups where group.count >= 2 {
            if let tree = tree(group, pillars, fixed: fixed, settings: s, world: world) { trees.append(tree) }
        }
        // A pillar never stands through another, and no branch runs through a pillar. Turning a tree down puts its
        // tips' own pillars back, which can block another tree: settle until nothing changes.
        var accepted = Array(repeating: true, count: trees.count)
        var changed = true
        while changed {
            changed = false
            let held = Set(trees.indices.filter { accepted[$0] }.flatMap { trees[$0].members })
            let standing = pillars.indices.filter { !held.contains($0) && !pillars[$0].onPart && !pillars[$0].joined }
            for t in trees.indices where accepted[t] {
                let tree = trees[t], r = tree.trunk.shaftRadius ?? s.pillarRadius
                var blocked = standing.contains { i in
                    let p = pillars[i], pr = p.shaftRadius ?? s.pillarRadius
                    if hypot(p.x - tree.trunk.x, p.y - tree.trunk.y) < r + pr + 0.3 { return true }
                    return tree.branches.contains { b in rodMeetsShaft(b, p, settings: s) }
                }
                if !blocked {
                    // Against trees settled before it: neither pillar too close, and no branch through the other's pillar.
                    blocked = trees.indices.contains { o in
                        guard o < t, accepted[o] else { return false }
                        let other = trees[o]
                        return hypot(other.trunk.x - tree.trunk.x, other.trunk.y - tree.trunk.y) < r + (other.trunk.shaftRadius ?? s.pillarRadius) + 0.3
                            || tree.branches.contains { rodMeetsShaft($0, other.trunk, settings: s) }
                            || other.branches.contains { rodMeetsShaft($0, tree.trunk, settings: s) }
                    }
                }
                if blocked { accepted[t] = false; changed = true }
            }
        }
        var result = pillars, trunks: [SLASupports.Pillar] = [], branches: [SLASupports.Brace] = []
        for t in trees.indices where accepted[t] {
            trunks.append(trees[t].trunk); branches += trees[t].branches
            for (i, tip) in trees[t].tips { result[i] = tip }
        }
        return (result, trunks, branches)
    }

    /// Where a tip meets its pillar now: planning already leaned it the best way for its surface, so branches are
    /// routed to near there, and each tip keeps close to the direction it had.
    static func foot(_ p: SLASupports.Pillar) -> SIMD3<Double> { p.head?.knee ?? SIMD3(p.x, p.y, p.top) }

    /// More tips than one pillar carries: halved across the longer side until each group fits.
    static func split(_ group: [Int], _ pillars: [SLASupports.Pillar]) -> [[Int]] {
        guard group.count > tipsPerPillar else { return [group] }
        let points = group.map { SIMD2(foot(pillars[$0]).x, foot(pillars[$0]).y) }
        let lo = points.reduce(points[0], simd_min), hi = points.reduce(points[0], simd_max)
        let axis = hi.x - lo.x >= hi.y - lo.y ? 0 : 1
        let sorted = group.sorted { foot(pillars[$0])[axis] < foot(pillars[$1])[axis] }
        let half = sorted.count / 2
        return split(Array(sorted[..<half]), pillars) + split(Array(sorted[half...]), pillars)
    }

    /// One pillar for `group`: its tips split by direction into branches, each checked against the part. Tips that
    /// can't reach are left out (they keep their own pillar); nil if fewer than two can.
    static func tree(_ group: [Int], _ pillars: [SLASupports.Pillar], fixed: [SLASupports.Pillar] = [],
                     settings s: SLASupports.Settings, world: SupportGeometry) -> Tree? {
        let lift = s.padThickness + s.elevation, down = SIMD3<Double>(0, 0, lift)
        var members = group
        for _ in 0..<3 {
            guard members.count >= 2 else { return nil }
            let feet = members.map { foot(pillars[$0]) }
            let middle = feet.reduce(SIMD2<Double>.zero) { $0 + SIMD2($1.x, $1.y) } / Double(feet.count)
            let radius = trunkRadius(tips: members.count, settings: s), branchRadius = s.pillarRadius
            // Stepped aside from any pillar that stays where it is.
            var axis = middle
            for _ in 0..<4 {
                guard let p = fixed.first(where: { hypot($0.x - axis.x, $0.y - axis.y) < radius + ($0.shaftRadius ?? s.pillarRadius) + 0.3 }) else { break }
                let away = SIMD2(axis.x - p.x, axis.y - p.y), length = simd_length(away)
                axis = SIMD2(p.x, p.y) + (length > 1e-6 ? away / length : SIMD2(1, 0)) * (radius + (p.shaftRadius ?? s.pillarRadius) + 0.35)
            }
            // Tips grouped by the direction they lie in from the pillar, a branch for each few.
            func direction(_ i: Int) -> Double { let f = foot(pillars[i]); return atan2(f.y - axis.y, f.x - axis.x) }
            let order = members.sorted { direction($0) < direction($1) }
            let count = max(1, Int((Double(order.count) / Double(tipsPerBranch)).rounded(.up)))
            let forks = (0..<count).map { k in Array(order[(k * order.count / count)..<((k + 1) * order.count / count)]) }
            var junctions: [SIMD3<Double>] = []
            for fork in forks {
                let c = fork.map { pillars[$0].contactPoint }
                let xy = fork.reduce(SIMD2<Double>.zero) { $0 + SIMD2(foot(pillars[$1]).x, foot(pillars[$1]).y) } / Double(fork.count)
                // Low enough below every tip of the branch for each to reach it within the tip lean, and a whole tip long.
                let z = zip(fork, c).map { i, contact -> Double in
                    let p = pillars[i], stem = p.shaftRadius ?? s.pillarRadius
                    let reach = simd_distance(xy, SIMD2(contact.x, contact.y))
                    return contact.z - max(max(s.tipLength, stem * 3), reach / tan(tipLean))
                }.min()!
                junctions.append(SIMD3(xy.x, xy.y, z))
            }
            // The pillar's top: low enough for every branch to reach its junction within the branch lean.
            let top = zip(junctions, forks).map { j, _ in j.z - max(0.5, simd_distance(SIMD2(j.x, j.y), axis) / tan(branchLean)) }.min()!
            guard top - s.padThickness >= 2 else { return nil }
            let halfX = Double(BuildPlate.size.x / 2), halfY = Double(BuildPlate.size.y / 2)
            guard abs(axis.x) + s.padRadius <= halfX, abs(axis.y) + s.padRadius <= halfY,
                  world.highestSurface(belowX: axis.x, y: axis.y, z: top - lift, radius: 0) == nil else { return nil }
            var trunk = SLASupports.Pillar(x: axis.x, y: axis.y, top: top + radius * 0.5, bottom: s.padThickness, onPart: false)
            trunk.shaftRadius = radius; trunk.tipRadius = radius; trunk.isTrunk = true
            guard world.isClear(trunk, settings: s, lift: lift, lowerContact: s.padThickness - lift, upperContact: top - lift + s.tipLength) else { return nil }

            var tips: [Int: SLASupports.Pillar] = [:], branches: [SLASupports.Brace] = [], failed: [Int] = []
            for (fork, junction) in zip(forks, junctions) {
                let rod = SLASupports.Brace(low: SIMD3(axis.x, axis.y, top), high: junction, radius: branchRadius)
                guard world.isClear(rod, radius: branchRadius + 0.3, lift: lift) else { failed += fork; continue }
                guard !fixed.contains(where: { rodMeetsShaft(rod, $0, settings: s) }) else { failed += fork; continue }
                var reached = 0
                for i in fork {
                    let p = pillars[i], contact = p.contactPoint, surface = contact - down
                    let out = simd_normalize(junction - contact), length = simd_distance(junction, contact)
                    let tip = p.tipRadius ?? s.tipRadius
                    guard -out.z >= cos(tipLean) - 1e-9,
                          let normal = world.surfaceNormal(near: surface), simd_dot(out, normal) >= cos(maximumOffSquare),
                          AdaptiveSupportPlanner.tipIsClear(from: surface, out: out, length: length, tip: tip, stem: branchRadius, world: world)
                    else { failed.append(i); continue }
                    var q = p
                    q.x = junction.x; q.y = junction.y; q.top = junction.z; q.bottom = junction.z
                    q.joined = true; q.ownPillar = false; q.contactZ = contact.z; q.shaftRadius = branchRadius
                    q.head = .init(knee: junction, contact: contact,
                                   tip: contact - out * AdaptiveSupportPlanner.leaningTipDepth(at: surface, out: out, settings: s, world: world))
                    tips[i] = q; reached += 1
                }
                if reached > 0 { branches.append(rod) }
            }
            if failed.isEmpty { return Tree(members: members, trunk: trunk, tips: tips, branches: branches) }
            // Try again without the tips that couldn't reach: the pillar and junctions move to suit the rest.
            members.removeAll { failed.contains($0) }
        }
        return nil
    }

    /// Whether a rod passes through a standing pillar's shaft (closer than their two radii).
    /// Only the part of the rod level with the shaft counts (a pillar's shaft ends at its knee, where its tip starts).
    static func rodMeetsShaft(_ rod: SLASupports.Brace, _ p: SLASupports.Pillar, settings s: SLASupports.Settings) -> Bool {
        let clearance = (rod.radius ?? s.braceRadius) + (p.shaftRadius ?? s.pillarRadius) + 0.2
        let low = p.bottom - clearance, high = p.top + clearance
        guard rod.high.z > low, rod.low.z < high else { return false }
        let rise = rod.high.z - rod.low.z
        let t0 = rise > 1e-9 ? max(0, (low - rod.low.z) / rise) : 0, t1 = rise > 1e-9 ? min(1, (high - rod.low.z) / rise) : 1
        let from = rod.low + (rod.high - rod.low) * t0, to = rod.low + (rod.high - rod.low) * t1
        let a = SIMD2(from.x, from.y), b = SIMD2(to.x, to.y), c = SIMD2(p.x, p.y)
        let ab = b - a, t = simd_length_squared(ab) > 1e-12 ? min(1, max(0, simd_dot(c - a, ab) / simd_length_squared(ab))) : 0
        return simd_distance(a + ab * t, c) < clearance
    }

    // MARK: Bracing

    /// Braced to its nearest neighbour in each of four directions, so every pillar is held from more than one side
    /// (the nearest few can all lie one way). Braces rise as far as they run: at 45°, never flatter than 30°.
    static let braceReach = pitch * 1.5
    static func braces(_ shafts: [SLASupports.Pillar], settings s: SLASupports.Settings, lift: Double, world: SupportGeometry) -> [SLASupports.Brace] {
        let standing = shafts.filter { !$0.onPart }
        var pairs = Set<SIMD2<Int>>()
        for (i, p) in standing.enumerated() {
            var nearest: [Int: (Int, Double)] = [:]
            for (j, q) in standing.enumerated() where j != i {
                let dx = q.x - p.x, dy = q.y - p.y, d = hypot(dx, dy)
                guard d <= braceReach, d > (p.shaftRadius ?? s.pillarRadius) + (q.shaftRadius ?? s.pillarRadius) else { continue }
                // Four quarters, centred on +x, +y, -x and -y.
                let sector = Int(((atan2(dy, dx) + .pi / 4) / (.pi / 2)).rounded(.down) + 4) % 4
                if d < nearest[sector]?.1 ?? .infinity { nearest[sector] = (j, d) }
            }
            for (j, _) in nearest.values { pairs.insert(SIMD2(min(i, j), max(i, j))) }
        }
        let ordered = pairs.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        let found = (try? Parallel.map(count: ordered.count) { k -> [SLASupports.Brace] in
            SLASupports.braces(between: standing[ordered[k].x], standing[ordered[k].y], settings: s, lift: lift, world: world,
                               minimumHeight: 4)
        }) ?? []
        return reinforced(found.flatMap { $0 }, standing, settings: s, lift: lift, world: world)
    }

    // MARK: Long unbraced spans

    /// A pillar may stand this tall (mm) with nothing bracing it before it's tied in.
    static let longestFreeSpan = 12.0
    /// A pillar with a long stretch nothing braces (a tall one left unbraced, or whose bracing only reaches part way)
    /// gets tied to the nearest neighbour that is itself well braced, over that stretch. A tie between two weak pillars
    /// holds nothing, so only well-braced neighbours count.
    static func reinforced(_ braces: [SLASupports.Brace], _ shafts: [SLASupports.Pillar], settings s: SLASupports.Settings,
                           lift: Double, world: SupportGeometry) -> [SLASupports.Brace] {
        func on(_ p: SLASupports.Pillar, _ q: SIMD3<Double>) -> Bool { abs(p.x - q.x) < 1e-6 && abs(p.y - q.y) < 1e-6 }
        func span(_ p: SLASupports.Pillar, _ braces: [SLASupports.Brace]) -> (low: Double, high: Double) {
            let top = p.top - s.tipLength - 1
            var heights = [p.bottom] + braces.flatMap { b in [b.low, b.high].filter { on(p, $0) }.map(\.z) } + [top]
            heights.sort()
            var best = (low: p.bottom, high: p.bottom)
            for (a, b) in zip(heights, heights.dropFirst()) where b - a > best.high - best.low { best = (a, b) }
            return best
        }
        var result = braces
        for p in shafts {
            let gap = span(p, result)
            guard gap.high - gap.low > longestFreeSpan else { continue }
            let partners = shafts.filter { q in
                !(q.x == p.x && q.y == p.y) && hypot(q.x - p.x, q.y - p.y) <= braceReach
                    && result.contains { on(q, $0.low) || on(q, $0.high) } && { let g = span(q, result); return g.high - g.low <= longestFreeSpan }()
            }.sorted { hypot($0.x - p.x, $0.y - p.y) < hypot($1.x - p.x, $1.y - p.y) }
            guard let q = partners.first else { continue }
            let ties = SLASupports.braces(between: p, q, settings: s, lift: lift, world: world, minimumHeight: 4)
                .filter { $0.high.z > gap.low && $0.low.z < gap.high && !result.contains($0) }
            result += ties
        }
        return result
    }
}

import Foundation
import simd

/// The Branched structure (Supports › Advanced › Structure): a few thick pillars whose tops fork out, two levels, to
/// the tips, much as a tree. A pillar stands under the middle of a group of nearby tips; branches spread from its top,
/// one for each direction its tips lie in; at the end of each branch short twigs run up to the tips. Each tip is exactly
/// the tip planning made (same spot, same lean), so the part is held just as it was, by far fewer pillars: less resin,
/// and supports that come away together. A tip that can't fit on a tree leans onto the nearest pillar instead; only
/// starts, placed supports and tips too low to fork keep a straight pillar of their own.
///
/// Every number here is a starting guess, to be tuned by test prints, not a target: pillar spacing, tips per pillar and
/// per branch, how far branches lean, how thick a pillar gets for what it carries.
enum SupportBranches {
    /// Pillars stand about this far apart (mm): tips are grouped by squares of this size.
    static let pitch = 15.0
    static let tipsPerPillar = 16
    static let tipsPerBranch = 4
    /// Branches and twigs lean at most this far from vertical.
    static let branchLean = 45.0 * .pi / 180
    /// A tip needs this much height above the pad (mm) to fork; lower ones keep their own pillar.
    static let minimumHeight = 6.0
    /// A pillar's radius grows with the tips it carries, up to this many times the settings' pillar radius.
    static let fullTreeScale = 1.75

    static func trunkRadius(tips: Int, settings s: SLASupports.Settings) -> Double {
        s.pillarRadius * (1 + (fullTreeScale - 1) * min(1, Double(max(0, tips - 1)) / 9))
    }

    /// Tree pillars stand on an even square grid this far apart (mm), anchored to the parts, so the bracing between
    /// them lines up into a regular frame of diamonds. Where a grid spot can't take a pillar, its tips get a tree
    /// placed freely under them.
    static let gridPitch = 10.0

    struct Tree {
        /// On the grid (bracing lines up with it), or placed freely.
        var onGrid = false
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
        // Each tip goes to its nearest grid spot. The grid is anchored to the parts, not the plate, so moving them
        // doesn't change the result.
        let bounds = Bounds(points: objects.flatMap { [$0.worldBounds.minimum, $0.worldBounds.maximum] })
        let origin = SIMD2(Double(bounds.minimum.x), Double(bounds.minimum.y))
        var cells: [SIMD2<Int>: [Int]] = [:]
        for i in eligible {
            let c = foot(pillars[i], settings: s)
            cells[SIMD2(Int(((c.x - origin.x) / gridPitch).rounded()), Int(((c.y - origin.y) / gridPitch).rounded())), default: []].append(i)
        }
        // Pillars that stay where they are whatever happens (starts, placed ones, low ones): trees go around them.
        let candidates = Set(eligible)
        let fixed = pillars.indices.filter { !candidates.contains($0) && !pillars[$0].onPart && !pillars[$0].joined }.map { pillars[$0] }
        // A grid spot's tips get a tree there. Where that can't be (too low under the part for branches to spread,
        // or no room for the pillar), they get one placed freely under them, halved down to pairs until it fits.
        var trees: [Tree] = []
        var pending: [[Int]] = []
        for key in cells.keys.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }) {
            let group = cells[key]!, spot = origin + SIMD2(Double(key.x), Double(key.y)) * gridPitch
            if group.count >= 2, let tree = tree(group, pillars, axis: spot, fixed: fixed, settings: s, world: world) {
                trees.append(tree)
            } else { pending.append(group) }
        }
        // First they lean onto a neighbouring grid pillar if they can, so the grid stays even; only the rest get
        // trees of their own.
        let waiting = pending.flatMap { $0 }
        var leanedOn = Set<Int>()
        for i in waiting {
            let around = fixed + waiting.filter { $0 != i && !leanedOn.contains($0) }.map { pillars[$0] }
            guard let rods = lean(pillars[i], onto: trees.map(\.trunk), avoiding: around, settings: s, world: world) else { continue }
            let t = trees.indices.first { abs(trees[$0].trunk.x - rods[0].low.x) < 1e-9 && abs(trees[$0].trunk.y - rods[0].low.y) < 1e-9 }!
            trees[t].members.append(i); trees[t].tips[i] = joined(pillars[i], at: foot(pillars[i], settings: s), settings: s)
            trees[t].branches += rods; leanedOn.insert(i)
        }
        pending = pending.map { $0.filter { !leanedOn.contains($0) } }
        pending = pending.flatMap { split($0, pillars, settings: s, limit: tipsPerPillar) }.reversed()
        while let group = pending.popLast() {
            guard group.count >= 2 else { continue }
            if let tree = tree(group, pillars, fixed: fixed + trees.map(\.trunk), settings: s, world: world) {
                trees.append(tree)
                let left = group.filter { tree.tips[$0] == nil }
                if left.count >= 2 { pending.append(left) }
            } else if group.count >= 4 {
                pending += split(group, pillars, settings: s, limit: group.count / 2).reversed()
            }
        }
        // A pillar never stands through another, and no branch runs through a pillar. Turning a tree down puts its
        // tips' own pillars back, which can block another tree: settle until nothing changes.
        var accepted: [Bool] = []
        func settle() {
            accepted = Array(repeating: true, count: trees.count)
            var changed = true
            while changed {
                changed = false
                let held = Set(trees.indices.filter { accepted[$0] }.flatMap { Array(trees[$0].tips.keys) })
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
        }
        settle()
        // Trees turned down are planned again around everything now standing, then everything is settled again.
        for _ in 0..<2 {
            let rejected = trees.indices.filter { !accepted[$0] }
            guard !rejected.isEmpty else { break }
            var kept = trees.indices.filter { accepted[$0] }.map { trees[$0] }
            for t in rejected {
                let group = Set(trees[t].members)
                let held = Set(kept.flatMap { Array($0.tips.keys) })
                let around = fixed + kept.map(\.trunk)
                    + eligible.filter { !held.contains($0) && !group.contains($0) }.map { pillars[$0] }
                guard let tree = tree(Array(group), pillars, axis: trees[t].onGrid ? SIMD2(trees[t].trunk.x, trees[t].trunk.y) : nil,
                                      fixed: around, settings: s, world: world),
                      !kept.contains(where: { $0.branches.contains { rodMeetsShaft($0, tree.trunk, settings: s) } }) else { continue }
                kept.append(tree)
            }
            trees = kept
            settle()
        }
        var kept = trees.indices.filter { accepted[$0] }.map { trees[$0] }
        // A small tree beside a bigger one is folded into it: its tips lean onto the neighbours' pillars, if every one
        // of them can, so fewer pillars with a single fork stand all the way from the base.
        for small in kept.indices.sorted(by: { kept[$0].tips.count < kept[$1].tips.count }) where kept[small].tips.count <= 3 && !kept[small].onGrid {
            let tree = kept[small], others = kept.indices.filter { $0 != small && !kept[$0].members.isEmpty }
            guard others.contains(where: { o in hypot(kept[o].trunk.x - tree.trunk.x, kept[o].trunk.y - tree.trunk.y) <= pitch }) else { continue }
            let held = Set(kept.flatMap { Array($0.tips.keys) })
            let around = fixed + eligible.filter { !held.contains($0) }.map { pillars[$0] }
            var leaned: [Int: [SLASupports.Brace]] = [:]
            for i in tree.tips.keys.sorted() {
                guard let rods = lean(pillars[i], onto: others.map { kept[$0].trunk }, avoiding: around, settings: s, world: world) else { break }
                leaned[i] = rods
            }
            guard leaned.count == tree.tips.count else { continue }
            for (i, rods) in leaned {
                let o = others.min { hypot(kept[$0].trunk.x - rods[0].low.x, kept[$0].trunk.y - rods[0].low.y) < hypot(kept[$1].trunk.x - rods[0].low.x, kept[$1].trunk.y - rods[0].low.y) }!
                kept[o].tips[i] = joined(pillars[i], at: foot(pillars[i], settings: s), settings: s); kept[o].members.append(i)
                kept[o].branches += rods
            }
            kept[small].members = []; kept[small].tips = [:]; kept[small].branches = []
        }
        kept.removeAll { $0.tips.isEmpty }
        var result = pillars, trunks: [SLASupports.Pillar] = [], branches: [SLASupports.Brace] = []
        for tree in kept {
            trunks.append(tree.trunk); branches += tree.branches
            for (i, tip) in tree.tips { result[i] = tip }
        }
        // Tips still on a pillar of their own lean onto the nearest tree's pillar, if a straight rod reaches it.
        let left = eligible.filter { !result[$0].joined }
        for i in left {
            let others = left.filter { $0 != i && !result[$0].joined }.map { pillars[$0] } + fixed
            guard let rods = lean(pillars[i], onto: trunks, avoiding: others, settings: s, world: world) else { continue }
            result[i] = joined(pillars[i], at: foot(pillars[i], settings: s), settings: s); branches += rods
        }
        return (result, trunks, branches)
    }

    /// The rods that lean tip `p` onto the nearest of `trunks` it can reach within the branch lean and 15 mm: a rod
    /// from the pillar to its foot (and its stub). Nil if none is clear of the part, of `avoiding` and of other pillars.
    static func lean(_ p: SLASupports.Pillar, onto trunks: [SLASupports.Pillar], avoiding others: [SLASupports.Pillar],
                     settings s: SLASupports.Settings, world: SupportGeometry) -> [SLASupports.Brace]? {
        let lift = s.padThickness + s.elevation, f = foot(p, settings: s), stem = p.shaftRadius ?? s.pillarRadius
        let stub = stubRod(p, settings: s)
        if let stub {
            let l = simd_distance(stub.low, stub.high); var c = stub; c.high -= (stub.high - stub.low) / l * min(0.6, l / 2)
            guard world.isClear(c, radius: stem + 0.3, lift: lift) else { return nil }
        }
        let near = trunks.indices.filter { hypot(trunks[$0].x - f.x, trunks[$0].y - f.y) <= pitch }
            .sorted { hypot(trunks[$0].x - f.x, trunks[$0].y - f.y) < hypot(trunks[$1].x - f.x, trunks[$1].y - f.y) }
        for t in near {
            let trunk = trunks[t], run = hypot(trunk.x - f.x, trunk.y - f.y)
            let z = min(trunk.top, f.z - max(1, run / tan(branchLean)))
            guard z - s.padThickness >= 2 else { continue }
            let rod = SLASupports.Brace(low: SIMD3(trunk.x, trunk.y, z), high: f, radius: stem)
            guard world.isClear(rod, radius: stem + 0.3, lift: lift),
                  !others.contains(where: { rodMeetsShaft(rod, $0, settings: s) }),
                  !trunks.indices.contains(where: { $0 != t && rodMeetsShaft(rod, trunks[$0], settings: s) }) else { continue }
            return [rod] + (stub.map { [$0] } ?? [])
        }
        return nil
    }

    /// Where a tip meets its pillar: the bottom of its taper. Planning already leaned it the best way for its surface,
    /// and it stays exactly so; the tree is built to reach here.
    /// A leaning tip carries on along its own line a little past its foot (a stub), so a twig from below meets it
    /// away from the part, coming from the side the tip leans to.
    static let stub = 0.8
    static func foot(_ p: SLASupports.Pillar, settings s: SLASupports.Settings) -> SIMD3<Double> {
        if let head = p.head {
            let along = head.knee - head.contact, length = simd_length(along)
            return length > 1e-6 ? head.knee + along / length * stub : head.knee
        }
        let surface = min(p.top, p.contactZ ?? p.top)
        return SIMD3(p.x, p.y, surface - min(s.tipLength, max(0, surface - p.bottom)))
    }

    /// The rod from a leaning tip's foot back to its knee (nil for a straight tip, whose foot is its knee).
    static func stubRod(_ p: SLASupports.Pillar, settings s: SLASupports.Settings) -> SLASupports.Brace? {
        guard let head = p.head else { return nil }
        let f = foot(p, settings: s)
        return simd_distance(f, head.knee) > 1e-6 ? SLASupports.Brace(low: f, high: head.knee, radius: p.shaftRadius ?? s.pillarRadius) : nil
    }

    /// `p`'s tip as it was, held at its knee by a twig or branch instead of its own pillar.
    static func joined(_ p: SLASupports.Pillar, at foot: SIMD3<Double>, settings s: SLASupports.Settings) -> SLASupports.Pillar {
        var q = p
        if q.head == nil { q.head = .init(knee: foot, contact: p.contactPoint, tip: SIMD3(p.x, p.y, max(p.top, p.contactPoint.z))) }
        let knee = q.head!.knee
        q.contactZ = p.contactPoint.z
        q.x = knee.x; q.y = knee.y; q.top = knee.z; q.bottom = knee.z
        q.joined = true; q.ownPillar = false
        return q
    }

    /// Halved across the longer side until each group has at most `limit` tips.
    static func split(_ group: [Int], _ pillars: [SLASupports.Pillar], settings s: SLASupports.Settings, limit: Int) -> [[Int]] {
        guard group.count > max(1, limit) else { return [group] }
        let feet = group.map { foot(pillars[$0], settings: s) }
        let points = feet.map { SIMD2($0.x, $0.y) }
        let lo = points.reduce(points[0], simd_min), hi = points.reduce(points[0], simd_max)
        let axis = hi.x - lo.x >= hi.y - lo.y ? 0 : 1
        let sorted = group.indices.sorted { feet[$0][axis] < feet[$1][axis] }.map { group[$0] }
        let half = sorted.count / 2
        return split(Array(sorted[..<half]), pillars, settings: s, limit: limit) + split(Array(sorted[half...]), pillars, settings: s, limit: limit)
    }

    /// One pillar for `group`: its tips split by direction into branches; each branch ends below its tips, and a twig
    /// runs up from there to each tip's foot. Tips whose twig or branch would meet the part are left out (the result
    /// doesn't hold them); nil if fewer than two can be held, or the pillar can't stand.
    static func tree(_ group: [Int], _ pillars: [SLASupports.Pillar], axis spot: SIMD2<Double>? = nil, fixed: [SLASupports.Pillar] = [],
                     settings s: SLASupports.Settings, world: SupportGeometry) -> Tree? {
        let lift = s.padThickness + s.elevation
        var members = group, fixed = fixed
        for _ in 0..<3 {
            guard members.count >= 2 else { return nil }
            let feet = Dictionary(uniqueKeysWithValues: members.map { ($0, foot(pillars[$0], settings: s)) })
            let middle = members.reduce(SIMD2<Double>.zero) { $0 + SIMD2(feet[$1]!.x, feet[$1]!.y) } / Double(members.count)
            let radius = trunkRadius(tips: members.count, settings: s), branchRadius = s.pillarRadius
            // On its grid spot, or under the middle of its tips stepped aside from any pillar that stays where it is.
            var axis = spot ?? middle
            for _ in 0..<(spot == nil ? 4 : 0) {
                guard let p = fixed.first(where: { hypot($0.x - axis.x, $0.y - axis.y) < radius + ($0.shaftRadius ?? s.pillarRadius) + 0.3 }) else { break }
                let away = SIMD2(axis.x - p.x, axis.y - p.y), length = simd_length(away)
                axis = SIMD2(p.x, p.y) + (length > 1e-6 ? away / length : SIMD2(1, 0)) * (radius + (p.shaftRadius ?? s.pillarRadius) + 0.35)
            }
            // Tips grouped by the direction they lie in from the pillar, a branch for each few.
            func direction(_ i: Int) -> Double { atan2(feet[i]!.y - axis.y, feet[i]!.x - axis.x) }
            let order = members.sorted { direction($0) < direction($1) }
            let count = max(1, Int((Double(order.count) / Double(tipsPerBranch)).rounded(.up)))
            // A pillar with a few tips, or a branch with one or two, splits straight to them (a clean Y): twigs only
            // where a branch carries three or more.
            let forks = members.count <= 3 ? order.map { [$0] }
                : (0..<count).map { k in Array(order[(k * order.count / count)..<((k + 1) * order.count / count)]) }
                    .flatMap { $0.count <= 2 ? $0.map { [$0] } : [$0] }
            // Each branch ends below its tips, low enough for a twig to each within the lean; a branch of one runs
            // straight to its tip.
            let junctions = forks.map { fork -> SIMD3<Double> in
                if fork.count == 1 { return feet[fork[0]]! }
                let xy = fork.reduce(SIMD2<Double>.zero) { $0 + SIMD2(feet[$1]!.x, feet[$1]!.y) } / Double(fork.count)
                let z = fork.map { feet[$0]!.z - max(1, simd_distance(xy, SIMD2(feet[$0]!.x, feet[$0]!.y)) / tan(branchLean)) }.min()!
                return SIMD3(xy.x, xy.y, z)
            }
            // The pillar's top: low enough for every branch to reach its end within the lean.
            let top = junctions.map { $0.z - max(1, simd_distance(SIMD2($0.x, $0.y), axis) / tan(branchLean)) }.min()!
            guard top - s.padThickness >= 2 else { return nil }
            let halfX = Double(BuildPlate.size.x / 2), halfY = Double(BuildPlate.size.y / 2)
            guard abs(axis.x) + s.padRadius <= halfX, abs(axis.y) + s.padRadius <= halfY,
                  world.highestSurface(belowX: axis.x, y: axis.y, z: top - lift, radius: 0) == nil else { return nil }
            var trunk = SLASupports.Pillar(x: axis.x, y: axis.y, top: top + radius * 0.5, bottom: s.padThickness, onPart: false)
            trunk.shaftRadius = radius; trunk.tipRadius = radius; trunk.isTrunk = true
            guard world.isClear(trunk, settings: s, lift: lift, lowerContact: s.padThickness - lift, upperContact: top - lift + s.tipLength),
                  !fixed.contains(where: { hypot($0.x - axis.x, $0.y - axis.y) < radius + ($0.shaftRadius ?? s.pillarRadius) + 0.3 }) else { return nil }

            var tips: [Int: SLASupports.Pillar] = [:], branches: [SLASupports.Brace] = [], failed: [Int] = []
            // The last bit of a twig, where it meets the tip, is next to the part by design (planning checked the tip).
            func clear(_ rod: SLASupports.Brace, twig: Bool = false) -> Bool {
                let r = rod.radius ?? s.braceRadius, length = simd_distance(rod.low, rod.high)
                var checked = rod
                if twig, length > 1e-6 { checked.high -= (rod.high - rod.low) / length * min(0.6, length / 2) }
                return world.isClear(checked, radius: r + 0.3, lift: lift) && !fixed.contains { rodMeetsShaft(rod, $0, settings: s) }
            }
            for (fork, junction) in zip(forks, junctions) {
                let rod = SLASupports.Brace(low: SIMD3(axis.x, axis.y, top), high: junction, radius: branchRadius)
                guard clear(rod) else { failed += fork; continue }
                var twigs: [SLASupports.Brace] = []
                for i in fork {
                    let f = feet[i]!
                    if let stub = stubRod(pillars[i], settings: s) {
                        guard clear(stub, twig: true) else { failed.append(i); continue }
                        twigs.append(stub)
                    }
                    if fork.count > 1 {
                        let twig = SLASupports.Brace(low: junction, high: f, radius: pillars[i].shaftRadius ?? s.pillarRadius)
                        guard clear(twig, twig: pillars[i].head == nil) else { failed.append(i); continue }
                        twigs.append(twig)
                    }
                    tips[i] = joined(pillars[i], at: f, settings: s)
                }
                // Stubs of tips whose twig failed go with them.
                twigs.removeAll { t in fork.contains { failed.contains($0) && stubRod(pillars[$0], settings: s) == t } }
                if fork.contains(where: { tips[$0] != nil }) { branches.append(rod); branches += twigs }
            }
            if failed.isEmpty { return Tree(onGrid: spot != nil, members: members, trunk: trunk, tips: tips, branches: branches) }
            // Again without the tips that couldn't be reached, which keep their own pillar: the tree goes around those.
            members.removeAll { failed.contains($0) }
            fixed += failed.map { pillars[$0] }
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

    /// Tree pillars on the grid are braced to their grid neighbours; others to their two or three nearest tree pillars,
    /// each in a clearly different direction (the nearest few can all lie one way). Braces are crossed: two zig-zags, one starting from each pillar, make a
    /// column of X's, and neighbouring pairs line up into a braced frame. A pillar of its own is tied by one zig-zag to
    /// the nearest tree pillar, or where there is none, to its neighbour on each side. Braces rise as far as they run.
    static let braceReach = pitch * 1.6
    static let bracedNeighbours = 3
    static let neighbourSeparation = 60.0 * .pi / 180
    static func braces(_ shafts: [SLASupports.Pillar], settings s: SLASupports.Settings, lift: Double, world: SupportGeometry) -> [SLASupports.Brace] {
        let standing = shafts.filter { !$0.onPart }
        let trunks = standing.indices.filter { standing[$0].isTrunk }
        func distance(_ i: Int, _ j: Int) -> Double { hypot(standing[i].x - standing[j].x, standing[i].y - standing[j].y) }
        func apart(_ i: Int, _ j: Int) -> Bool {
            distance(i, j) > (standing[i].shaftRadius ?? s.pillarRadius) + (standing[j].shaftRadius ?? s.pillarRadius)
        }
        func direction(_ i: Int, _ j: Int) -> Double { atan2(standing[j].y - standing[i].y, standing[j].x - standing[i].x) }
        var crossed = Set<SIMD2<Int>>(), single = Set<SIMD2<Int>>()
        // Grid neighbours, a grid step apart along a row or column: the same spacing and the same starting height for
        // every pair, so their X's line up into one even frame of diamonds.
        func gridStep(_ i: Int, _ j: Int) -> Bool {
            let dx = abs(standing[i].x - standing[j].x), dy = abs(standing[i].y - standing[j].y)
            return abs(max(dx, dy) - gridPitch) < 1e-6 && min(dx, dy) < 1e-6
        }
        var onGrid = Set<Int>()
        for i in trunks { for j in trunks where j > i && gridStep(i, j) { crossed.insert(SIMD2(i, j)); onGrid.insert(i); onGrid.insert(j) } }
        for i in trunks where !onGrid.contains(i) {
            var chosen: [Int] = []
            for j in trunks.filter({ $0 != i && apart(i, $0) && distance(i, $0) <= braceReach }).sorted(by: { distance(i, $0) < distance(i, $1) })
            where chosen.count < bracedNeighbours {
                let turn = { (k: Int) -> Double in let d = abs(direction(i, j) - direction(i, k)); return min(d, 2 * .pi - d) }
                if chosen.allSatisfy({ turn($0) >= neighbourSeparation }) { chosen.append(j) }
            }
            for j in chosen { crossed.insert(SIMD2(min(i, j), max(i, j))) }
        }
        for i in standing.indices where !standing[i].isTrunk {
            if let t = trunks.filter({ apart(i, $0) && distance(i, $0) <= braceReach }).min(by: { distance(i, $0) < distance(i, $1) }) {
                single.insert(SIMD2(min(i, t), max(i, t)))
            } else {
                var nearest: [Int: (Int, Double)] = [:]
                for j in standing.indices where j != i && apart(i, j) && distance(i, j) <= braceReach {
                    // Four quarters, centred on +x, +y, -x and -y.
                    let sector = Int(((direction(i, j) + .pi / 4) / (.pi / 2)).rounded(.down) + 4) % 4
                    if distance(i, j) < nearest[sector]?.1 ?? .infinity { nearest[sector] = (j, distance(i, j)) }
                }
                for (j, _) in nearest.values { single.insert(SIMD2(min(i, j), max(i, j))) }
            }
        }
        let ordered = crossed.sorted { ($0.x, $0.y) < ($1.x, $1.y) } + single.subtracting(crossed).sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        let crossedCount = crossed.count
        let found = (try? Parallel.map(count: ordered.count) { k -> [SLASupports.Brace] in
            let a = standing[ordered[k].x], b = standing[ordered[k].y]
            let zig = SLASupports.braces(between: a, b, settings: s, lift: lift, world: world, minimumHeight: 4)
            guard k < crossedCount else { return zig }
            return zig + SLASupports.braces(between: b, a, settings: s, lift: lift, world: world, minimumHeight: 4)
        }) ?? []
        return reinforced(found.flatMap { $0 }, standing, settings: s, lift: lift, world: world)
    }

    // MARK: Long unbraced spans

    /// A pillar may stand this tall (mm) with nothing bracing it before it's tied in.
    static let longestFreeSpan = 16.0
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

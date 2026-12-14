import Foundation
import simd

/// The Branched structure (unused by the app for now; Lattice is fixed): a few thick pillars whose tops fork out, two levels, to
/// the tips, much as a tree. Pillars stand on even grids under the part (finer where it comes close to the plate);
/// branches spread from a pillar's top, one for each direction its tips lie in; at the end of each branch short twigs
/// run up to the tips. Each tip is exactly
/// the tip planning made (same spot, same lean), so the part is held just as it was, by far fewer pillars: less resin,
/// and supports that come away together. A tip that can't fit on a tree leans onto the nearest pillar instead; only
/// the lowest starts, placed supports and tips too low to fork keep a straight pillar of their own.
/// Higher secondary starts may reuse the scaffold below a preserved tip and a short vertical terminal stem.
///
/// Every number here is a starting guess, to be tuned by test prints, not a target: pillar spacing, tips per pillar and
/// per branch, how far branches lean, and the shared pillar diameter.
enum SupportBranches {
    /// A tip that can't be on a tree of its own grid spot leans onto a pillar at most this far away (mm).
    static let leanReach = 15.0
    static let tipsPerBranch = 4
    /// Up to this many tips fan straight out from the pillar's top, one prong each, so the fork is short and the pillar
    /// (and its bracing) reaches nearly up to the part. Only bigger trees branch twice.
    static let fanTips = 12
    /// Finer grids are for tips this close to the base (mm); higher up a tip the coarse grid can't take leans onto a
    /// neighbouring pillar, or keeps its own, rather than crowd the frame with extra pillars.
    static let lowZone = 15.0
    /// Braces between tree pillars are this much of the pillar thickness, light enough to crush cleanly by hand.
    static let braceScale = 0.55
    /// Branches and twigs lean at most this far from vertical.
    static let branchLean = 45.0 * .pi / 180
    /// A tip needs this much height above the pad (mm) to fork; lower ones keep their own pillar.
    static let minimumHeight = 6.0

    /// Scales trunk diameter to the number of tips it carries so 1–2 tip sub-grid trunks stay slim while heavily
    /// loaded coarse trunks stay stiff without wasting resin.
    static func trunkRadius(for tipCount: Int, settings s: SLASupports.Settings) -> Double {
        if tipCount <= 2 { return s.pillarRadius }
        if tipCount <= 4 { return s.pillarRadius * 1.25 }
        return s.pillarRadius * 1.5
    }

    /// Tree pillars stand on even square grids anchored to the parts, never anywhere else, so the bracing between them
    /// lines up into one regular frame of diamonds. A coarse grid where there's room for branches to spread; where a
    /// spot can't take a pillar (the part comes too close to the plate, or something stands there), the grid is
    /// halved, and halved again. Each finer grid contains the coarser ones, so every pillar is on the finest.
    static let gridLevels = [10.0, 5.0, 2.5]
    static var gridPitch: Double { gridLevels[0] }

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
        guard !eligible.isEmpty else { return (pillars, [], []) }
        // The grids are anchored to the parts, not the plate, so moving them doesn't change the result.
        let bounds = Bounds(points: objects.flatMap { [$0.worldBounds.minimum, $0.worldBounds.maximum] })
        let origin = SIMD2(Double(bounds.minimum.x), Double(bounds.minimum.y))
        // Pillars that stay where they are whatever happens (starts, placed ones, low ones): trees go around them.
        let candidates = Set(eligible)
        let fixed = pillars.indices.filter { !candidates.contains($0) && !pillars[$0].onPart && !pillars[$0].joined }.map { pillars[$0] }
        // Level by level, each waiting tip goes to its nearest spot on that grid, and a spot's tips get a tree there.
        // Those it can't take wait for the next, finer grid. After the coarse grid, a tip first tries leaning onto a
        // pillar already standing, so the coarse grid carries as much as it can. On the finest grid a single tip gets
        // a pillar of its own there.
        var trees: [Tree] = []
        var waiting = eligible
        for (level, size) in gridLevels.enumerated() {
            let finest = level == gridLevels.count - 1
            var cells: [SIMD2<Int>: [Int]] = [:]
            for i in waiting where level == 0 || foot(pillars[i], settings: s).z - s.padThickness < lowZone {
                let c = foot(pillars[i], settings: s)
                cells[SIMD2(Int(((c.x - origin.x) / size).rounded()), Int(((c.y - origin.y) / size).rounded())), default: []].append(i)
            }
            var left = level == 0 ? [] : waiting.filter { foot(pillars[$0], settings: s).z - s.padThickness >= lowZone }
            for key in cells.keys.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }) {
                let group = cells[key]!, spot = origin + SIMD2(Double(key.x), Double(key.y)) * size
                guard group.count >= (finest ? 1 : 2), !trees.contains(where: { hypot($0.trunk.x - spot.x, $0.trunk.y - spot.y) < 1e-6 }),
                      let tree = tree(group, pillars, axis: spot, minimum: finest ? 1 : 2, fixed: fixed + trees.map(\.trunk),
                                      settings: s, world: world) else { left += group; continue }
                trees.append(tree)
                left += group.filter { tree.tips[$0] == nil }
            }
            if level == 0 {
                var leanedOn = Set<Int>()
                for i in left {
                    let around = fixed + left.filter { $0 != i && !leanedOn.contains($0) }.map { pillars[$0] }
                    guard let rods = lean(pillars[i], onto: trees.map(\.trunk), avoiding: around, settings: s, world: world) else { continue }
                    let t = trees.indices.first { abs(trees[$0].trunk.x - rods[0].low.x) < 1e-9 && abs(trees[$0].trunk.y - rods[0].low.y) < 1e-9 }!
                    trees[t].members.append(i); trees[t].tips[i] = joined(pillars[i], at: foot(pillars[i], settings: s), settings: s)
                    trees[t].branches += rods; leanedOn.insert(i)
                    let grown = trunkRadius(for: trees[t].tips.count, settings: s)
                    if grown > (trees[t].trunk.shaftRadius ?? s.pillarRadius) + 1e-6 {
                        var trial = trees[t].trunk; trial.shaftRadius = grown; trial.tipRadius = grown
                        if world.isClear(trial, settings: s, lift: lift, lowerContact: s.padThickness - lift, upperContact: trial.top - lift + s.tipLength) {
                            trees[t].trunk = trial
                        }
                    }
                }
                left.removeAll { leanedOn.contains($0) }
            }
            waiting = left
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
                guard let tree = tree(Array(group), pillars, axis: SIMD2(trees[t].trunk.x, trees[t].trunk.y), minimum: 1,
                                      fixed: around, settings: s, world: world),
                      !kept.contains(where: { $0.branches.contains { rodMeetsShaft($0, tree.trunk, settings: s) } }) else { continue }
                kept.append(tree)
            }
            trees = kept
            settle()
        }
        var kept = trees.indices.filter { accepted[$0] }.map { trees[$0] }
        kept.removeAll { $0.tips.isEmpty }
        var result = pillars, trunks: [SLASupports.Pillar] = [], branches: [SLASupports.Brace] = []
        for tree in kept {
            trunks.append(tree.trunk); branches += tree.branches
            for (i, tip) in tree.tips { result[i] = tip }
        }
        // Route remaining contacts as a batch. Testing each against every original shaft made neighbouring
        // contacts block one another, even when both shafts could disappear into the same scaffold.
        // Propose routes around protected shafts, then reject routes touching any shaft that must remain.
        // Rejection propagates until stable: no accepted route depends on removing a rejected route's shaft.
        let firstContact = pillars.map { $0.contactPoint.z }.min() ?? 0
        let secondaryStarts = pillars.indices.filter {
            let p = pillars[$0]
            return p.role == .anchor && !p.onPart && !p.joined
                && p.contactPoint.z >= firstContact + 4
                && foot(p, settings: s).z - s.padThickness >= lowZone
                && !pinned.contains { simd_distance($0, p.contactPoint - down) < 0.01 }
        }
        let left = (eligible + secondaryStarts).filter { !result[$0].joined }.sorted()
        let movable = Set(left)
        let retainedFixed = pillars.indices.filter { !movable.contains($0) && !result[$0].joined }.map { result[$0] }
        func route(_ i: Int, avoiding obstacles: [SLASupports.Pillar]) -> [SLASupports.Brace]? {
            guard let rods = lean(pillars[i], onto: trunks, avoiding: obstacles, settings: s, world: world,
                                  terminalStem: pillars[i].role == .anchor ? 4 : 0),
                  !rods.contains(where: { rod in obstacles.contains { rodMeetsShaft(rod, $0, settings: s) } }) else { return nil }
            return rods
        }
        var routes: [Int: [SLASupports.Brace]] = [:]
        for i in left {
            if let rods = route(i, avoiding: retainedFixed) {
                routes[i] = rods
            }
        }
        var changed = true
        while changed {
            changed = false
            let retained = left.filter { routes[$0] == nil }.map { pillars[$0] }
            for i in left {
                guard let rods = routes[i] else { continue }
                if rods.contains(where: { rod in retained.contains { rodMeetsShaft(rod, $0, settings: s) } }) {
                    if let alternative = route(i, avoiding: retainedFixed + retained) {
                        routes[i] = alternative
                    } else {
                        routes.removeValue(forKey: i); changed = true
                    }
                }
            }
        }
        var trunkCounts = kept.map { $0.tips.count }
        for i in left {
            guard let rods = routes[i] else { continue }
            result[i] = joined(pillars[i], at: foot(pillars[i], settings: s), settings: s)
            branches += rods
            if let t = trunks.indices.first(where: { abs(trunks[$0].x - rods[0].low.x) < 1e-9 && abs(trunks[$0].y - rods[0].low.y) < 1e-9 }) {
                trunkCounts[t] += 1
            }
        }
        let standingFinal = result.filter { !$0.joined && !$0.onPart }
        for t in trunks.indices {
            let grown = trunkRadius(for: trunkCounts[t], settings: s)
            guard grown > (trunks[t].shaftRadius ?? s.pillarRadius) + 1e-6 else { continue }
            var trial = trunks[t]; trial.shaftRadius = grown; trial.tipRadius = grown
            guard world.isClear(trial, settings: s, lift: lift, lowerContact: s.padThickness - lift, upperContact: trial.top - lift + s.tipLength),
                  !standingFinal.contains(where: { hypot($0.x - trial.x, $0.y - trial.y) < grown + ($0.shaftRadius ?? s.pillarRadius) + 0.3 }),
                  !trunks.indices.contains(where: { $0 != t && hypot(trunks[$0].x - trial.x, trunks[$0].y - trial.y) < grown + (trunks[$0].shaftRadius ?? s.pillarRadius) + 0.3 }),
                  !branches.contains(where: { (abs($0.low.x - trial.x) > 1e-6 || abs($0.low.y - trial.y) > 1e-6) && rodMeetsShaft($0, trial, settings: s) }) else { continue }
            trunks[t] = trial
        }
        return (result, trunks, branches)
    }

    /// The rods that lean tip `p` onto the nearest of `trunks` it can reach within the branch lean and 15 mm: a rod
    /// from the pillar to its foot (and its stub). Nil if none is clear of the part, of `avoiding` and of other pillars.
    static func lean(_ p: SLASupports.Pillar, onto trunks: [SLASupports.Pillar], avoiding others: [SLASupports.Pillar],
                     settings s: SLASupports.Settings, world: SupportGeometry, terminalStem: Double = 0) -> [SLASupports.Brace]? {
        let lift = s.padThickness + s.elevation, f = foot(p, settings: s), stem = p.tipShoulderRadius(settings: s)
        let stub = stubRod(p, settings: s)
        if let stub {
            let l = simd_distance(stub.low, stub.high); var c = stub; c.high -= (stub.high - stub.low) / l * min(0.6, l / 2)
            guard world.isClear(c, radius: stem + 0.45, lift: lift) else { return nil }
        }
        // High secondary starts keep their original tip and a straight stem below it. Only the lower load path
        // moves onto the scaffold; the first layers attached to that start see the same contact geometry.
        let end = f - SIMD3<Double>(0, 0, terminalStem)
        let terminal = terminalStem > 0 ? SLASupports.Brace(low: end, high: f, radius: stem) : nil
        if let terminal {
            guard world.isClear(terminal, radius: stem + 0.45, lift: lift),
                  !others.contains(where: { rodMeetsShaft(terminal, $0, settings: s) }),
                  !trunks.contains(where: { rodMeetsShaft(terminal, $0, settings: s) }) else { return nil }
        }
        let near = trunks.indices.filter { hypot(trunks[$0].x - f.x, trunks[$0].y - f.y) <= leanReach }
            .sorted { hypot(trunks[$0].x - f.x, trunks[$0].y - f.y) < hypot(trunks[$1].x - f.x, trunks[$1].y - f.y) }
        for t in near {
            let trunk = trunks[t], run = hypot(trunk.x - f.x, trunk.y - f.y)
            let z = min(trunk.top, end.z - max(1, run / tan(branchLean)))
            guard z - s.padThickness >= 2 else { continue }
            let rod = SLASupports.Brace(low: SIMD3(trunk.x, trunk.y, z), high: end, radius: stem)
            guard world.isClear(rod, radius: stem + 0.45, lift: lift),
                  !others.contains(where: { rodMeetsShaft(rod, $0, settings: s) }),
                  !trunks.indices.contains(where: { $0 != t && rodMeetsShaft(rod, trunks[$0], settings: s) }) else { continue }
            return [rod] + (terminal.map { [$0] } ?? []) + (stub.map { [$0] } ?? [])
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
        return simd_distance(f, head.knee) > 1e-6 ? SLASupports.Brace(low: f, high: head.knee, radius: p.tipShoulderRadius(settings: s)) : nil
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

    /// One pillar for `group`: its tips split by direction into branches; each branch ends below its tips, and a twig
    /// runs up from there to each tip's foot. Tips whose twig or branch would meet the part are left out (the result
    /// doesn't hold them); nil if fewer than two can be held, or the pillar can't stand.
    static func tree(_ group: [Int], _ pillars: [SLASupports.Pillar], axis spot: SIMD2<Double>, minimum: Int = 2, fixed: [SLASupports.Pillar] = [],
                     settings s: SLASupports.Settings, world: SupportGeometry) -> Tree? {
        let lift = s.padThickness + s.elevation
        // Do not pull an entire crown down to one lower protrusion in the same XY cell.
        // Separate distinct height bands; the lower contacts can attach to this trunk's side in lean().
        let heights: [(Int, Double)] = group.map { i -> (Int, Double) in
            let f = foot(pillars[i], settings: s)
            let run: Double = hypot(f.x-spot.x, f.y-spot.y)
            let height: Double = f.z - max(1.0, run / tan(branchLean))
            return (i, height)
        }
        let orderedHeights = heights.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 < $1.1 }
        var first = 0
        if orderedHeights.count > 2 {
            for i in 1..<orderedHeights.count where orderedHeights[i].1-orderedHeights[i-1].1 > 4
                && orderedHeights.count-i >= minimum { first = i }
        }
        var members = orderedHeights.dropFirst(first).map { $0.0 }.sorted(), fixed = fixed
        for _ in 0..<3 {
            guard members.count >= max(1, minimum) else { return nil }
            let feet = Dictionary(uniqueKeysWithValues: members.map { ($0, foot(pillars[$0], settings: s)) })
            let radius = trunkRadius(for: members.count, settings: s), branchRadius = max(s.tipRadius, min(s.pillarRadius, s.pillarRadius * 0.83))
            let axis = spot
            // Tips grouped by the direction they lie in from the pillar, a branch for each few.
            func direction(_ i: Int) -> Double { atan2(feet[i]!.y - axis.y, feet[i]!.x - axis.x) }
            let order = members.sorted { direction($0) == direction($1) ? $0 < $1 : direction($0) < direction($1) }
            let count = max(1, Int((Double(order.count) / Double(tipsPerBranch)).rounded(.up)))
            // A pillar with a few tips, or a branch with one or two, splits straight to them (a clean Y): twigs only
            // where a branch carries three or more.
            let forks = members.count <= fanTips ? order.map { [$0] }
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
                        let twig = SLASupports.Brace(low: junction, high: f, radius: pillars[i].tipShoulderRadius(settings: s))
                        guard clear(twig, twig: pillars[i].head == nil) else { failed.append(i); continue }
                        twigs.append(twig)
                    }
                    tips[i] = joined(pillars[i], at: f, settings: s)
                }
                // Stubs of tips whose twig failed go with them.
                twigs.removeAll { t in fork.contains { failed.contains($0) && stubRod(pillars[$0], settings: s) == t } }
                if fork.contains(where: { tips[$0] != nil }) { branches.append(rod); branches += twigs }
            }
            if failed.isEmpty { return Tree(members: members, trunk: trunk, tips: tips, branches: branches) }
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

    /// Short crowns can stand on two descending frame members instead of duplicating a shaft to the raft.
    /// Both hosts must remain grounded, each may carry only one crown, and all crown branches stay above the cut.
    /// The two carriers become load-bearing branches, so pruning must preserve their host shafts as dependencies.
    static func supportCrowns(_ plan: inout SLASupports.Plan, world: SupportGeometry) -> Int {
        let s = plan.settings
        func on(_ p: SLASupports.Pillar, _ q: SIMD3<Double>) -> Bool {
            abs(p.x-q.x) < 1e-6 && abs(p.y-q.y) < 1e-6
        }
        var groundedHosts = Set<Int>(), suspended = Set<Int>(), carriers = Set<Int>()
        let order = plan.trunks.indices.sorted { plan.trunks[$0].top > plan.trunks[$1].top }
        for i in order where !groundedHosts.contains(i) {
            let p = plan.trunks[i], radius = p.shaftRadius ?? s.pillarRadius
            let attachment = plan.branches.filter { on(p,$0.low) }.map { $0.low.z }.min() ?? p.top
            let incoming = plan.braces.indices.filter {
                let b = plan.braces[$0]
                return on(p,b.high) && b.high.z <= attachment-2 && b.high.z >= s.padThickness+10
            }.sorted { plan.braces[$0].high.z > plan.braces[$1].high.z }
            var chosen: [(Int,Int)] = []
            for a in incoming {
                let first = plan.braces[a]
                guard let hostA = plan.trunks.indices.first(where: { $0 != i && on(plan.trunks[$0],first.low) }),
                      !suspended.contains(hostA), !groundedHosts.contains(hostA) else { continue }
                for b in incoming where b != a && abs(plan.braces[b].high.z-first.high.z) < 1e-6 {
                    let second = plan.braces[b]
                    guard let hostB = plan.trunks.indices.first(where: { $0 != i && on(plan.trunks[$0],second.low) }),
                          hostB != hostA, !suspended.contains(hostB), !groundedHosts.contains(hostB) else { continue }
                    let u = simd_normalize(SIMD2(first.low.x-p.x,first.low.y-p.y))
                    let v = simd_normalize(SIMD2(second.low.x-p.x,second.low.y-p.y))
                    guard simd_dot(u,v) <= 0.5 else { continue }
                    let r = max(s.braceRadius, radius*0.85)
                    guard world.isClear(first,radius:r+0.3,lift:plan.lift),
                          world.isClear(second,radius:r+0.3,lift:plan.lift) else { continue }
                    chosen = [(a,hostA),(b,hostB)]; break
                }
                if !chosen.isEmpty { break }
            }
            guard chosen.count == 2 else { continue }
            let level = plan.braces[chosen[0].0].high.z
            plan.trunks[i].bottom = level
            suspended.insert(i)
            for (braceIndex,host) in chosen {
                groundedHosts.insert(host); carriers.insert(braceIndex)
                var rod = plan.braces[braceIndex]; rod.radius = max(s.braceRadius,radius*0.85)
                plan.branches.append(rod)
            }
        }
        plan.braces = plan.braces.enumerated().filter { index,b in
            !carriers.contains(index) && !suspended.contains { i in
                let p = plan.trunks[i]
                return (on(p,b.low) && b.low.z < p.bottom-1e-6) || (on(p,b.high) && b.high.z < p.bottom-1e-6)
            }
        }.map { $0.element }
        return suspended.count
    }

    // MARK: Bracing

    /// Tree pillars are braced to their neighbours along their grid row and column; one with none to its two or three
    /// nearest tree pillars, each in a clearly different direction (the nearest few can all lie one way). Braces are crossed: two zig-zags, one starting from each pillar, make a
    /// column of X's on shared storeys. Off-grid exceptions get single ties instead of a second diagonal mesh. A pillar of its own is tied by one zig-zag to
    /// the nearest tree pillar, or where there is none, to its neighbour on each side. Brace rises are whole scaffold storeys and always at least their horizontal run.
    static let braceReach = 16.0
    static let bracedNeighbours = 3
    static let neighbourSeparation = 60.0 * .pi / 180
    static func braces(_ shafts: [SLASupports.Pillar], settings s: SLASupports.Settings, lift: Double, world: SupportGeometry) -> [SLASupports.Brace] {
        // A tree pillar has no tip at its top to keep clear of (its branches start there), so bracing goes on up it.
        let braceSettings: SLASupports.Settings = {
            var result = s; result.braceRadius = max(s.braceRadius, s.pillarRadius * braceScale); return result
        }()
        let standing = shafts.filter { !$0.onPart }.map { p in var p = p; if p.isTrunk { p.top += s.tipLength }; return p }
        let trunks = standing.indices.filter { standing[$0].isTrunk }
        func distance(_ i: Int, _ j: Int) -> Double { hypot(standing[i].x - standing[j].x, standing[i].y - standing[j].y) }
        func apart(_ i: Int, _ j: Int) -> Bool {
            distance(i, j) > (standing[i].shaftRadius ?? s.pillarRadius) + (standing[j].shaftRadius ?? s.pillarRadius)
        }
        func direction(_ i: Int, _ j: Int) -> Double { atan2(standing[j].y - standing[i].y, standing[j].x - standing[i].x) }
        var crossed = Set<SIMD2<Int>>(), single = Set<SIMD2<Int>>()
        // Along its row and its column, each way, the nearest tree pillar (within a coarse grid step). Every pillar is
        // on the finest grid and every pair starts at the same height, so all their X's fall on one diagonal lattice
        // and line up into even diamonds. Fine-grid pillars use the same storeys, not tiny brace ladders.
        func aligned(_ i: Int, _ j: Int) -> Bool {
            min(abs(standing[i].x - standing[j].x), abs(standing[i].y - standing[j].y)) < 1e-6
        }
        var onGrid = Set<Int>()
        for i in trunks {
            var nearest: [Int: (Int, Double)] = [:]
            for j in trunks where j != i && aligned(i, j) && apart(i, j) && distance(i, j) <= gridPitch + 1e-6 {
                let sector = Int(((direction(i, j) + .pi / 4) / (.pi / 2)).rounded(.down) + 4) % 4
                if distance(i, j) < nearest[sector]?.1 ?? .infinity { nearest[sector] = (j, distance(i, j)) }
            }
            for (j, _) in nearest.values { crossed.insert(SIMD2(min(i, j), max(i, j))); onGrid.insert(i); onGrid.insert(j) }
        }
        for i in trunks where !onGrid.contains(i) {
            var chosen: [Int] = []
            for j in trunks.filter({ $0 != i && apart(i, $0) && distance(i, $0) <= braceReach }).sorted(by: { distance(i, $0) < distance(i, $1) })
            where chosen.count < bracedNeighbours {
                let turn = { (k: Int) -> Double in let d = abs(direction(i, j) - direction(i, k)); return min(d, 2 * .pi - d) }
                if chosen.allSatisfy({ turn($0) >= neighbourSeparation }) { chosen.append(j) }
            }
            for j in chosen { single.insert(SIMD2(min(i, j), max(i, j))) }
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
            var a = standing[ordered[k].x], b = standing[ordered[k].y]
            let pitch = (!a.isTrunk || !b.isTrunk) ? gridPitch / 2 : gridPitch
            if k >= crossedCount && a.top < b.top { swap(&a, &b) }
            let zig = SLASupports.braces(between: a, b, settings: braceSettings, lift: lift, world: world, minimumHeight: 4, scaffoldPitch: pitch)
            guard k < crossedCount else { return zig }
            return zig + SLASupports.braces(between: b, a, settings: braceSettings, lift: lift, world: world, minimumHeight: 4, scaffoldPitch: pitch)
        }) ?? []
        return reinforced(found.flatMap { $0 }, standing, settings: braceSettings, lift: lift, world: world).map { b in
            var b = b; b.radius = braceSettings.braceRadius; return b
        }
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
            let pitch = (!p.isTrunk || !q.isTrunk) ? gridPitch / 2 : gridPitch
            let (first, second) = p.top >= q.top ? (p, q) : (q, p)
            let ties = SLASupports.braces(between: first, second, settings: s, lift: lift, world: world, minimumHeight: 4, scaffoldPitch: pitch)
                .filter { $0.high.z > gap.low && $0.low.z < gap.high && !result.contains($0) }
            result += ties
        }
        return result
    }
}

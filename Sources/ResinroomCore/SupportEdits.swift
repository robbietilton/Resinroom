import Foundation
import simd

/// What the user changed by hand on one part. Everything is in the part's own coordinates, so edits
/// follow it through moves, rotations and scaling and survive every automatic re-plan.
public struct SupportEdits: Codable, Equatable, Sendable {
    public enum PaintKind: String, Codable, Sendable { case noSupports, moreSupports }
    public struct Stamp: Codable, Equatable, Sendable {
        public var center: SIMD3<Float>, radius: Float, kind: PaintKind
        public init(center: SIMD3<Float>, radius: Float, kind: PaintKind) {
            self.center = center; self.radius = radius; self.kind = kind
        }
    }
    /// Supports the user placed. These are kept even inside a no-support area.
    public var pins: [SIMD3<Float>] = []
    /// Automatic supports the user deleted.
    public var removed: [SIMD3<Float>] = []
    public var stamps: [Stamp] = []
    public init() {}
    public var isEmpty: Bool { pins.isEmpty && removed.isEmpty && stamps.isEmpty }

    static let matchDistance: Float = 0.05
    /// Local mm around a deleted support where the planner won't put another.
    public static let removedMarkRadius: Float = 0.75

    public mutating func addPin(_ point: SIMD3<Float>) {
        removed.removeAll { simd_distance($0,point) < Self.removedMarkRadius }
        pins.append(point)
    }
    /// Deletes a support at `point`: a placed one simply goes away, an automatic one is remembered as removed.
    public mutating func removeSupport(at point: SIMD3<Float>) {
        if let i = pins.firstIndex(where: { simd_distance($0,point) < Self.matchDistance }) { pins.remove(at: i) }
        else { removed.append(point) }
    }
    /// New paint replaces the other kind beneath it and skips stamps that would add nothing.
    public mutating func paint(_ stroke: [Stamp]) {
        for stamp in stroke {
            stamps.removeAll { $0.kind != stamp.kind && simd_distance($0.center,stamp.center) < stamp.radius }
            let redundant = stamps.contains {
                $0.kind == stamp.kind && $0.radius >= stamp.radius && simd_distance($0.center,stamp.center) < stamp.radius*0.25
            }
            if !redundant { stamps.append(stamp) }
        }
    }
    /// Clears paint and removed-support marks under an eraser. Placed supports stay.
    public mutating func erase(center: SIMD3<Float>, radius: Float) {
        stamps.removeAll { simd_distance($0.center,center) < radius+$0.radius*0.5 }
        removed.removeAll { simd_distance($0,center) < radius }
    }
}

/// Picking used by the Supports tool. Kept here because it needs no GPU or window.
public enum SupportEditing {
    public struct SurfaceHit: Equatable, Sendable {
        public var objectID: UUID
        /// In the part's own coordinates.
        public var local: SIMD3<Float>
        /// In the coordinates the ray was given in.
        public var world: SIMD3<Float>
        public var worldNormal: SIMD3<Float>
        /// Facing out of the surface, in the part's own coordinates.
        public var localNormal: SIMD3<Float>
        public var distance: Float
        /// A tip can reach a surface facing down or to the side, not one facing up.
        public var canTakeSupport: Bool { worldNormal.z <= 0.05 }
    }
    public struct PillarHit: Equatable, Sendable {
        public var entry: Int, pillar: Int
        /// Tip position in stored plate coordinates (no display offset).
        public var contact: SIMD3<Float>
        public var displayTop: SIMD3<Float>, displayBottom: SIMD3<Float>
        /// Where a leaning tip goes from the top of the shaft, when it has one.
        public var displayKnee: SIMD3<Float>? = nil, displayContact: SIMD3<Float>? = nil
        public var radius: Float
    }
    /// One group's plan with the offset that places its pillars where they are displayed.
    public struct PlacedPlan: Sendable {
        public var plan: SLASupports.Plan
        public var storedTranslation: SIMD3<Float>, displayTranslation: SIMD3<Float>
        public init(plan: SLASupports.Plan, storedTranslation: SIMD3<Float>, displayTranslation: SIMD3<Float>) {
            self.plan = plan; self.storedTranslation = storedTranslation; self.displayTranslation = displayTranslation
        }
    }
    /// The nearest surface along a ray, with exact triangle tests in part coordinates.
    public static func surface(objects: [SceneObject], origin: SIMD3<Float>, direction: SIMD3<Float>) throws -> SurfaceHit? {
        var nearest: SurfaceHit?
        for object in objects {
            let matrix = object.transform.matrix, inverse = matrix.inverse
            let o4 = inverse*SIMD4(origin,1), d4 = inverse*SIMD4(direction,0)
            let o = SIMD3(o4.x,o4.y,o4.z), d = SIMD3(d4.x,d4.y,d4.z)
            let mesh = object.mesh
            for i in stride(from: 0,to: mesh.indices.count,by: 3) {
                if i.isMultiple(of: 12288) { try Task.checkCancellation() }
                let a = mesh.positions[Int(mesh.indices[i])], b = mesh.positions[Int(mesh.indices[i+1])], c = mesh.positions[Int(mesh.indices[i+2])]
                let e1 = b-a, e2 = c-a, h = simd_cross(d,e2), determinant = simd_dot(e1,h)
                if abs(determinant) < 1e-10 { continue }
                let f = 1/determinant, s = o-a, u = f*simd_dot(s,h)
                if u < 0 || u > 1 { continue }
                let q = simd_cross(s,e1), v = f*simd_dot(d,q)
                if v < 0 || u+v > 1 { continue }
                // The local direction keeps the world ray's length scale, so t compares across parts.
                let t = f*simd_dot(e2,q)
                guard t > 0, t < (nearest?.distance ?? .infinity) else { continue }
                let local = o+d*t, n = simd_cross(e1,e2)
                // Normals transform by the inverse transpose, which also handles a mirrored part.
                let w = inverse.transpose*SIMD4(n,0)
                let flip: Float = simd_determinant(matrix) < 0 ? -1 : 1
                nearest = SurfaceHit(objectID: object.id,local: local,world: origin+direction*t,
                                     worldNormal: simd_normalize(SIMD3(w.x,w.y,w.z)*flip),localNormal: simd_normalize(n),distance: t)
            }
        }
        return nearest
    }
    /// The support a ray points at. A direct hit in front wins; otherwise the closest within `tolerance`.
    public static func pillar(in plans: [PlacedPlan], origin: SIMD3<Float>, direction: SIMD3<Float>, tolerance: Float) -> PillarHit? {
        var direct: (Float,PillarHit)?, near: (Float,PillarHit)?
        for (e,placed) in plans.enumerated() {
            let lift = placed.plan.lift
            for (i,p) in placed.plan.pillars.enumerated() {
                let radius = Float(p.shaftRadius ?? placed.plan.settings.pillarRadius)
                let top = SIMD3(Float(p.x),Float(p.y),Float(p.top-lift))+placed.displayTranslation
                let bottom = SIMD3(Float(p.x),Float(p.y),Float(p.bottom-lift))+placed.displayTranslation
                let contact = SIMD3<Float>(p.contactPoint-SIMD3(0,0,lift))
                var (gap,along) = distance(origin: origin,direction: direction,from: bottom,to: top)
                let knee = p.head.map { SIMD3<Float>($0.knee-SIMD3(0,0,lift))+placed.displayTranslation }
                if let knee {
                    let tip = distance(origin: origin,direction: direction,from: knee,to: contact+placed.displayTranslation)
                    if tip.0 < gap { (gap,along) = tip }
                }
                guard along > 0, gap <= max(radius,tolerance) else { continue }
                var hit = PillarHit(entry: e,pillar: i,contact: contact+placed.storedTranslation,displayTop: top,displayBottom: bottom,radius: radius)
                if p.head != nil { hit.displayKnee = knee; hit.displayContact = contact+placed.displayTranslation }
                if gap <= radius { if along < (direct?.0 ?? .infinity) { direct = (along,hit) } }
                else if gap < (near?.0 ?? .infinity) { near = (gap,hit) }
            }
        }
        return direct?.1 ?? near?.1
    }
    /// `entry`'s plan with one more support at `contact` (stored plate coordinates), shown straight away
    /// while the full plan catches up. Nil when one is already there or none can stand there.
    public static func adding(contact: SIMD3<Float>, to entry: SupportPreviewCache.Entry) throws -> SLASupports.Plan? {
        var plan = entry.plan
        let p = SIMD3<Double>(contact-entry.translation)
        guard !plan.pillars.contains(where: { simd_distance($0.contactPoint-SIMD3(0,0,plan.lift),p) < 0.02 }),
              let pillar = AdaptiveSupportPlanner.placedPillar(at: p,settings: plan.settings,world: SupportGeometry(entry.request.objects),
                                                               thickness: entry.request.thickness) else { return nil }
        plan.pillars.append(pillar)
        try plan.refreshPad()
        return plan
    }
    /// `entry`'s plan without the support at `contact`. Nil when it's already gone.
    public static func removing(contact: SIMD3<Float>, from entry: SupportPreviewCache.Entry) throws -> SLASupports.Plan? {
        var plan = entry.plan
        let p = SIMD3<Double>(contact-entry.translation)
        guard let i = plan.pillars.firstIndex(where: { simd_distance($0.contactPoint-SIMD3(0,0,plan.lift),p) < 0.02 }) else { return nil }
        let gone = plan.pillars.remove(at: i)
        func touches(_ q: SIMD3<Double>) -> Bool { abs(q.x-gone.x) < 1e-6 && abs(q.y-gone.y) < 1e-6 }
        func sameShaft(_ p: SLASupports.Pillar) -> Bool { abs(p.x-gone.x) < 1e-6 && abs(p.y-gone.y) < 1e-6 }
        // A shared trunk stays while any other tip still uses it.
        if !gone.joined || !plan.pillars.contains(where: { $0.joined && sameShaft($0) }) {
            plan.trunks.removeAll(where: sameShaft)
            plan.braces.removeAll { touches($0.low) || touches($0.high) }
        }
        try plan.refreshPad()
        return plan
    }
    /// Which of `objects` a support tip belongs to, and the tip in that part's coordinates.
    public static func owner(of contact: SIMD3<Float>, among objects: [SceneObject]) -> (id: UUID, local: SIMD3<Float>)? {
        var best: (Float,UUID)?
        for object in objects {
            let b = object.worldBounds
            let outside = simd_length(simd_max(simd_max(b.minimum-contact,contact-b.maximum),.zero))
            if outside < (best?.0 ?? .infinity) { best = (outside,object.id) }
        }
        guard let best, best.0 < 0.25, let object = objects.first(where: { $0.id == best.1 }) else { return nil }
        let local = object.transform.matrix.inverse*SIMD4(contact,1)
        return (object.id,SIMD3(local.x,local.y,local.z))
    }
    /// Shortest distance from a ray to a segment, and how far along the ray that is.
    private static func distance(origin: SIMD3<Float>, direction: SIMD3<Float>, from a: SIMD3<Float>, to b: SIMD3<Float>) -> (Float,Float) {
        let axis = b-a, w = origin-a
        let aa = simd_dot(axis,axis), ab = simd_dot(axis,direction), bb = simd_dot(direction,direction)
        let aw = simd_dot(axis,w), bw = simd_dot(direction,w), denominator = aa*bb-ab*ab
        var s: Float = aa > 1e-9 ? min(1,max(0,aw/aa)) : 0
        if abs(denominator) > 1e-9 { s = min(1,max(0,(aw*bb-ab*bw)/denominator)) }
        let closest = a+axis*s, t = simd_dot(closest-origin,direction)/max(bb,1e-9)
        return (simd_distance(closest,origin+direction*t),t)
    }
}

/// Edits in plate coordinates, for one planning pass.
struct SupportEditRegions {
    /// Fast lookup for "is this point inside any of these spheres?" over up to a million samples.
    struct Zones {
        private var cell: Double = 1, zones: [(SIMD3<Double>,Double)] = [], grid: [SIMD3<Int32>:[Int]] = [:]
        init(_ items: [(SIMD3<Double>,Double)]) {
            zones = items
            cell = max(items.map(\.1).max() ?? 1,0.25)
            for (i,zone) in items.enumerated() { grid[key(zone.0),default: []].append(i) }
        }
        private func key(_ p: SIMD3<Double>) -> SIMD3<Int32> {
            SIMD3(Int32((p.x/cell).rounded(.down)),Int32((p.y/cell).rounded(.down)),Int32((p.z/cell).rounded(.down)))
        }
        func contains(_ p: SIMD3<Double>) -> Bool {
            guard !zones.isEmpty else { return false }
            let k = key(p)
            for x in -1...1 { for y in -1...1 { for z in -1...1 {
                guard let list = grid[k &+ SIMD3(Int32(x),Int32(y),Int32(z))] else { continue }
                for i in list where simd_distance_squared(zones[i].0,p) <= zones[i].1*zones[i].1 { return true }
            }}}
            return false
        }
    }
    var pins: [SIMD3<Double>] = []
    private(set) var hasRemovals = false
    private(set) var paintsMore = false
    let noSupports: Zones, moreSupports: Zones, removedTips: Zones, removedReach: Zones, holes: Zones
    /// `reach` is how far one support's coverage extends. A deleted support's area is the user's call.
    init(objects: [SceneObject], reach: Double) {
        var no: [(SIMD3<Double>,Double)] = [], more: [(SIMD3<Double>,Double)] = []
        var tips: [(SIMD3<Double>,Double)] = [], around: [(SIMD3<Double>,Double)] = [], pins: [SIMD3<Double>] = [], cut: [(SIMD3<Double>,Double)] = []
        for object in objects {
            // A support can't land on material a hole removes.
            for cylinder in object.holeCylinders() { cut.append((SIMD3<Double>(cylinder.start),Double(cylinder.radius)+0.5)) }
            guard let edits = object.supports?.edits, !edits.isEmpty else { continue }
            let matrix = object.transform.matrix
            func world(_ p: SIMD3<Float>) -> SIMD3<Double> {
                let w = matrix*SIMD4(p,1); return SIMD3<Double>(Double(w.x),Double(w.y),Double(w.z))
            }
            let size = Double(simd_length(matrix.columns.0)+simd_length(matrix.columns.1)+simd_length(matrix.columns.2))/3
            pins += edits.pins.map(world)
            for stamp in edits.stamps {
                let zone = (world(stamp.center),Double(stamp.radius)*size)
                if stamp.kind == .noSupports { no.append(zone) } else { more.append(zone) }
            }
            for point in edits.removed {
                tips.append((world(point),Double(SupportEdits.removedMarkRadius)*size))
                around.append((world(point),reach))
            }
        }
        self.pins = pins
        hasRemovals = !no.isEmpty || !tips.isEmpty
        paintsMore = !more.isEmpty
        noSupports = Zones(no); moreSupports = Zones(more); removedTips = Zones(tips); removedReach = Zones(around); holes = Zones(cut)
    }
    /// True when no automatic support of this kind may sit at `p`. A start's anchor keeps clear of the whole
    /// area of a deleted support, or the repair pass would put the same support straight back.
    func blocks(_ p: SIMD3<Double>, anchor: Bool) -> Bool {
        noSupports.contains(p) || holes.contains(p) || (anchor ? removedReach : removedTips).contains(p)
    }
}

/// What the Supports panel tells someone about the parts they have selected.
public struct SupportReport: Equatable, Sendable {
    public var supports: Int, resin: Double
    public var warnings: [String]
    /// mm² added in one layer before it's called a big flat area. Provisional, not from test prints.
    static let largeFlatLayer = 200.0
    public var summary: String {
        "\(supports) \(supports == 1 ? "support" : "supports") · about \(resin.formatted(.number.precision(.fractionLength(1)))) ml of support resin"
    }
    /// Nil when none of `parts` have supports. Parts planned together share one pad and one set of braces,
    /// so each gets a share of the resin by its number of supports.
    public static func make(parts: Set<UUID>, entries: [SupportPreviewCache.Entry]) -> SupportReport? {
        var count = 0, resin = 0.0, starts = 0, gaps = 0, rejected = 0, cups = 0, skipped = 0.0, flat = 0.0, weak = false, found = false
        for entry in entries where entry.request.objects.contains(where: { parts.contains($0.id) }) {
            found = true
            let plan = entry.plan, objects = entry.request.objects
            let owned = objects.allSatisfy { parts.contains($0.id) } ? plan.pillars.count : plan.pillars.filter { pillar in
                let tip = SIMD3<Float>(pillar.contactPoint-SIMD3(0,0,plan.lift))
                return SupportEditing.owner(of: tip,among: objects).map { parts.contains($0.id) } ?? false
            }.count
            count += owned
            if !plan.pillars.isEmpty { resin += SLASupports.volume(plan)*Double(owned)/Double(plan.pillars.count) }
            guard let d = plan.diagnostics else { continue }
            starts += d.unresolvedStarts; gaps += d.unresolvedSurfaceRegions; rejected += d.rejectedPins
            skipped += d.skippedOverhangArea; flat = max(flat,d.largestFlatStep)
            cups += d.cupPoints.filter { point in
                SupportEditing.owner(of: SIMD3<Float>(point),among: objects).map { parts.contains($0.id) } ?? false
            }.count
            weak = weak || d.contactArea < d.contactAreaTarget*0.9
        }
        guard found else { return nil }
        var warnings: [String] = []
        if starts > 0 { warnings.append(starts == 1 ? "1 spot starts printing in mid-air with no support." : "\(starts) spots start printing in mid-air with no support.") }
        if cups > 0 { warnings.append(cups == 1 ? "Hollow area can trap resin like a suction cup. Turn its opening toward the plate, or add a hole near its lowest point." : "\(cups) hollow areas can trap resin like suction cups. Turn their openings toward the plate, or add a hole near each one's lowest point.") }
        if flat > largeFlatLayer { warnings.append("Big flat area may fail to print. Tilt the part.") }
        if weak { warnings.append("Supports may be too weak for this part. Try a stronger level or tilt it.") }
        if gaps > 0 { warnings.append(gaps == 1 ? "1 area couldn't get supports. Try tilting the part." : "\(gaps) areas couldn't get supports. Try tilting the part.") }
        // Tiny leftovers around a deleted support aren't worth a warning.
        if skipped >= 1 { warnings.append("Your edits left about \(Int(skipped.rounded())) mm² of overhang with no support.") }
        if rejected > 0 { warnings.append(rejected == 1 ? "1 added support can't be built where it was placed." : "\(rejected) added supports can't be built where they were placed.") }
        return SupportReport(supports: count,resin: resin,warnings: warnings)
    }
}

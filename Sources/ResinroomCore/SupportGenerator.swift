import Foundation

import simd

/// Native SLA pillars, tapered contacts, rafts and braces. Uniform recipes use
/// geometry sampling; AdaptiveV1 adds layer ancestry, local roles and variable
/// dimensions. Preview/slicing share their profiles. Not physically calibrated.
public enum SLASupports {
    public struct Settings: Sendable, Equatable, Codable {
        public enum Algorithm: Int, Sendable, Codable { case uniform = 0, adaptiveV1 = 1 }
        public var algorithm: Algorithm = .uniform // Missing key preserves saved legacy recipes.
        public var maximumPillarRadius: Double { algorithm == .uniform ? pillarRadius : min(2,max(0.7,pillarRadius*1.4)) }
        public var padRadius: Double { max(maximumPillarRadius+padMargin,spacing*0.75) }
        public var elevation = 5.0      // mm between the pad top and the part's lowest point
        public var padThickness = 1.0   // mm
        public var padBevel = true      // a shallow scraper lip; solid pad, no perforations
        public var padMargin = 2.0      // mm the pad extends around each pillar
        public var pillarRadius = 0.5   // mm
        public var tipRadius = 0.2      // mm where a tip touches the part
        public var tipLength = 1.2      // mm of cone at each contact
        public var spacing = 3.0        // mm between support points under an overhang
        public var overhangAngle = 45.0 // degrees from horizontal; steeper downward faces get sparser contacts
        public var bracing = true       // zig-zag rods between neighbouring tall pillars
        public var braceRadius = 0.35   // mm
        public var braceSpan = 6.0      // mm; pillars farther apart are not braced
        public var braceMinHeight = 6.0 // mm of shared straight pillar needed before bracing
        public init() {}

        enum CodingKeys: String, CodingKey {
            case elevation, padThickness, padMargin, padBevel, pillarRadius, tipRadius, tipLength, spacing, overhangAngle
            case bracing, braceRadius, braceSpan, braceMinHeight, algorithm
        }
        /// Missing keys keep their defaults, so settings saved by older builds still load.
        public init(from decoder: any Decoder) throws {
            self.init()
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func load(_ key: CodingKeys, _ value: inout Double) throws { if let v = try c.decodeIfPresent(Double.self, forKey: key) { value = v } }
            try load(.elevation, &elevation); try load(.padThickness, &padThickness); try load(.padMargin, &padMargin)
            try load(.pillarRadius, &pillarRadius); try load(.tipRadius, &tipRadius); try load(.tipLength, &tipLength)
            try load(.spacing, &spacing); try load(.overhangAngle, &overhangAngle)
            try load(.braceRadius, &braceRadius); try load(.braceSpan, &braceSpan); try load(.braceMinHeight, &braceMinHeight)
            algorithm = try c.decodeIfPresent(Algorithm.self,forKey:.algorithm) ?? .uniform
            bracing = try c.decodeIfPresent(Bool.self, forKey: .bracing) ?? bracing
            padBevel = try c.decodeIfPresent(Bool.self,forKey: .padBevel) ?? padBevel
        }

        public enum Preset: String, CaseIterable, Identifiable, Sendable {
            case adaptive = "Adaptive", light = "Light", normal = "Normal", heavy = "Heavy"
            public var id: String { rawValue }
        }
        /// Starting points only; none has been validated in a print yet.
        public init(preset: Preset) {
            self.init()
            switch preset {
            case .adaptive: algorithm = .adaptiveV1
            case .light: spacing = 4; tipRadius = 0.15; pillarRadius = 0.4
            case .normal: break
            case .heavy: spacing = 2.2; tipRadius = 0.3; pillarRadius = 0.7
            }
        }
        /// Short name for lists and menus: the preset, or Custom once edited.
        public var displayName: String { preset?.rawValue ?? (algorithm == .adaptiveV1 ? "Adaptive (Custom)" : "Custom") }
        public var preset: Preset? {
            Preset.allCases.first { var candidate = Settings(preset: $0); candidate.padBevel = padBevel; return candidate == self }
        }
        /// Ranges keep pillars printable and the tip narrower than the pillar.
        public var isValid: Bool {
            (1...10).contains(spacing) && (0.05...1).contains(tipRadius) && (0.2...2).contains(pillarRadius) && tipRadius < pillarRadius
                && (0.5...20).contains(elevation) && (0.3...3).contains(padThickness) && (0.5...3).contains(tipLength)
                && (20...80).contains(overhangAngle) && (0...5).contains(padMargin)
                && (0.1...1).contains(braceRadius) && braceRadius <= pillarRadius && (2...15).contains(braceSpan) && (2...50).contains(braceMinHeight)
        }
    }

    public enum ContactRole: String, Sendable, Codable { case anchor, stabilization, reinforcement, overhang }
    public struct Pillar: Sendable, Equatable {
        public var x, y: Double     // plate mm
        public var top: Double      // print z of the tip contact
        public var bottom: Double   // print z where the pillar starts (pad top or a part surface)
        public var onPart: Bool     // lands on the part instead of the pad (tip at both ends)
        public var tipRadius: Double? = nil
        public var shaftRadius: Double? = nil
        public var role: ContactRole = .overhang
        public var contactZ: Double? = nil // Actual surface, before small adaptive engagement extension.

        public struct Section: Sendable { public let z: Double; public let radius: Double }
        /// The same piecewise-linear profile drives preview, slices and volume.
        public func sections(settings s: Settings) -> [Section] {
            let tip = tipRadius ?? s.tipRadius, shaft = shaftRadius ?? s.pillarRadius
            let length = max(0,top-bottom), cone = min(s.tipLength,length/(onPart ? 2:1))
            var result = [Section(z:bottom,radius:onPart ? tip:shaft)]
            if onPart && cone > 0 { result.append(Section(z:bottom+cone,radius:shaft)) }
            if top-cone > (result.last?.z ?? bottom)+1e-8 { result.append(Section(z:top-cone,radius:shaft)) }
            if top > (result.last?.z ?? bottom)+1e-8 { result.append(Section(z:top,radius:tip)) }
            return result
        }
        public func radius(at z: Double, settings s: Settings) -> Double? {
            guard z >= bottom, z <= top else { return nil }
            let profile = sections(settings:s)
            for (a,b) in zip(profile,profile.dropFirst()) where z <= b.z {
                return a.radius+(b.radius-a.radius)*(z-a.z)/max(b.z-a.z,1e-12)
            }
            return profile.last?.radius
        }
    }

    /// A straight rod between two pillars, `low` below `high`, in print coordinates.
    public struct Brace: Sendable, Equatable {
        public var low: SIMD3<Double>, high: SIMD3<Double>
    }

    public struct Plan: Sendable {
        /// Pillars, tips and pad as a triangle mesh for previews, in plate space (print z minus `lift`).
        public func mesh(sides: Int = 10) throws -> Mesh? {
            if usesComponentGeometry {
                var positions: [SIMD3<Float>] = [], indices: [UInt32] = []
                for plan in components {
                    guard let mesh = try plan.mesh(sides: sides) else { continue }
                    let offset = UInt32(positions.count), z = Float(plan.lift - lift)
                    positions += mesh.positions.map { $0 + SIMD3(0, 0, z) }
                    indices += mesh.indices.map { $0 + offset }
                }
                return positions.isEmpty ? nil : try Mesh(positions: positions, indices: indices)
            }
            guard !pillars.isEmpty else { return nil }
            guard (3...128).contains(sides) else { throw ModelError.invalid("Support preview resolution must be 3–128 sides.") }
            let s = settings
            var positions: [SIMD3<Float>] = [], indices: [UInt32] = []
            func ring(_ x: Double, _ y: Double, _ z: Double, _ r: Double) -> UInt32 {
                let start = UInt32(positions.count)
                for k in 0..<sides {
                    let a = Double(k) / Double(sides) * 2 * .pi
                    positions.append(SIMD3(Float(x + r * cos(a)), Float(y + r * sin(a)), Float(z - lift)))
                }
                return start
            }
            func band(_ low: UInt32, _ high: UInt32) {
                for k in 0..<UInt32(sides) {
                    let n = (k + 1) % UInt32(sides)
                    indices += [low + k, low + n, high + n, low + k, high + n, high + k]
                }
            }
            func cap(_ ringStart: UInt32, _ x: Double, _ y: Double, _ z: Double, up: Bool) {
                let centre = UInt32(positions.count); positions.append(SIMD3(Float(x), Float(y), Float(z - lift)))
                for k in 0..<UInt32(sides) {
                    let n = (k + 1) % UInt32(sides)
                    indices += up ? [centre, ringStart + k, ringStart + n] : [centre, ringStart + n, ringStart + k]
                }
            }
            for p in pillars {
                let sections = p.sections(settings:s)
                guard let first = sections.first, let last = sections.last else { continue }
                var low = ring(p.x,p.y,first.z,first.radius)
                cap(low,p.x,p.y,first.z,up:false)
                for section in sections.dropFirst() {
                    let high = ring(p.x,p.y,section.z,section.radius); band(low,high); low = high
                }
                cap(low,p.x,p.y,last.z,up:true)
            }
            let centers = pillars.filter { !$0.onPart }.map { SIMD2($0.x,$0.y) }
            let raft = try pad?.mesh(bottom: -lift) ?? SupportRaft.mesh(centers: centers,radius: s.padRadius,bottom: -lift,top: s.padThickness-lift,sides: sides)
            if let raft {
                let offset = UInt32(positions.count)
                positions += raft.positions; indices += raft.indices.map { $0+offset }
            }
            for b in braces {
                let axis = simd_normalize(b.high - b.low)
                let side = simd_normalize(simd_cross(axis, abs(axis.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0))), up = simd_cross(axis, side)
                func rod(_ c: SIMD3<Double>) -> UInt32 {
                    let start = UInt32(positions.count)
                    for k in 0..<sides {
                        let a = Double(k) / Double(sides) * 2 * .pi, p = c + (side * cos(a) + up * sin(a)) * s.braceRadius
                        positions.append(SIMD3(Float(p.x), Float(p.y), Float(p.z - lift)))
                    }
                    return start
                }
                let low = rod(b.low), high = rod(b.high)
                band(low,high)
                cap(low,b.low.x,b.low.y,b.low.z,up:false)
                cap(high,b.high.x,b.high.y,b.high.z,up:true)
            }
            return try Mesh(positions: positions, indices: indices)
        }

        public let settings: Settings
        public let lift: Double     // part z 0 is printed at this height
        public let pillars: [Pillar]
        public var braces: [Brace] = []
        public var objectIDs: Set<UUID> = []
        public var components: [Plan] = []
        var usesComponentGeometry = false
        public struct Diagnostics: Sendable {
            public var analysisPitch: Double
            public var analyzedLayers: Int
            public var unresolvedStarts: Int
            public var repairedStarts: Int = 0
            public var unresolvedPoints: [SIMD3<Double>] = []
            public var unresolvedSurfaceRegions: Int = 0
            public var unresolvedSurfacePoints: [SIMD3<Double>] = []
            public var prunedContacts: Int = 0
        }
        public var diagnostics: Diagnostics?
        var pad: SupportRaft.Layout?

        /// Pad, pillar and tip cross-sections at print height `z`.
        public func discs(at z: Double) -> [MeshSlicer.Disc] {
            if usesComponentGeometry { return components.flatMap { $0.discs(at: z) } }
            let s = settings
            if z < s.padThickness {
                guard z >= 0 else { return [] }
                if let pad { return pad.discs(at: z) }
                // At least 0.75 × spacing so lattice neighbours (diagonals included) overlap into one continuous slab.
                let r = s.padRadius
                return pillars.filter { !$0.onPart }.map { MeshSlicer.Disc(x: $0.x, y: $0.y, r: r) }
            }
            // A rod cut by a horizontal plane is an ellipse; three overlapping discs along the rod match it closely.
            var rods: [MeshSlicer.Disc] = []
            for b in braces where z >= b.low.z && z <= b.high.z {
                let t = (z - b.low.z) / (b.high.z - b.low.z), c = b.low + (b.high - b.low) * t
                let run = SIMD2(b.high.x - b.low.x, b.high.y - b.low.y), length = simd_length(run)
                let stretch = length > 1e-9 ? (simd_length(b.high - b.low) / (b.high.z - b.low.z) - 1) * s.braceRadius : 0
                let d = length > 1e-9 ? run / length * stretch : .zero
                for k in [-1.0, 0, 1] { rods.append(MeshSlicer.Disc(x: c.x + d.x * k, y: c.y + d.y * k, r: s.braceRadius)) }
            }
            return rods + pillars.compactMap { p in
                guard let radius = p.radius(at:z,settings:s) else { return nil }
                return MeshSlicer.Disc(x:p.x,y:p.y,r:radius)
            }
        }
    }

    /// Approximate resin in pillars/tips/braces and the merged pad, in ml. Rod overlaps are approximate.
    public static func volume(_ plan: Plan) -> Double {
        if plan.usesComponentGeometry { return plan.components.reduce(0) { $0 + volume($1) } }
        let s = plan.settings
        var total = 0.0
        for p in plan.pillars {
            let sections = p.sections(settings:s)
            for (a,b) in zip(sections,sections.dropFirst()) {
                total += Double.pi*(b.z-a.z)/3*(a.radius*a.radius+a.radius*b.radius+b.radius*b.radius)
            }
        }
        total += plan.pad?.volume ?? 0
        for brace in plan.braces { total += Double.pi*s.braceRadius*s.braceRadius*simd_distance(brace.low,brace.high) }
        return total / 1000
    }

    public static func combined(_ plans: [Plan], lift: Double) throws -> Plan? {
        guard let first = plans.first else { return nil }
        let pillars = plans.flatMap(\.pillars)
        guard pillars.count <= 50_000 else { throw ModelError.invalid("This plate would need more than 50,000 supports.") }
        var result = Plan(settings: first.settings, lift: lift, pillars: pillars)
        result.components = plans; result.usesComponentGeometry = true
        result.braces = plans.flatMap(\.braces); result.objectIDs = Set(plans.flatMap(\.objectIDs))
        var diagnostics = Plan.Diagnostics(analysisPitch: 0, analyzedLayers: 0, unresolvedStarts: 0)
        var hasDiagnostics = false
        for plan in plans {
            guard let d = plan.diagnostics else { continue }; hasDiagnostics = true
            diagnostics.analysisPitch = max(diagnostics.analysisPitch, d.analysisPitch)
            diagnostics.analyzedLayers += d.analyzedLayers
            diagnostics.unresolvedStarts += d.unresolvedStarts
            diagnostics.repairedStarts += d.repairedStarts
            diagnostics.unresolvedSurfaceRegions += d.unresolvedSurfaceRegions
            diagnostics.prunedContacts += d.prunedContacts
            let delta = SIMD3<Double>(0, 0, plan.lift - lift)
            diagnostics.unresolvedPoints += d.unresolvedPoints.map { $0 + delta }
            diagnostics.unresolvedSurfacePoints += d.unresolvedSurfacePoints.map { $0 + delta }
        }
        result.diagnostics = hasDiagnostics ? diagnostics : nil
        return result
    }

    /// Plans supports for parts on the plate (part z is measured from the plate; parts may float).
    public static func plan(_ objects: [SceneObject], settings: Settings, thickness: Double,
                            isCancelled: @Sendable () -> Bool = { false }) throws -> Plan {
        guard settings.isValid,thickness.isFinite,thickness>0 else { throw ModelError.invalid("Invalid support settings or layer height.") }
        let groups = SupportPreviewCache.groups(objects,settings:settings)
        guard !groups.isEmpty else { throw ModelError.invalid("There is nothing on the plate to support.") }
        let plans = try groups.map { group in
            if isCancelled() { throw CancellationError() }
            return try planGroup(group,settings:settings,thickness:thickness,isCancelled:isCancelled)
        }
        if plans.count == 1 {
            var result = plans[0]; result.components = plans; return result
        }
        var result = Plan(settings:settings,lift:settings.padThickness+settings.elevation,pillars:plans.flatMap(\.pillars))
        guard result.pillars.count <= 50_000 else { throw ModelError.invalid("This plate would need more than 50,000 supports.") }
        if settings.algorithm == .adaptiveV1 {
            var diagnostics=Plan.Diagnostics(analysisPitch:0.5,analyzedLayers:0,unresolvedStarts:0)
            for plan in plans {
                if let d=plan.diagnostics {
                    diagnostics.analysisPitch=max(diagnostics.analysisPitch,d.analysisPitch)
                    diagnostics.analyzedLayers += d.analyzedLayers
                    diagnostics.unresolvedStarts += d.unresolvedStarts
                    diagnostics.repairedStarts += d.repairedStarts
                    diagnostics.unresolvedPoints += d.unresolvedPoints
                    diagnostics.unresolvedSurfaceRegions += d.unresolvedSurfaceRegions
                    diagnostics.unresolvedSurfacePoints += d.unresolvedSurfacePoints
                    diagnostics.prunedContacts += d.prunedContacts
                }
            }
            result.diagnostics=diagnostics
        }
        result.braces = plans.flatMap(\.braces); result.objectIDs = Set(groups.flatMap { $0.map(\.id) }); result.components = plans
        result.pad = try SupportRaft.layout(centers:result.pillars.filter { !$0.onPart }.map { SIMD2($0.x,$0.y) },
            radius:settings.padRadius,height:settings.padThickness,
            pillarRadius:settings.maximumPillarRadius,beveled:settings.padBevel,isCancelled:isCancelled)
        return result
    }
    private static func planGroup(_ objects: [SceneObject],settings: Settings,thickness: Double,
                                  isCancelled: @Sendable () -> Bool) throws -> Plan {
        if settings.algorithm == .adaptiveV1 {
            return try AdaptiveSupportPlanner.plan(objects,settings:settings,thickness:thickness,isCancelled:isCancelled)
        }
        let world = SupportGeometry(objects)
        guard !world.triangles.isEmpty else { throw ModelError.invalid("There is nothing on the plate to support.") }
        let lift = settings.padThickness + settings.elevation, cover = settings.spacing * 0.75
        let denseNormal = cos(settings.overhangAngle * .pi / 180)
        var points = PointGrid(cell: cover)

        // 1. Lowest points and edges (no lower neighbour) need tips even when their faces are steep enough to
        //    hold themselves: a downward point, or the bottom edge of a tilted part. Placed first so faces
        //    fill in around these exact contacts rather than crowding them out.
        let minima = world.localMinima()
        for vertex in minima.points { points.insert(vertex, minimumDistance: cover) }
        for (a, b) in minima.edges {
            let steps = max(Int((simd_distance(a, b) / (settings.spacing / 2)).rounded(.up)), 1)
            for i in 0...steps { points.insert(a + (b - a) * (Double(i) / Double(steps)), minimumDistance: cover) }
        }

        // 2. All downward faces need distributed attachment, even when individually steep enough to grow
        //    between layers. A hard angle cutoff leaves a corner-balanced solid on one tip. Increase spacing
        //    continuously beyond the dense-support angle instead; exactly vertical/upward faces are excluded.
        for (index, t) in world.triangles.enumerated() {
            if index.isMultiple(of: 4096), isCancelled() { throw CancellationError() }
            let n = simd_cross(t.1 - t.0, t.2 - t.0), length = simd_length(n)
            guard length > 1e-12 else { continue }
            let downward = -n.z / length
            guard downward > 1e-4 else { continue }
            let spacingScale = 1 + 3 * max(0, 1 - downward / denseNormal)
            let faceCover = cover * spacingScale
            let longest = max(simd_distance(t.0, t.1), simd_distance(t.1, t.2), simd_distance(t.2, t.0))
            let steps = max(Int((longest / (settings.spacing * spacingScale / 2)).rounded(.up)), 1)
            // Centroid first so small faces still get a candidate.
            points.insert((t.0 + t.1 + t.2) / 3, minimumDistance: faceCover)
            for i in 0...steps { for j in 0...(steps - i) {
                if j == 0, i.isMultiple(of: 64), isCancelled() { throw CancellationError() }
                let u = Double(i) / Double(steps), v = Double(j) / Double(steps)
                points.insert(t.0 + (t.1 - t.0) * u + (t.2 - t.0) * v, minimumDistance: faceCover)
            } }
        }
        // 3. Drop each contact straight down to the first part surface, or to the pad.
        var pillars: [Pillar] = []
        for (index, p) in points.all.enumerated() {
            if index.isMultiple(of: 1024), isCancelled() { throw CancellationError() }
            let hit = world.highestSurface(belowX: p.x, y: p.y, z: p.z - 0.05, radius: settings.pillarRadius)
            // The first surface below facing down means the contact is inside a part (touching/overlapping parts).
            if hit?.facesDown == true { continue }
            let below = hit?.z
            let top = p.z + lift, bottom = below.map { $0 + lift } ?? settings.padThickness
            // A part surface within one tip length below already holds this point up.
            guard below == nil || top - bottom >= settings.tipLength else { continue }
            pillars.append(Pillar(x: p.x, y: p.y, top: top, bottom: bottom, onPart: below != nil))
        }
        guard pillars.count <= 50_000 else { throw ModelError.invalid("This part would need more than 50,000 supports. Check its orientation and size.") }
        var plan = Plan(settings: settings, lift: lift, pillars: pillars)
        plan.objectIDs = Set(objects.map(\.id))
        plan.pad = try SupportRaft.layout(centers: pillars.filter { !$0.onPart }.map { SIMD2($0.x,$0.y) },
                                         radius: settings.padRadius,
                                         height: settings.padThickness,pillarRadius: settings.maximumPillarRadius,
                                         beveled: settings.padBevel,isCancelled: isCancelled)
        if settings.bracing { plan.braces = braces(for: pillars, settings: settings, lift: lift, world: world) }
        return plan
    }
}

extension SLASupports {
    /// Zig-zag 45° rods between each pillar and its two nearest neighbours within `braceSpan`, over their shared
    /// straight section, dropping any rod that would pass within 1 mm of the part.
    static func braces(for pillars: [Pillar], settings s: Settings, lift: Double, world: SupportGeometry) -> [Brace] {
        var grid: [SIMD2<Int>: [Int]] = [:]
        func cell(_ p: Pillar) -> SIMD2<Int> { SIMD2(Int((p.x / s.braceSpan).rounded(.down)), Int((p.y / s.braceSpan).rounded(.down))) }
        for (i, p) in pillars.enumerated() { grid[cell(p), default: []].append(i) }
        var pairs = Set<SIMD2<Int>>()
        for (i, p) in pillars.enumerated() {
            let c = cell(p)
            var near: [(Int, Double)] = []
            for dx in -1...1 { for dy in -1...1 { for j in grid[c &+ SIMD2(dx, dy)] ?? [] where j != i {
                let d = hypot(pillars[j].x - p.x, pillars[j].y - p.y)
                if d <= s.braceSpan, d > (p.shaftRadius ?? s.pillarRadius)+(pillars[j].shaftRadius ?? s.pillarRadius) { near.append((j, d)) }
            } } }
            for (j, _) in near.sorted(by: { $0.1 < $1.1 || ($0.1 == $1.1 && $0.0 < $1.0) }).prefix(2) { pairs.insert(SIMD2(min(i, j), max(i, j))) }
        }
        var braces: [Brace] = []
        let clearance = 1.0
        for pair in pairs.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }) {
            let a = pillars[pair.x], b = pillars[pair.y]
            let low = max(a.bottom + (a.onPart ? s.tipLength : 0.5), b.bottom + (b.onPart ? s.tipLength : 0.5)) + s.braceRadius
            let high = min(a.top, b.top) - s.tipLength - 1
            let run = hypot(a.x - b.x, a.y - b.y)
            guard high - low >= s.braceMinHeight else { continue }
            var z = low, fromA = true
            while z + run <= high {
                let (p, q) = fromA ? (a, b) : (b, a)
                let brace = Brace(low: SIMD3(p.x, p.y, z), high: SIMD3(q.x, q.y, z + run))
                if world.isClear(brace, radius: s.braceRadius + clearance, lift: lift) { braces.append(brace) }
                z += run; fromA.toggle()
            }
        }
        return braces
    }
}

/// World-space triangles of the plate with an XY bucket grid for downward ray casts.
struct SupportGeometry {
    let triangles: [(SIMD3<Double>, SIMD3<Double>, SIMD3<Double>)]
    private let cell = 2.0
    private var buckets: [SIMD2<Int>: [Int]] = [:]

    init(_ objects: [SceneObject]) {
        var triangles: [(SIMD3<Double>, SIMD3<Double>, SIMD3<Double>)] = []
        for object in objects {
            let m = object.transform.matrix, mesh = object.mesh
            let world = mesh.positions.map { p -> SIMD3<Double> in let w = m * SIMD4(p, 1); return SIMD3(Double(w.x), Double(w.y), Double(w.z)) }
            for i in stride(from: 0, to: mesh.indices.count, by: 3) {
                triangles.append((world[Int(mesh.indices[i])], world[Int(mesh.indices[i + 1])], world[Int(mesh.indices[i + 2])]))
            }
        }
        self.triangles = triangles
        for (i, t) in triangles.enumerated() {
            let lo = simd_min(simd_min(t.0, t.1), t.2), hi = simd_max(simd_max(t.0, t.1), t.2)
            for x in Int((lo.x / cell).rounded(.down))...Int((hi.x / cell).rounded(.down)) {
                for y in Int((lo.y / cell).rounded(.down))...Int((hi.y / cell).rounded(.down)) { buckets[SIMD2(x, y), default: []].append(i) }
            }
        }
    }

    /// Where a pillar from (x, y, z) straight down lands. `facesDown` is true when the first surface under the
    /// centre faces down, meaning the start point is inside a part. Rim samples (at `radius`) only look for
    /// upward-facing surfaces, so a sloped contact face doesn't count as an obstacle for its own pillar.
    func highestSurface(belowX x: Double, y: Double, z: Double, radius: Double) -> (z: Double, facesDown: Bool)? {
        var best: (z: Double, facesDown: Bool)?
        let probes=radius>0 ? [(x,y),(x+radius,y),(x-radius,y),(x,y+radius),(x,y-radius)]:[(x,y)]
        for (k, (sx, sy)) in probes.enumerated() {
            for i in buckets[SIMD2(Int((sx / cell).rounded(.down)), Int((sy / cell).rounded(.down)))] ?? [] {
                let t = triangles[i], down = simd_cross(t.1 - t.0, t.2 - t.0).z < 0
                guard k == 0 || !down, let hz = Self.height(of: t, x: sx, y: sy), hz < z, hz > best?.z ?? -.infinity else { continue }
                best = (hz, down)
            }
        }
        return best
    }

    /// Lowest triangle surface strictly above `z` at (x, y), and whether it faces up (meaning the point is inside a part).
    func lowestSurface(aboveX x: Double, y: Double, z: Double) -> (z: Double, facesUp: Bool)? {
        var best: (z: Double, facesUp: Bool)?
        for i in buckets[SIMD2(Int((x / cell).rounded(.down)), Int((y / cell).rounded(.down)))] ?? [] {
            let t = triangles[i]
            guard let hz = Self.height(of: t, x: x, y: y), hz > z, hz < best?.z ?? .infinity else { continue }
            best = (hz, simd_cross(t.1 - t.0, t.2 - t.0).z > 0)
        }
        return best
    }

    /// True when a rod (print coordinates) keeps `margin` from the part: sampled along its length and around it,
    /// no sample is inside a part or has a part surface within `margin` above or below (part z = print z − lift).
    func isClear(_ b: SLASupports.Brace, radius margin: Double, lift: Double) -> Bool {
        let steps = max(Int((simd_distance(b.low, b.high) / 0.5).rounded(.up)), 1)
        for i in 0...steps {
            let p = b.low + (b.high - b.low) * (Double(i) / Double(steps))
            for (dx, dy) in [(0.0, 0.0), (margin, 0), (-margin, 0), (0, margin), (0, -margin)] {
                let x = p.x + dx, y = p.y + dy, z = p.z - lift
                if let above = lowestSurface(aboveX: x, y: y, z: z), above.facesUp { return false } // Inside a part.
                if let above = lowestSurface(aboveX: x, y: y, z: z - margin), above.z < z + margin { return false }
                if let below = highestSurface(belowX: x, y: y, z: z + margin, radius: 0), below.z > z - margin { return false }
            }
        }
        return true
    }

    /// Nonzero vertical winding, matching the slicer's overlapping-solid rule.
    /// A tiny XY perturbation avoids counting both triangles on a shared edge.
    func contains(_ point: SIMD3<Double>) -> Bool {
        let x=point.x+1.234e-7,y=point.y+2.345e-7
        var winding=0
        for i in buckets[SIMD2(Int(floor(x/cell)),Int(floor(y/cell)))] ?? [] {
            let t=triangles[i]
            if let z=Self.height(of:t,x:x,y:y),z<point.z-1e-6 {
                winding += simd_cross(t.1-t.0,t.2-t.0).z<0 ? 1:-1
            }
        }
        return winding != 0
    }
    func isClear(_ p:SLASupports.Pillar,settings:SLASupports.Settings,lift:Double,
                 lowerContact:Double,upperContact:Double) -> Bool {
        // The cone at each selected contact intentionally intersects that
        // surface. Test the shaft/shoulders between those engagement zones.
        let cone=min(settings.tipLength,(upperContact-lowerContact)/(p.onPart ? 2:1))
        let low=p.onPart ? lowerContact+cone:p.bottom-lift+0.01
        let high=upperContact-cone
        guard high>low else { return true }
        var heights=[low,high]
        heights += p.sections(settings:settings).map { $0.z-lift }.filter { $0>low && $0<high }
        let steps=max(1,Int(ceil((high-low)/2)))
        for i in 1..<steps { heights.append(low+(high-low)*Double(i)/Double(steps)) }
        for z in heights {
            guard let radius=p.radius(at:z+lift,settings:settings) else { continue }
            for k in 0..<8 {
                let angle=Double(k)*Double.pi/4
                if contains(SIMD3(p.x+radius*cos(angle),p.y+radius*sin(angle),z)) { return false }
            }
        }
        return true
    }

    /// Height of the triangle's plane at (x, y) if the point projects inside it.
    static func height(of t: (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>), x: Double, y: Double) -> Double? {
        let (a, b, c) = t
        let d = (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
        guard abs(d) > 1e-14 else { return nil }
        let u = ((b.y - c.y) * (x - c.x) + (c.x - b.x) * (y - c.y)) / d
        let v = ((c.y - a.y) * (x - c.x) + (a.x - c.x) * (y - c.y)) / d
        guard u >= -1e-9, v >= -1e-9, u + v <= 1 + 1e-9 else { return nil }
        return u * a.z + v * b.z + (1 - u - v) * c.z
    }

    /// Vertices with no lower neighbour, and edges joining two of them (matched by position, since importers
    /// don't share vertices between triangles).
    func localMinima() -> (points: [SIMD3<Double>], edges: [(SIMD3<Double>, SIMD3<Double>)]) {
        func key(_ p: SIMD3<Double>) -> SIMD3<Int64> { SIMD3(Int64((p.x * 1e4).rounded()), Int64((p.y * 1e4).rounded()), Int64((p.z * 1e4).rounded())) }
        var lowest: [SIMD3<Int64>: (point: SIMD3<Double>, isMinimum: Bool)] = [:]
        for t in triangles {
            for (p, others) in [(t.0, [t.1, t.2]), (t.1, [t.0, t.2]), (t.2, [t.0, t.1])] {
                let entry = lowest[key(p)] ?? (p, true)
                lowest[key(p)] = (p, entry.isMinimum && others.allSatisfy { $0.z >= p.z - 1e-6 })
            }
        }
        var edges: [SIMD3<Int64>: (SIMD3<Double>, SIMD3<Double>)] = [:]
        for t in triangles {
            for (a, b) in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] where lowest[key(a)]?.isMinimum == true && lowest[key(b)]?.isMinimum == true {
                let (ka, kb) = (key(a), key(b))
                edges[(ka.x, ka.y, ka.z) < (kb.x, kb.y, kb.z) ? ka &+ kb &* 3 : kb &+ ka &* 3] = (a, b)
            }
        }
        // Sorted so the same plate always gets the same supports (dictionary order varies between runs).
        func before(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Bool { (a.z, a.x, a.y) < (b.z, b.x, b.y) }
        return (lowest.values.filter(\.isMinimum).map(\.point).sorted(by: before),
                edges.values.sorted { before($0.0, $1.0) || ($0.0 == $1.0 && before($0.1, $1.1)) })
    }
}

/// Points kept at least a minimum distance apart, found through a uniform hash grid.
struct PointGrid {
    let cell: Double
    private(set) var all: [SIMD3<Double>] = []
    private var cells: [SIMD2<Int>: [Int]] = [:]
    init(cell: Double) { self.cell = max(cell, 0.01) }
    @discardableResult mutating func insert(_ p: SIMD3<Double>, minimumDistance: Double) -> Bool {
        let cx = Int((p.x / cell).rounded(.down)), cy = Int((p.y / cell).rounded(.down)), reach = Int((minimumDistance / cell).rounded(.up))
        for dx in -reach...reach { for dy in -reach...reach {
            for i in cells[SIMD2(cx + dx, cy + dy)] ?? [] where simd_distance(all[i], p) < minimumDistance { return false }
        } }
        cells[SIMD2(cx, cy), default: []].append(all.count); all.append(p); return true
    }
}

extension PlateExport {
    /// Plans Resinroom's own supports and writes a P1 file: pad, pillars and tips unioned with the lifted part.
    public static func exportWithSupports(_ objects: [SceneObject], template: PP1File, material: MaterialProfile? = nil,
                                          settings: SLASupports.Settings? = .init(), antialias: Bool = true,
                                          progress: @escaping @Sendable (Double) -> Void = { _ in },
                                          isCancelled: @escaping @Sendable () -> Bool = { false }) throws -> Data {
        let objects = objects.filter(\.isVisible)
        guard !objects.isEmpty else { throw ModelError.invalid("There are no visible objects to export.") }
        let lift = SupportScene.lift(objects: objects, defaults: settings)
        for object in objects {
            let b = object.worldBounds
            if SupportScene.settings(for: object, defaults: settings) == nil && b.minimum.z > 0.01 {
                throw ModelError.invalid("“\(object.name)” has supports disabled and is floating above the plate.")
            }
            guard b.minimum.x >= -BuildPlate.size.x / 2, b.maximum.x <= BuildPlate.size.x / 2,
                  b.minimum.y >= -BuildPlate.size.y / 2, b.maximum.y <= BuildPlate.size.y / 2, b.minimum.z >= -0.001,
                  Double(b.maximum.z) + SupportScene.lift(for: object, defaults: settings) <= Double(BuildPlate.size.z) else {
                throw ModelError.invalid("“\(object.name)” plus its supports doesn’t fit the build volume.")
            }
        }
        guard let templateThickness = template.layers.last?.thickness else { throw ModelError.invalid("The template has no layers.") }
        let thickness = try material.map { try PP1Writer.LayerSettings(preset: $0).thickness } ?? templateThickness
        let plan = try SupportScene.plan(objects, defaults: settings, thickness: thickness, isCancelled: isCancelled)
        progress(0.1)
        let raster = PlateRaster(machine: template.machine), slicer = try MeshSlicer(objects: SupportScene.displayObjects(objects, defaults: settings), sourceLift: lift)
        let count = Int(((slicer.height + lift) / thickness).rounded(.up))
        let results = LayerResults(count: count)
        DispatchQueue.concurrentPerform(iterations: count) { i in
            guard !isCancelled() else { return }
            let z = (Double(i) + 0.5) * thickness
            results.set(i, slicer.layer(i, thickness: thickness, raster: raster, antialias: antialias, lift: lift, discs: plan?.discs(at: z) ?? []))
            progress(0.1 + results.fraction * 0.9)
        }
        guard !isCancelled() else { throw CancellationError() }
        let preview = objects.map(\.worldBounds).map { PlateRect(x0: Double($0.minimum.x), y0: Double($0.minimum.y), x1: Double($0.maximum.x), y1: Double($0.maximum.y)) }
        let name = objects.count == 1 ? objects[0].name : "\(objects.count) parts"
        return try PP1Writer.write(PP1Writer.Job(modelName: name, layers: results.layers.map { $0! }, preview: preview, material: material), template: template)
    }
}

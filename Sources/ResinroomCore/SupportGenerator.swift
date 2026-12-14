import Foundation

import simd

/// Native SLA pillars, tapered contacts, rafts and braces. Uniform recipes use
/// geometry sampling; AdaptiveV1 adds layer ancestry, local roles and variable
/// dimensions. Preview/slicing share their profiles. Not physically calibrated.
public enum SLASupports {
    public struct Settings: Sendable, Equatable, Codable {
        public var padRadius: Double { max(pillarRadius+padMargin,spacing*0.75) }
        public var elevation = 4.5      // mm between the pad top and the part's lowest point
        public var padThickness = 0.5   // mm (matches Photon Workshop Light/Medium for easier flex/peel)
        public var padBevel = true      // uniform ~40° scraper lip around every outer edge
        public var padPerforated = true // circular holes through open base areas to cut adhesion and aid flex
        public var padMargin = 2.0      // mm the pad extends around each pillar
        public var pillarRadius = 0.75  // mm
        public var tipRadius = 0.175    // mm where a tip touches the part
        public var tipDepth = 0.25      // mm a tip runs into the part, at its contact width
        public var tipLength = 2.0      // mm of tapered cone at each contact (matches Photon Workshop 2.0 mm)
        public var spacing = 3.0        // mm between support points under an overhang
        public var overhangAngle = 45.0 // degrees from horizontal; steeper downward faces get sparser contacts
        public var bracing = true       // zig-zag rods between neighbouring tall pillars
        public var bundling = true      // nearby tall supports share one pillar
        public var braceRadius = 0.325  // mm
        public var braceSpan = 6.0      // mm; pillars farther apart are not braced
        public var braceMinHeight = 6.0  // mm of shared straight pillar needed before bracing: short pillars stand on their own
        public var insideHollow = false // supports inside a hollowed part's cavity; they can never be removed
        /// Supports may stand on the part, only where nothing else can reach: a start, or an underside no support from the
        /// base or leaning around the part can get to. They mark the surface they stand on, so it's off by default.
        public var onPart = false
        /// mm a tip keeps in from the edge of the surface it touches, so taking it off doesn't chip the edge.
        public var edgeOffset = 0.5
        /// mm bracing stays below the part, so cutters can get in to the supports right under it.
        public var braceGap = 3.0
        /// For a part printed straight on the plate (supports off): mm of extra height in its first layers, which squash
        /// against the plate. 0 until a test print says how much a resin squashes.
        public var bottomCorrection = 0.0
        /// Classic: each support its own pillar (nearby tall ones may share). Lattice: pillars on an even grid, braced
        /// to each other all the way up, which crushes and snaps off easily. The app always uses Lattice: there's no
        /// picker, and saved files don't carry a structure. Classic and Branched stay in the code for later.
        public enum Structure: String, Codable, Sendable, CaseIterable {
            case classic, branched, lattice
            public var label: String { switch self { case .classic: "Classic"; case .branched: "Branched"; case .lattice: "Lattice" } }
        }
        public var structure = Structure.lattice
        /// mm between lattice pillars, and the height of each braced cell.
        public var latticeSize = 7.0
        public init() {}

        enum CodingKeys: String, CodingKey {
            case elevation, padThickness, padMargin, padBevel, padPerforated, pillarRadius, tipRadius, tipDepth, tipLength, spacing, overhangAngle
            case bracing, bundling, braceRadius, braceSpan, braceMinHeight, insideHollow, onPart, edgeOffset, braceGap, bottomCorrection, latticeSize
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
            try load(.tipDepth, &tipDepth); try load(.edgeOffset, &edgeOffset); try load(.braceGap, &braceGap); try load(.bottomCorrection, &bottomCorrection); try load(.latticeSize, &latticeSize)
            bracing = try c.decodeIfPresent(Bool.self, forKey: .bracing) ?? bracing
            bundling = try c.decodeIfPresent(Bool.self, forKey: .bundling) ?? bundling
            padBevel = try c.decodeIfPresent(Bool.self,forKey: .padBevel) ?? padBevel
            padPerforated = try c.decodeIfPresent(Bool.self, forKey: .padPerforated) ?? padPerforated
            insideHollow = try c.decodeIfPresent(Bool.self, forKey: .insideHollow) ?? insideHollow
            onPart = try c.decodeIfPresent(Bool.self, forKey: .onPart) ?? onPart
        }

        public enum Preset: String, CaseIterable, Identifiable, Sendable {
            case light = "Light", medium = "Medium", heavy = "Heavy"
            public var id: String { rawValue }
        }
        /// Starting points only; none has been validated in a print yet.
        public init(preset: Preset) {
            self.init()
            switch preset {
            case .light:
                tipRadius = 0.15; tipDepth = 0.2; pillarRadius = 0.6; spacing = 3.2; braceRadius = 0.3
            case .medium:
                break
            case .heavy:
                tipRadius = 0.225; tipDepth = 0.35; pillarRadius = 0.8; spacing = 2.5; braceRadius = 0.4; overhangAngle = 50; padThickness = 0.8
            }
        }
        /// Short name for lists and menus: the preset, or Custom once edited.
        public var displayName: String { preset?.rawValue ?? "Custom" }
        public var preset: Preset? {
            Preset.allCases.first { var candidate = Settings(preset: $0); candidate.padBevel = padBevel; candidate.padPerforated = padPerforated; candidate.bundling = bundling; candidate.insideHollow = insideHollow; candidate.onPart = onPart; candidate.structure = structure; return candidate == self }
        }
        /// Ranges keep pillars printable and the tip narrower than the pillar.
        public var isValid: Bool {
            (1...10).contains(spacing) && (0.05...1).contains(tipRadius) && (0.2...2).contains(pillarRadius) && tipRadius < pillarRadius
                && (0.5...20).contains(elevation) && (0.3...3).contains(padThickness) && (0.5...3).contains(tipLength)
                && (20...80).contains(overhangAngle) && (0...5).contains(padMargin)
                && (0.1...1).contains(braceRadius) && braceRadius <= pillarRadius && (2...15).contains(braceSpan) && (2...50).contains(braceMinHeight)
                && (0...1).contains(tipDepth) && (0...1.5).contains(edgeOffset) && (1...10).contains(braceGap) && (0...3).contains(bottomCorrection) && (3...12).contains(latticeSize)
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
        /// A tip that leans over to reach the surface. The shaft then ends flat at `top`, under `knee`.
        public var head: Head? = nil
        /// A shaft several joined tips share. It has no contact of its own.
        public var isTrunk = false
        /// This tip runs to a shared trunk at (x, y) instead of having its own shaft.
        public var joined = false
        /// One of a row along an edge: it keeps its own pillar, so the pillars stand in a line that follows the edge.
        public var ownPillar = false
        /// All in print coordinates. `tip` is `contact` pushed slightly into the part.
        public struct Head: Sendable, Equatable { public var knee, contact, tip: SIMD3<Double> }
        /// Where this support touches the part, in print coordinates.
        public var contactPoint: SIMD3<Double> { head?.contact ?? SIMD3(x,y,contactZ ?? top) }

        /// Slimmed shoulder radius where the terminal tip cone starts (~0.83× shaft, matching ~1.0/1.24/1.33 mm
        /// branch tops on 1.2/1.5/1.6 mm pillars) so the cone stays slender near the part and breaks cleanly without tags.
        public func tipShoulderRadius(settings s: Settings) -> Double {
            let tip = tipRadius ?? s.tipRadius, shaft = shaftRadius ?? s.pillarRadius
            return max(tip, min(shaft, shaft * 0.83))
        }
        public struct Section: Sendable { public let z: Double; public let radius: Double }
        /// The same piecewise-linear profile drives preview, slices and volume.
        public func sections(settings s: Settings) -> [Section] {
            let tip = tipRadius ?? s.tipRadius, shaft = shaftRadius ?? s.pillarRadius
            let shoulder = tipShoulderRadius(settings: s)
            let length = max(0, top - bottom), cone = min(s.tipLength, length / (onPart ? 2 : 1))
            let flare = 0.8
            var result = [Section(z: bottom, radius: onPart ? tip : shaft)]
            if onPart && cone > 0 {
                result.append(Section(z: bottom + cone, radius: shoulder))
            }
            if isTrunk {
                if top > (result.last?.z ?? bottom) + 1e-8 { result.append(Section(z: top, radius: shaft)) }
                return result
            }
            if head != nil {
                // Narrow smoothly to `shoulder` at the knee so the shaft meets the leaning tip cone flush.
                let start = result.last?.z ?? bottom
                if top - start > 1e-8 {
                    let neckStart = max(start, top - min(flare, (top - start) * 0.25))
                    if onPart {
                        let lowFlare = min(neckStart, start + min(flare, (neckStart - start) * 0.5))
                        if lowFlare > start + 1e-8 && lowFlare < neckStart - 1e-8 {
                            result.append(Section(z: lowFlare, radius: shaft))
                            result.append(Section(z: neckStart, radius: shaft))
                        }
                    } else if neckStart > start + 1e-8 {
                        result.append(Section(z: neckStart, radius: shaft))
                    }
                    result.append(Section(z: top, radius: shoulder))
                }
                return result
            }
            // The slender taper finishes at the surface. What runs on into the part stays at the contact width.
            let surface = min(top, contactZ ?? top)
            let coneBase = surface - cone
            let start = result.last?.z ?? bottom
            if coneBase > start + 1e-8 {
                let neckStart = max(start, coneBase - min(flare, (coneBase - start) * 0.4))
                if onPart {
                    let lowFlare = min(neckStart, start + min(flare, (neckStart - start) * 0.5))
                    if lowFlare > start + 1e-8 && lowFlare < neckStart - 1e-8 {
                        result.append(Section(z: lowFlare, radius: shaft))
                        result.append(Section(z: neckStart, radius: shaft))
                    }
                } else if neckStart > start + 1e-8 {
                    result.append(Section(z: neckStart, radius: shaft))
                }
                result.append(Section(z: coneBase, radius: shoulder))
            } else if !onPart, length > 1e-8 {
                // Very short straight pillar: start straight at shoulder so it tapers cleanly into the tip.
                result[0] = Section(z: bottom, radius: shoulder)
            }
            if surface > (result.last?.z ?? bottom) + 1e-8 { result.append(Section(z: surface, radius: tip)) }
            if top > (result.last?.z ?? bottom) + 1e-8 { result.append(Section(z: top, radius: tip)) }
            return result
        }
        /// A leaning tip is one straight taper from its slimmed shoulder through `contact` into the part.
        public func headEndRadius(settings s: Settings) -> Double {
            let tip = tipRadius ?? s.tipRadius, shoulder = tipShoulderRadius(settings: s)
            guard let head else { return tip }
            return max(0.05, tip - (shoulder - tip) * simd_distance(head.contact, head.tip) / max(simd_distance(head.knee, head.contact), 1e-9))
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

    /// A straight rod, `low` below `high`, in print coordinates: a brace between two pillars, or (with `radius`) a
    /// branch from the top of a shared pillar out to where its tips start.
    public struct Brace: Sendable, Equatable {
        public var low: SIMD3<Double>, high: SIMD3<Double>
        /// nil: the settings' brace radius.
        public var radius: Double? = nil
        public init(low: SIMD3<Double>, high: SIMD3<Double>, radius: Double? = nil) { self.low = low; self.high = high; self.radius = radius }
    }

    /// Compact 32-byte frustum instance for GPU-instanced viewport support rendering (matches Metal `struct Frustum`).
    public struct Frustum: Sendable, Equatable {
        public var low: SIMD4<Float>   // xyz = start in plate space, w = radius at low
        public var high: SIMD4<Float>  // xyz = end in plate space, w = radius at high
        public init(low: SIMD4<Float>, high: SIMD4<Float>) { self.low = low; self.high = high }
    }

    public struct Plan: Sendable {
        /// Every shaft section, leaning tip cone, branch and brace as compact frustum instances in plate space
        /// (print z minus `lift`), matching `mesh()` and `discs(at:)` without CPU cylinder tessellation.
        public func frustums() -> [Frustum] {
            if usesComponentGeometry {
                var result: [Frustum] = []
                for plan in components {
                    let dz = Float(plan.lift - lift)
                    for var f in plan.frustums() {
                        f.low.z += dz; f.high.z += dz
                        result.append(f)
                    }
                }
                return result
            }
            guard !pillars.isEmpty else { return [] }
            let s = settings
            var result: [Frustum] = []
            result.reserveCapacity(shafts.count * 3 + pillars.count + braces.count + branches.count)
            for p in shafts {
                let sections = p.sections(settings: s)
                let x = Float(p.x), y = Float(p.y)
                for (a, b) in zip(sections, sections.dropFirst()) where b.z > a.z + 1e-8 {
                    result.append(Frustum(
                        low: SIMD4(x, y, Float(a.z - lift), Float(a.radius)),
                        high: SIMD4(x, y, Float(b.z - lift), Float(b.radius))))
                }
            }
            for p in pillars {
                if let head = p.head {
                    let r0 = Float(p.tipShoulderRadius(settings: s)), r1 = Float(p.headEndRadius(settings: s))
                    result.append(Frustum(
                        low: SIMD4(Float(head.knee.x), Float(head.knee.y), Float(head.knee.z - lift), r0),
                        high: SIMD4(Float(head.tip.x), Float(head.tip.y), Float(head.tip.z - lift), r1)))
                }
            }
            for b in braces + branches {
                let r = Float(b.radius ?? s.braceRadius)
                result.append(Frustum(
                    low: SIMD4(Float(b.low.x), Float(b.low.y), Float(b.low.z - lift), r),
                    high: SIMD4(Float(b.high.x), Float(b.high.y), Float(b.high.z - lift), r)))
            }
            return result
        }
        /// Just the support pad/raft mesh in plate space, paired with `frustums()` for GPU-instanced rendering.
        public func raftMesh(sides: Int = 10) throws -> Mesh? {
            if usesComponentGeometry {
                var positions: [SIMD3<Float>] = [], indices: [UInt32] = []
                for plan in components {
                    guard let raft = try plan.raftMesh(sides: sides) else { continue }
                    let offset = UInt32(positions.count), z = Float(plan.lift - lift)
                    positions += raft.positions.map { $0 + SIMD3(0, 0, z) }
                    indices += raft.indices.map { $0 + offset }
                }
                return positions.isEmpty ? nil : try Mesh(positions: positions, indices: indices)
            }
            guard !pillars.isEmpty else { return nil }
            let s = settings
            let centers = shafts.filter { !$0.onPart }.map { SIMD2($0.x, $0.y) }
            return try pad?.mesh(bottom: -lift) ?? SupportRaft.mesh(centers: centers, radius: s.padRadius, bottom: -lift, top: s.padThickness - lift, sides: sides)
        }
        /// Per-group GPU-instanced preview pieces (raft mesh + rod frustums + bounds), in this plan's lift.
        public func partPreviews(sides: Int = 10) throws -> [(raft: Mesh?, rods: [Frustum], bounds: Bounds?, objectIDs: Set<UUID>)] {
            func previewBounds(raft: Mesh?, rods: [Frustum]) -> Bounds? {
                var pts: [SIMD3<Float>] = []
                if let b = raft?.bounds { pts += [b.minimum, b.maximum] }
                for r in rods {
                    let a = SIMD3(r.low.x, r.low.y, r.low.z), b = SIMD3(r.high.x, r.high.y, r.high.z)
                    let pad = max(r.low.w, r.high.w)
                    pts.append(simd_min(a, b) - SIMD3(repeating: pad))
                    pts.append(simd_max(a, b) + SIMD3(repeating: pad))
                }
                return pts.isEmpty ? nil : Bounds(points: pts)
            }
            guard usesComponentGeometry else {
                guard !pillars.isEmpty else { return [] }
                let raft = try raftMesh(sides: sides), rods = frustums()
                return [(raft, rods, previewBounds(raft: raft, rods: rods), objectIDs)]
            }
            return try components.compactMap { plan in
                guard !plan.pillars.isEmpty else { return nil }
                let z = Float(plan.lift - lift)
                let raft = try plan.raftMesh(sides: sides).map { m in
                    try Mesh(positions: m.positions.map { $0 + SIMD3(0, 0, z) }, indices: m.indices)
                }
                let rods = plan.frustums().map { f -> Frustum in
                    var copy = f; copy.low.z += z; copy.high.z += z; return copy
                }
                return (raft, rods, previewBounds(raft: raft, rods: rods), plan.objectIDs)
            }
        }
        /// Pillars, tips and pad as a triangle mesh for previews, in plate space (print z minus `lift`).
        /// One mesh per group of parts that share supports, each with the parts it holds, in this plan's lift.
        public func partMeshes(sides: Int = 10) throws -> [(mesh: Mesh, objectIDs: Set<UUID>)] {
            guard usesComponentGeometry else { return try mesh(sides: sides).map { [($0, objectIDs)] } ?? [] }
            return try components.compactMap { plan in
                guard let mesh = try plan.mesh(sides: sides) else { return nil }
                let z = Float(plan.lift - lift)
                return (try Mesh(positions: mesh.positions.map { $0 + SIMD3(0, 0, z) }, indices: mesh.indices), plan.objectIDs)
            }
        }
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
            for p in shafts {
                let sections = p.sections(settings:s)
                guard let first = sections.first, let last = sections.last else { continue }
                var low = ring(p.x,p.y,first.z,first.radius)
                cap(low,p.x,p.y,first.z,up:false)
                for section in sections.dropFirst() {
                    let high = ring(p.x,p.y,section.z,section.radius); band(low,high); low = high
                }
                cap(low,p.x,p.y,last.z,up:true)
            }
            for p in pillars {
                if let head = p.head {
                    let axis = simd_normalize(head.tip-head.knee)
                    let side = simd_normalize(simd_cross(axis,abs(axis.z) < 0.9 ? SIMD3(0,0,1) : SIMD3(1,0,0))), up = simd_cross(axis,side)
                    func around(_ c: SIMD3<Double>, _ r: Double) -> UInt32 {
                        let start = UInt32(positions.count)
                        for k in 0..<sides {
                            let a = Double(k)/Double(sides)*2 * .pi, q = c+(side*cos(a)+up*sin(a))*r
                            positions.append(SIMD3(Float(q.x),Float(q.y),Float(q.z-lift)))
                        }
                        return start
                    }
                    let base = around(head.knee,p.tipShoulderRadius(settings:s)), end = around(head.tip,p.headEndRadius(settings:s))
                    band(base,end)
                    cap(base,head.knee.x,head.knee.y,head.knee.z,up:false)
                    cap(end,head.tip.x,head.tip.y,head.tip.z,up:true)
                }
            }
            let centers = shafts.filter { !$0.onPart }.map { SIMD2($0.x,$0.y) }
            let raft = try pad?.mesh(bottom: -lift) ?? SupportRaft.mesh(centers: centers,radius: s.padRadius,bottom: -lift,top: s.padThickness-lift,sides: sides)
            if let raft {
                let offset = UInt32(positions.count)
                positions += raft.positions; indices += raft.indices.map { $0+offset }
            }
            for b in braces + branches {
                let axis = simd_normalize(b.high - b.low), r = b.radius ?? s.braceRadius
                let side = simd_normalize(simd_cross(axis, abs(axis.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0))), up = simd_cross(axis, side)
                func rod(_ c: SIMD3<Double>) -> UInt32 {
                    let start = UInt32(positions.count)
                    for k in 0..<sides {
                        let a = Double(k) / Double(sides) * 2 * .pi, p = c + (side * cos(a) + up * sin(a)) * r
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

        public var settings: Settings
        public let lift: Double     // part z 0 is printed at this height
        /// One per contact on the part.
        public internal(set) var pillars: [Pillar]
        /// Shared shafts, when tips are bundled.
        public internal(set) var trunks: [Pillar] = []
        /// Branched structure: rods from the top of a shared shaft out to a junction, where tips start (see
        /// `SupportBranches`). A tip on a branch is `joined`, with its knee at the junction.
        public internal(set) var branches: [Brace] = []
        /// Every shaft that stands on something: separate supports' own, plus the shared ones.
        public var shafts: [Pillar] { pillars.filter { !$0.joined }+trunks }
        /// The contacts before bundling. Hand edits start from these.
        var unbundled: [Pillar] = []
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
            /// Total tip area on pad-landing supports, and what the largest layer asks for, in mm².
            public var contactArea: Double = 0
            /// Largest area added in one layer (a flat underside or ledge), in mm².
            public var largestFlatStep: Double = 0
            /// Roughly where that area is.
            public var largestFlatPoint: SIMD3<Double>?
            /// Every part's large area that starts at once (over `SupportReport.largeFlatLayer`), one point each, so a
            /// plate of copies marks every copy, not just the biggest.
            public var largeFlatPoints: [SIMD3<Double>] = []
            /// Overhang the user's edits left with no support nearby, in mm².
            public var skippedOverhangArea: Double = 0
            /// Lowest point of each connected overhang patch (`>= smallestGap`) left unsupported by user edits.
            public var skippedOverhangPoints: [SIMD3<Double>] = []
            /// Supports the user placed that can't be built where they are.
            public var rejectedPins: Int = 0
            /// Pockets that could pull like a suction cup, in part coordinates.
            public var cupPoints: [SIMD3<Double>] = []
        }
        public var diagnostics: Diagnostics?
        var pad: SupportRaft.Layout?
        /// Rebuilds the pad after supports were added or removed by hand.
        /// After tips are removed: a branch no tip starts from goes, then a shared shaft that nothing uses any more,
        /// with its braces.
        mutating func pruneBranches() {
            guard !branches.isEmpty else { return }
            func near(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Bool { simd_distance(a, b) < 1e-6 }
            func above(_ a: SIMD2<Double>, _ b: SIMD3<Double>) -> Bool { abs(a.x - b.x) < 1e-6 && abs(a.y - b.y) < 1e-6 }
            // A rod stays while it ends at a tip, or at the start of another rod that stays (a twig from a branch's end).
            var ends = pillars.compactMap { $0.joined ? $0.head?.knee : nil }
            var kept = Array(repeating: false, count: branches.count), grew = true
            var reachedShafts = Set<Int>()
            while grew {
                grew = false
                for (i,t) in trunks.enumerated() where !reachedShafts.contains(i) {
                    if ends.contains(where: { above(SIMD2(t.x,t.y),$0) && $0.z >= t.bottom-1e-6 && $0.z <= t.top+1e-6 }) {
                        reachedShafts.insert(i); ends.append(SIMD3(t.x,t.y,t.bottom)); grew = true
                    }
                }
                for (i, b) in branches.enumerated() where !kept[i] && ends.contains(where: { near($0, b.high) }) {
                    kept[i] = true; grew = true; ends.append(b.low)
                }
            }
            branches = branches.indices.filter { kept[$0] }.map { branches[$0] }
            let gone = trunks.filter { t in
                let axis = SIMD2(t.x, t.y)
                return !branches.contains { above(axis, $0.low) } && !pillars.contains { $0.joined && abs($0.x - t.x) < 1e-6 && abs($0.y - t.y) < 1e-6 }
            }
            guard !gone.isEmpty else { return }
            trunks.removeAll { t in gone.contains { $0.x == t.x && $0.y == t.y } }
            braces.removeAll { b in gone.contains { t in above(SIMD2(t.x, t.y), b.low) || above(SIMD2(t.x, t.y), b.high) } }
        }
        mutating func refreshPad() throws {
            let grounded = shafts.filter { !$0.onPart }
            let centers = grounded.map { SIMD2($0.x, $0.y) }
            let radii = grounded.map { $0.shaftRadius ?? settings.pillarRadius }
            pad = centers.isEmpty ? nil : try SupportRaft.layout(centers: centers,radius: settings.padRadius,height: settings.padThickness,
                                                                 pillarRadius: settings.pillarRadius,beveled: settings.padBevel,
                                                                 perforated: settings.padPerforated,pillarRadii: radii,
                                                                 footprints: pad?.footprints ?? [],
                                                                 latticeOrigin: settings.structure == .lattice ? pad?.latticeOrigin : nil,
                                                                 latticePitch: settings.structure == .lattice ? settings.latticeSize : nil,
                                                                 isCancelled: { false })
        }

        /// The same supports where `placement` puts them: slid and turned about Z, as for a part that only moved on the
        /// plate or spun about Z. Heights don't change.
        public func placed(by placement: SupportPlacement) -> Plan {
            guard placement != SupportPlacement() else { return self }
            let turn = Double(placement.angle), c = cos(turn), s = sin(turn)
            let pivot = SIMD2(Double(placement.pivot.x), Double(placement.pivot.y))
            let shift = SIMD2(Double(placement.translation.x), Double(placement.translation.y))
            func move(_ p: SIMD2<Double>) -> SIMD2<Double> {
                let d = p-pivot
                return SIMD2(d.x*c-d.y*s, d.x*s+d.y*c)+pivot+shift
            }
            func move(_ p: SIMD3<Double>) -> SIMD3<Double> { let q = move(SIMD2(p.x,p.y)); return SIMD3(q.x,q.y,p.z) }
            func move(_ pillar: Pillar) -> Pillar {
                var p = pillar; let q = move(SIMD2(p.x,p.y)); p.x = q.x; p.y = q.y
                if let h = p.head { p.head = .init(knee: move(h.knee), contact: move(h.contact), tip: move(h.tip)) }
                return p
            }
            var plan = self
            plan.pillars = pillars.map(move); plan.trunks = trunks.map(move); plan.unbundled = unbundled.map(move)
            plan.braces = braces.map { Brace(low: move($0.low), high: move($0.high), radius: $0.radius) }
            plan.branches = branches.map { Brace(low: move($0.low), high: move($0.high), radius: $0.radius) }
            plan.pad = pad?.placed(move, shift: turn == 0 ? shift : nil, angle: turn)
            plan.components = components.map { $0.placed(by: placement) }
            if var d = diagnostics {
                d.unresolvedPoints = d.unresolvedPoints.map(move); d.unresolvedSurfacePoints = d.unresolvedSurfacePoints.map(move)
                d.skippedOverhangPoints = d.skippedOverhangPoints.map(move)
                d.largestFlatPoint = d.largestFlatPoint.map(move); d.largeFlatPoints = d.largeFlatPoints.map(move)
                plan.diagnostics = d
            }
            return plan
        }

        /// Pad, pillar and tip cross-sections at print height `z`.
        public func discs(at z: Double) -> [MeshSlicer.Disc] {
            if usesComponentGeometry { return components.flatMap { $0.discs(at: z) } }
            let s = settings
            if z < s.padThickness {
                guard z >= 0 else { return [] }
                if let pad { return pad.discs(at: z) }
                // At least 0.75 × spacing so lattice neighbours (diagonals included) overlap into one continuous slab.
                let r = s.padRadius
                return shafts.filter { !$0.onPart }.map { MeshSlicer.Disc(x: $0.x, y: $0.y, r: r) }
            }
            // A rod cut by a horizontal plane is an ellipse; three overlapping discs along the rod match it closely.
            var rods: [MeshSlicer.Disc] = []
            for b in braces + branches where z >= b.low.z && z <= b.high.z && b.high.z > b.low.z {
                let r = b.radius ?? s.braceRadius
                let t = (z - b.low.z) / (b.high.z - b.low.z), c = b.low + (b.high - b.low) * t
                let run = SIMD2(b.high.x - b.low.x, b.high.y - b.low.y), length = simd_length(run)
                let stretch = length > 1e-9 ? (simd_length(b.high - b.low) / (b.high.z - b.low.z) - 1) * r : 0
                let d = length > 1e-9 ? run / length * stretch : .zero
                for k in [-1.0, 0, 1] { rods.append(MeshSlicer.Disc(x: c.x + d.x * k, y: c.y + d.y * k, r: r)) }
            }
            for p in pillars {
                guard let head = p.head, z >= head.knee.z, z <= head.tip.z else { continue }
                let axis = head.tip-head.knee, t = (z-head.knee.z)/axis.z, c = head.knee+axis*t
                let shoulder = p.tipShoulderRadius(settings:s), r = shoulder+(p.headEndRadius(settings:s)-shoulder)*t
                let run = SIMD2(axis.x,axis.y), length = simd_length(run)
                let d = length > 1e-9 ? run/length*(simd_length(axis)/axis.z-1)*r : .zero
                for k in [-1.0,0,1] { rods.append(MeshSlicer.Disc(x: c.x+d.x*k,y: c.y+d.y*k,r: r)) }
            }
            return rods + shafts.compactMap { p in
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
        for p in plan.shafts {
            let sections = p.sections(settings:s)
            for (a,b) in zip(sections,sections.dropFirst()) {
                total += Double.pi*(b.z-a.z)/3*(a.radius*a.radius+a.radius*b.radius+b.radius*b.radius)
            }
        }
        for p in plan.pillars {
            if let head = p.head {
                let a = p.tipShoulderRadius(settings:s), b = p.headEndRadius(settings:s)
                total += Double.pi*simd_distance(head.knee,head.tip)/3*(a*a+a*b+b*b)
            }
        }
        total += plan.pad?.volume ?? 0
        for rod in plan.braces + plan.branches { let r = rod.radius ?? s.braceRadius; total += Double.pi*r*r*simd_distance(rod.low,rod.high) }
        return total / 1000
    }

    public static func combined(_ plans: [Plan], lift: Double) throws -> Plan? {
        guard let first = plans.first else { return nil }
        let pillars = plans.flatMap(\.pillars)
        guard pillars.count <= 50_000 else { throw ModelError.invalid("This plate would need more than 50,000 supports.") }
        var result = Plan(settings: first.settings, lift: lift, pillars: pillars)
        result.trunks = plans.flatMap(\.trunks)
        result.components = plans; result.usesComponentGeometry = true
        result.braces = plans.flatMap(\.braces); result.branches = plans.flatMap(\.branches); result.objectIDs = Set(plans.flatMap(\.objectIDs))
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
            diagnostics.contactArea += d.contactArea
            diagnostics.skippedOverhangArea += d.skippedOverhangArea
            diagnostics.rejectedPins += d.rejectedPins
            let delta = SIMD3<Double>(0, 0, plan.lift - lift)
            if d.largestFlatStep > diagnostics.largestFlatStep {
                diagnostics.largestFlatStep = d.largestFlatStep
                diagnostics.largestFlatPoint = d.largestFlatPoint.map { $0 + delta }
            }
            diagnostics.cupPoints += d.cupPoints.map { $0 + delta }
            diagnostics.largeFlatPoints += d.largeFlatPoints.map { $0 + delta }
            diagnostics.unresolvedPoints += d.unresolvedPoints.map { $0 + delta }
            diagnostics.unresolvedSurfacePoints += d.unresolvedSurfacePoints.map { $0 + delta }
            diagnostics.skippedOverhangPoints += d.skippedOverhangPoints.map { $0 + delta }
        }
        result.diagnostics = hasDiagnostics ? diagnostics : nil
        return result
    }

    /// Plans supports for parts on the plate (part z is measured from the plate; parts may float).
    public static func plan(_ objects: [SceneObject], settings: Settings, thickness: Double,
                            includeCups: Bool = true, validate: Bool = true,
                            isCancelled: @Sendable () -> Bool = { false }) throws -> Plan {
        guard settings.isValid,thickness.isFinite,thickness>0 else { throw ModelError.invalid("Invalid support settings or layer height.") }
        let groups = SupportPreviewCache.groups(objects,settings:settings)
        guard !groups.isEmpty else { throw ModelError.invalid("There is nothing on the plate to support.") }
        let plans = try groups.map { group in
            if isCancelled() { throw CancellationError() }
            return try planGroup(group,settings:settings,thickness:thickness,includeCups:includeCups,validate:validate,isCancelled:isCancelled)
        }
        if plans.count == 1 {
            var result = plans[0]; result.components = plans; return result
        }
        // Groups don't interact, so each keeps its own pad: the plate prints exactly what the preview shows. (One pad
        // laid out again under every group used to join pads that sat close together, but only once sliced.)
        guard let result = try combined(plans, lift: settings.padThickness + settings.elevation) else {
            throw ModelError.invalid("There is nothing on the plate to support.")
        }
        return result
    }
    private static func planGroup(_ objects: [SceneObject],settings: Settings,thickness: Double,
                                  includeCups: Bool, validate: Bool,
                                  isCancelled: @Sendable () -> Bool) throws -> Plan {
        try AdaptiveSupportPlanner.plan(objects,settings:settings,thickness:thickness,includeCups:includeCups,validate:validate,isCancelled:isCancelled)
    }
}

extension SLASupports {
    /// Zig-zag 45° rods between each pillar and its two nearest neighbours (in distinct directions when available so
    /// rows don't form flat 2D fins), over their shared straight section, dropping any rod within 1 mm of the part.
    /// Bundled hex trunks have no tip cone at their top and reach across the hex pitch to brace to each other.
    static func braces(for pillars: [Pillar], settings s: Settings, lift: Double, world: SupportGeometry) -> [Brace] {
        // Trunks carry branches from their top rather than a tip cone, so braces can climb up to `top - braceRadius`
        // (still capped by `braceGap` below the part inside `braces(between:)`).
        let standing = pillars.map { p -> Pillar in
            var copy = p
            if copy.isTrunk { copy.top += s.tipLength + 1 - s.braceRadius }
            return copy
        }
        let trunkSpan = max(s.braceSpan, max(s.spacing * 2, SupportBundler.gridPitch) + 0.5)
        let cellSpan = max(s.braceSpan, trunkSpan)
        var grid: [SIMD2<Int>: [Int]] = [:]
        func cell(_ p: Pillar) -> SIMD2<Int> { SIMD2(Int((p.x / cellSpan).rounded(.down)), Int((p.y / cellSpan).rounded(.down))) }
        for (i, p) in standing.enumerated() { grid[cell(p), default: []].append(i) }
        var pairs = Set<SIMD2<Int>>()
        for (i, p) in standing.enumerated() {
            let c = cell(p)
            var near: [(index: Int, distance: Double, direction: SIMD2<Double>, isTrunk: Bool)] = []
            for dx in -1...1 { for dy in -1...1 { for j in grid[c &+ SIMD2(dx, dy)] ?? [] where j != i {
                let q = standing[j]
                let vx = q.x - p.x, vy = q.y - p.y, d = hypot(vx, vy)
                let maxSpan = (p.isTrunk || q.isTrunk) ? trunkSpan : s.braceSpan
                if d <= maxSpan, d > (p.shaftRadius ?? s.pillarRadius) + (q.shaftRadius ?? s.pillarRadius) {
                    near.append((j, d, SIMD2(vx / d, vy / d), q.isTrunk))
                }
            } } }
            // Trunks prefer bracing to neighbouring trunks first so the bundled hex field forms a continuous truss
            // rather than having closer perimeter pillars consume both slots; remaining slots fill from any neighbour.
            near.sort {
                if p.isTrunk && $0.isTrunk != $1.isTrunk { return $0.isTrunk }
                return $0.distance < $1.distance || ($0.distance == $1.distance && $0.index < $1.index)
            }
            guard let first = near.first else { continue }
            pairs.insert(SIMD2(min(i, first.index), max(i, first.index)))
            // Pick a second neighbour off the first's line (|dot| <= 0.55 allows 60° hex trusses and 90° grids while
            // rejecting 0°/180° collinear flat fins). Fall back to the second nearest when all neighbours are in a line.
            if let second = near.dropFirst().first(where: { abs(simd_dot(first.direction, $0.direction)) <= 0.55 }) ?? near.dropFirst().first {
                pairs.insert(SIMD2(min(i, second.index), max(i, second.index)))
            }
        }
        let ordered = pairs.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) })
        // Each pair is checked alone, so this runs on every core and joins in pair order.
        let found = (try? Parallel.map(count: ordered.count) { index -> [Brace] in
            braces(between: standing[ordered[index].x], standing[ordered[index].y], settings: s, lift: lift, world: world, minimumHeight: s.braceMinHeight)
        }) ?? []
        return found.flatMap { $0 }
    }
    /// Zig-zag braces between two pillars, from just above the pad up to below their tips and the bracing gap below the
    /// part, each clear of the part. None if they share less than `minimumHeight` of straight pillar.
    static func braces(between a: Pillar, _ b: Pillar, settings s: Settings, lift: Double, world: SupportGeometry,
                       minimumHeight: Double, maximumCellHeight: Double? = nil, scaffoldPitch: Double? = nil,
                       minimumAngle: Double = .pi / 6) -> [Brace] {
        let clearance = 1.0
        var braces: [Brace] = []
        // Start ground braces 3 mm above the raft (matching Photon Workshop's crsStartHeight) so the bottom of the
        // support cage can flex slightly when peeling the base off the build plate.
        let low = max(a.bottom + (a.onPart ? s.tipLength : 3.0), b.bottom + (b.onPart ? s.tipLength : 3.0)) + s.braceRadius
        let run = hypot(a.x - b.x, a.y - b.y)
        // The lowest the part comes anywhere over the strip between these two pillars. Every brace that stays below
        // that, with its margin, is clear of the part, so only the ones reaching up near it are tested point by point.
        let margin = s.braceRadius + clearance, halfM = margin * 0.5, diagM = margin * 0.7071
        let strides = max(Int((run / 0.35).rounded(.up)), 1)
        let probeOffsets = [(0.0, 0.0), (halfM, 0), (-halfM, 0), (0, halfM), (0, -halfM),
                            (margin, 0), (-margin, 0), (0, margin), (0, -margin),
                            (diagM, diagM), (-diagM, diagM), (diagM, -diagM), (-diagM, -diagM)]
        var underside = Double.infinity
        for i in 0...strides {
            let t = Double(i) / Double(strides), x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t
            for (dx, dy) in probeOffsets {
                if let hit = world.lowestSurface(aboveX: x + dx, y: y + dy, z: -1e9) { underside = min(underside, hit.z) }
            }
        }
        // Bracing stops below the tips' cones, and at least the bracing gap below the part over it, so cutters can
        // get in to the supports right under the part.
        let high = scaffoldPitch == nil
            ? min(min(a.top, b.top) - s.tipLength - 1, underside + lift - s.braceGap)
            : max(a.top, b.top) - s.tipLength - 1
        guard high - low >= minimumHeight else { return [] }
        // Classic keeps 45-degree braces. Lattice may independently cap their vertical span,
        // subject to `minimumAngle` above horizontal so wide cells never produce drooping rods.
        let rise: Double
        if let pitch = scaffoldPitch, pitch > 0 {
            // Shared storeys prevent close fallback shafts producing tiny, dense brace ladders.
            // Longer ties use whole storeys, so every endpoint stays on the same levels.
            rise = max(pitch, ceil((run - 1e-6) / pitch) * pitch)
        } else {
            rise = max(0.1, min(run, max(run * tan(minimumAngle), maximumCellHeight ?? run)))
        }
        let braceRadius = scaffoldPitch == nil ? margin : max(margin, s.braceGap)
        var z = low, fromA = true
        while z + rise <= high {
            let (p, q) = fromA ? (a, b) : (b, a)
            let brace = Brace(low: SIMD3(p.x, p.y, z), high: SIMD3(q.x, q.y, z + rise))
            let attached = scaffoldPitch == nil || (z <= p.top-s.tipLength-1 && z+rise <= q.top-s.tipLength-1)
            if attached && world.isClear(brace, radius: braceRadius, lift: lift) { braces.append(brace) }
            z += rise; fromA.toggle()
        }
        return braces
    }
}

/// Cached local-space vertex welding per Mesh, so rotating/moving/scaling a single part never re-hashes its corners.
final class MeshWeldCache: @unchecked Sendable {
    let ids: [Int32]
    let vertexCount: Int
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [UUID: MeshWeldCache] = [:]
    static func `for`(_ mesh: Mesh) -> MeshWeldCache {
        lock.lock(); if let cached = known[mesh.id] { lock.unlock(); return cached }; lock.unlock()
        let built = MeshWeldCache(mesh)
        lock.lock(); if known.count > 64 { known.removeAll() }; known[mesh.id] = built; lock.unlock()
        return built
    }
    private init(_ mesh: Mesh) {
        let cornerCount = mesh.indices.count
        var ids = [Int32](repeating: 0, count: cornerCount)
        var keys: [SIMD3<Int64>] = []
        var mask = 1023
        while mask < cornerCount / 3 { mask = mask * 2 + 1 }
        var slots = [Int32](repeating: -1, count: mask + 1)
        func slot(_ k: SIMD3<Int64>) -> Int {
            var h = (UInt64(bitPattern: k.x) &* 0x9E37_79B9_7F4A_7C15) ^ (UInt64(bitPattern: k.y) &* 0xC2B2_AE3D_27D4_EB4F)
            h ^= UInt64(bitPattern: k.z) &* 0x1656_67B1_9E37_79F9
            return Int(truncatingIfNeeded: h ^ (h >> 31)) & mask
        }
        for corner in 0..<cornerCount {
            let p = mesh.positions[Int(mesh.indices[corner])]
            let key = SIMD3(Int64((Double(p.x) * 1e4).rounded()), Int64((Double(p.y) * 1e4).rounded()), Int64((Double(p.z) * 1e4).rounded()))
            var i = slot(key)
            while slots[i] >= 0 && keys[Int(slots[i])] != key { i = (i + 1) & mask }
            if slots[i] < 0 {
                slots[i] = Int32(keys.count); keys.append(key)
                if keys.count * 2 > mask {
                    mask = mask * 2 + 1
                    slots = [Int32](repeating: -1, count: mask + 1)
                    for (n, k) in keys.enumerated() {
                        var j = slot(k)
                        while slots[j] >= 0 { j = (j + 1) & mask }
                        slots[j] = Int32(n)
                    }
                    ids[corner] = Int32(keys.count - 1)
                    continue
                }
            }
            ids[corner] = slots[i]
        }
        self.ids = ids; self.vertexCount = keys.count
    }
}

/// World-space triangles of the plate with a density-sized CSR XY grid for vertical ray casts and surface lookups.
struct SupportGeometry {
    let triangles: [(SIMD3<Double>, SIMD3<Double>, SIMD3<Double>)]
    /// Precomputed sign of triangle normal.z (-1 downward, +1 upward, 0 vertical), avoiding cross products in hot loops.
    private let normalSign: [Int8]
    /// Per triangle: whether it belongs to a hollowed part's inner shell (the cavity's surface).
    private let cavity: [Bool]
    private let hasCavity: Bool
    /// Single-mesh weld reuse when the geometry is one unhollowed object with standard scale.
    private let cachedWeld: MeshWeldCache?
    /// A grid sized to the triangles' density, for straight up/down tests and surface normal lookups.
    private var fine = FineGrid()
    private struct FineGrid {
        var origin = SIMD2<Double>.zero, cell = 2.0, width = 0, height = 0
        var starts: [Int32] = [0], items: [Int32] = []
        /// Conservative per-cell Z bounds so vertical queries skip non-overlapping columns in O(1).
        var minZ: [Double] = [], maxZ: [Double] = []
        func cellIndex(_ x: Double, _ y: Double) -> Int? {
            let cx = Int(((x - origin.x) / cell).rounded(.down)), cy = Int(((y - origin.y) / cell).rounded(.down))
            guard cx >= 0, cy >= 0, cx < width, cy < height else { return nil }
            return cy * width + cx
        }
        /// Where in `items` the triangles whose XY box covers the cell holding (x, y) are. A plain range, so a lookup
        /// copies nothing (a slice would retain the array on every call).
        func range(_ x: Double, _ y: Double) -> Range<Int> {
            guard let c = cellIndex(x, y) else { return 0..<0 }
            return Int(starts[c])..<Int(starts[c + 1])
        }
        func range(cell c: Int) -> Range<Int> {
            Int(starts[c])..<Int(starts[c + 1])
        }
    }

    /// Drain holes cut through the part. The triangles above don't show them, so anything that would stand on the
    /// part checks here first: where a hole is cut, there's nothing to stand on.
    let holes: [HoleCylinder]
    /// Whether `p` is in a hole, or within `margin` of its wall.
    func inHole(_ p: SIMD3<Double>, margin: Double = 0) -> Bool {
        holes.contains { c in
            let a = SIMD3<Double>(c.start), b = SIMD3<Double>(c.end), length = simd_distance(a,b)
            guard length > 1e-9 else { return false }
            let axis = (b-a)/length, along = simd_dot(p-a,axis)
            return along > -0.2 && along < length+0.2 && simd_length(p-a-axis*along) < Double(c.radius)+margin
        }
    }
    init(_ objects: [SceneObject]) {
        var triangles: [(SIMD3<Double>, SIMD3<Double>, SIMD3<Double>)] = [], cavity: [Bool] = []
        let totalTris = objects.reduce(0) { sum, o in sum + o.mesh.indices.count / 3 + (o.innerShell?.indices.count ?? 0) / 3 }
        triangles.reserveCapacity(totalTris)
        cavity.reserveCapacity(totalTris)
        for object in objects {
            let m = object.transform.matrix
            for mesh in [object.mesh,object.innerShell].compactMap({ $0 }) {
                cavity += Array(repeating: mesh.id == object.innerShell?.id, count: mesh.indices.count / 3)
                let positions = mesh.positions
                let world: [SIMD3<Double>]
                if positions.count >= 8192 {
                    let chunks = Parallel.ranges(count: positions.count, size: 4096)
                    let mapped = (try? Parallel.map(count: chunks.count) { c in
                        chunks[c].map { idx -> SIMD3<Double> in
                            let w = m * SIMD4(positions[idx], 1)
                            return SIMD3(Double(w.x), Double(w.y), Double(w.z))
                        }
                    }) ?? []
                    world = mapped.flatMap { $0 }
                } else {
                    world = positions.map { p -> SIMD3<Double> in let w = m * SIMD4(p, 1); return SIMD3(Double(w.x), Double(w.y), Double(w.z)) }
                }
                let idx = mesh.indices
                for i in stride(from: 0, to: idx.count, by: 3) {
                    triangles.append((world[Int(idx[i])], world[Int(idx[i + 1])], world[Int(idx[i + 2])]))
                }
            }
        }
        var normalSign = [Int8](repeating: 0, count: triangles.count)
        for i in triangles.indices {
            let t = triangles[i]
            let nz = (t.1.x - t.0.x) * (t.2.y - t.0.y) - (t.1.y - t.0.y) * (t.2.x - t.0.x)
            normalSign[i] = nz < 0 ? -1 : (nz > 0 ? 1 : 0)
        }
        self.triangles = triangles; self.normalSign = normalSign; self.cavity = cavity; hasCavity = cavity.contains(true)
        if objects.count == 1, objects[0].innerShell == nil, objects[0].transform.scale >= 0.05 {
            cachedWeld = MeshWeldCache.for(objects[0].mesh)
        } else {
            cachedWeld = nil
        }
        holes = objects.flatMap { $0.holeCylinders() }
        fine = Self.fineGrid(triangles)
    }

    private static func fineGrid(_ triangles: [(SIMD3<Double>, SIMD3<Double>, SIMD3<Double>)]) -> FineGrid {
        var grid = FineGrid()
        guard let first = triangles.first else { return grid }
        var lo = SIMD2(first.0.x, first.0.y), hi = lo
        for t in triangles {
            lo = simd_min(lo, SIMD2(min(t.0.x, t.1.x, t.2.x), min(t.0.y, t.1.y, t.2.y)))
            hi = simd_max(hi, SIMD2(max(t.0.x, t.1.x, t.2.x), max(t.0.y, t.1.y, t.2.y)))
        }
        // A margin so a point just outside every triangle (the height test's tolerance) still finds its cell.
        lo -= 0.01; hi += 0.01
        let extent = hi - lo
        // About eight triangles a cell, no coarser than the 2 mm grid and no more than ~4 million cells.
        var cell = min(2.0, max(0.05, (extent.x * extent.y * 8 / Double(triangles.count)).squareRoot()))
        while (extent.x / cell + 1) * (extent.y / cell + 1) > 4_000_000 { cell *= 1.5 }
        grid.origin = lo; grid.cell = cell
        grid.width = Int(extent.x / cell) + 1; grid.height = Int(extent.y / cell) + 1
        let width = grid.width, height = grid.height, totalCells = width * height
        func span(_ t: (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>)) -> (ClosedRange<Int>, ClosedRange<Int>, Double, Double) {
            let minX = min(t.0.x, t.1.x, t.2.x), maxX = max(t.0.x, t.1.x, t.2.x)
            let minY = min(t.0.y, t.1.y, t.2.y), maxY = max(t.0.y, t.1.y, t.2.y)
            let x0 = max(0, Int(((minX - lo.x) / cell).rounded(.down))), x1 = min(width - 1, Int(((maxX - lo.x) / cell).rounded(.down)))
            let y0 = max(0, Int(((minY - lo.y) / cell).rounded(.down))), y1 = min(height - 1, Int(((maxY - lo.y) / cell).rounded(.down)))
            return (x0...max(x0, x1), y0...max(y0, y1), min(t.0.z, t.1.z, t.2.z), max(t.0.z, t.1.z, t.2.z))
        }
        var counts = [Int32](repeating: 0, count: totalCells + 1)
        var minZ = [Double](repeating: .infinity, count: totalCells)
        var maxZ = [Double](repeating: -.infinity, count: totalCells)
        for t in triangles {
            let (xs, ys, z0, z1) = span(t)
            for y in ys {
                let row = y * width
                for x in xs {
                    let c = row + x
                    counts[c + 1] += 1
                    if z0 < minZ[c] { minZ[c] = z0 }
                    if z1 > maxZ[c] { maxZ[c] = z1 }
                }
            }
        }
        for i in 1..<counts.count { counts[i] += counts[i - 1] }
        var next = counts, items = [Int32](repeating: 0, count: Int(counts.last!))
        for (i, t) in triangles.enumerated() {
            let (xs, ys, _, _) = span(t)
            for y in ys {
                let row = y * width
                for x in xs { let c = row + x; items[Int(next[c])] = Int32(i); next[c] += 1 }
            }
        }
        grid.starts = counts; grid.items = items; grid.minZ = minZ; grid.maxZ = maxZ
        return grid
    }

    /// Where a pillar from (x, y, z) straight down lands. `facesDown` is true when the first surface under the
    /// centre faces down, meaning the start point is inside a part. Rim samples (at `radius`) only look for
    /// upward-facing surfaces, so a sloped contact face doesn't count as an obstacle for its own pillar.
    func highestSurface(belowX x: Double, y: Double, z: Double, radius: Double, ignoringCavities: Bool = false) -> (z: Double, facesDown: Bool)? {
        var best: (z: Double, facesDown: Bool)?
        let probes=radius>0 ? [(x,y),(x+radius,y),(x-radius,y),(x,y+radius),(x,y-radius)]:[(x,y)]
        for (k, (sx, sy)) in probes.enumerated() {
            guard let c = fine.cellIndex(sx, sy), fine.minZ[c] < z else { continue }
            for j in fine.range(cell: c) {
                let i = Int(fine.items[j])
                if ignoringCavities && cavity[i] { continue }
                let down = normalSign[i] < 0
                guard k == 0 || !down, let hz = Self.height(of: triangles[i], x: sx, y: sy), hz < z, hz > best?.z ?? -.infinity else { continue }
                best = (hz, down)
            }
        }
        return best
    }

    /// Whether a point on a part's underside is the ceiling of a hollowed part's cavity: with the cavities taken
    /// away, it's inside solid part.
    func inCavity(_ p: SIMD3<Double>) -> Bool {
        guard hasCavity else { return false }
        return highestSurface(belowX: p.x, y: p.y, z: p.z - 0.05, radius: 0, ignoringCavities: true)?.facesDown == true
    }

    /// Lowest triangle surface strictly above `z` at (x, y), and whether it faces up (meaning the point is inside a part).
    func lowestSurface(aboveX x: Double, y: Double, z: Double) -> (z: Double, facesUp: Bool)? {
        guard let c = fine.cellIndex(x, y), fine.maxZ[c] > z else { return nil }
        var best: (z: Double, facesUp: Bool)?
        for j in fine.range(cell: c) {
            let i = Int(fine.items[j])
            guard let hz = Self.height(of: triangles[i], x: x, y: y), hz > z, hz < best?.z ?? .infinity else { continue }
            best = (hz, normalSign[i] > 0)
        }
        return best
    }

    /// Minimum radial clearance (mm) between automatic support shafts/trunks and nearby model walls so UV bleed
    /// and capillary resin never fuse pillars into adjacent walls, narrow slots, or screw holes.
    static let wallClearance = 0.5
    private static let ring12: [(Double, Double)] = (0..<12).map { k in
        let angle = Double(k) * Double.pi / 6
        return (cos(angle), sin(angle))
    }
    private static let braceOffsets: [(Double, Double)] = [
        (0.0, 0.0), (0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5),
        (1.0, 0), (-1.0, 0), (0, 1.0), (0, -1.0),
        (0.7071, 0.7071), (-0.7071, 0.7071), (0.7071, -0.7071), (-0.7071, -0.7071)
    ]

    /// True when a rod (print coordinates) keeps `margin` from the part: sampled along its length and around it,
    /// no sample is inside a part or has a part surface within `margin` above or below (part z = print z − lift).
    /// Single-pass over `fine` per probe point (equivalent to testing inside-part + within `±margin` vertically).
    func isClear(_ b: SLASupports.Brace, radius margin: Double, lift: Double) -> Bool {
        let steps = max(Int((simd_distance(b.low, b.high) / 0.4).rounded(.up)), 1)
        for i in 0...steps {
            let p = b.low + (b.high - b.low) * (Double(i) / Double(steps))
            let z = p.z - lift, zLo = z - margin, zHi = z + margin
            for (ux, uy) in Self.braceOffsets {
                let x = p.x + ux * margin, y = p.y + uy * margin
                guard let c = fine.cellIndex(x, y) else { continue }
                // If every triangle in this column lies strictly below zLo or strictly above zHi, neither inside-part
                // nor ±margin hit can occur.
                if fine.maxZ[c] <= zLo || fine.minZ[c] >= zHi { continue }
                var aboveZ = Double.infinity, aboveUp = false
                for j in fine.range(cell: c) {
                    let idx = Int(fine.items[j])
                    guard let hz = Self.height(of: triangles[idx], x: x, y: y) else { continue }
                    if hz > zLo && hz < zHi { return false }
                    if hz > z && hz < aboveZ { aboveZ = hz; aboveUp = normalSign[idx] > 0 }
                }
                if aboveUp { return false } // Inside a part.
            }
        }
        return true
    }

    /// Solid union intervals for one column, used by the bounded neighborhood sampler.
    /// Nonzero winding handles overlapping shells just like contains().
    func solidIntervals(x: Double, y: Double) -> [(Double, Double)] {
        let x = x+1.234e-7, y = y+2.345e-7
        guard let c = fine.cellIndex(x, y) else { return [] }
        let range = fine.range(cell: c)
        guard !range.isEmpty else { return [] }
        var events: [(Double, Int)] = []
        for j in range {
            let idx = Int(fine.items[j])
            if let z = Self.height(of: triangles[idx], x: x, y: y) {
                events.append((z, normalSign[idx] < 0 ? 1 : -1))
            }
        }
        events.sort { $0.0 < $1.0 }
        var result: [(Double, Double)] = [], winding = 0, start = 0.0, i = 0
        while i < events.count {
            let z = events[i].0, before = winding
            repeat { winding += events[i].1; i += 1 } while i < events.count && abs(events[i].0-z) < 1e-7
            if before == 0 && winding != 0 { start = z }
            if before != 0 && winding == 0 && z > start { result.append((start,z)) }
        }
        // Open columns do not provide a trustworthy volume estimate.
        return winding == 0 ? result : []
    }

    /// Nonzero vertical winding, matching the slicer's overlapping-solid rule.
    /// A tiny XY perturbation avoids counting both triangles on a shared edge.
    func contains(_ point: SIMD3<Double>) -> Bool {
        let x=point.x+1.234e-7,y=point.y+2.345e-7
        guard let c = fine.cellIndex(x, y), fine.minZ[c] < point.z - 1e-6 else { return false }
        var winding=0
        for j in fine.range(cell: c) {
            let idx = Int(fine.items[j])
            if let z=Self.height(of:triangles[idx],x:x,y:y),z<point.z-1e-6 {
                winding += normalSign[idx] < 0 ? 1 : -1
            }
        }
        return winding != 0
    }
    /// Checks whether the vertical column `(rawX, rawY)` is inside the solid at any height in `sortedHeights` (ascending).
    /// Scans the `FineGrid` cell's triangles once instead of once per Z height, matching `contains(_:)` identically.
    private func columnContainsAny(x rawX: Double, y rawY: Double, sortedHeights: [Double]) -> Bool {
        guard let maxZ = sortedHeights.last else { return false }
        let x = rawX + 1.234e-7, y = rawY + 2.345e-7
        guard let c = fine.cellIndex(x, y), fine.minZ[c] < maxZ - 1e-6 else { return false }
        let limit = maxZ - 1e-6
        var events: [(Double, Int)] = []
        events.reserveCapacity(8)
        for j in fine.range(cell: c) {
            let idx = Int(fine.items[j])
            if let z = Self.height(of: triangles[idx], x: x, y: y), z < limit {
                events.append((z, normalSign[idx] < 0 ? 1 : -1))
            }
        }
        guard !events.isEmpty else { return false }
        if events.count > 1 { events.sort { $0.0 < $1.0 } }
        var winding = 0, ei = 0
        for h in sortedHeights {
            let cutoff = h - 1e-6
            while ei < events.count && events[ei].0 < cutoff {
                winding += events[ei].1
                ei += 1
            }
            if winding != 0 { return true }
        }
        return false
    }
    func isClear(_ p:SLASupports.Pillar,settings:SLASupports.Settings,lift:Double,
                 lowerContact:Double,upperContact:Double,clearance:Double=SupportGeometry.wallClearance) -> Bool {
        // The very tip at each selected contact intentionally intersects that surface. Test the full shaft with
        // `clearance` against nearby walls (0.5 mm Z steps so thin lips can't slip between probes), and for straight
        // pillars also test the upper tip cone up to 0.55 mm below contact with ramped clearance so shoulders never
        // fuse into vertical walls, narrow slots, or small screw holes.
        let cone=min(settings.tipLength,(upperContact-lowerContact)/(p.onPart ? 2:1))
        let low=p.onPart ? lowerContact+cone:p.bottom-lift+0.05
        let high=p.head != nil ? min(upperContact-cone, p.top-lift) : upperContact-cone
        let profile = p.sections(settings: settings)
        func radius(at printZ: Double) -> Double? {
            guard printZ >= p.bottom, printZ <= p.top else { return nil }
            for i in 0..<(profile.count - 1) where printZ <= profile[i + 1].z {
                let a = profile[i], b = profile[i + 1]
                return a.radius + (b.radius - a.radius) * (printZ - a.z) / max(b.z - a.z, 1e-12)
            }
            return profile.last?.radius
        }
        func ringClear(at z: Double, radius: Double, extra: Double) -> Bool {
            let rOuter = radius + extra
            for (cx, sy) in Self.ring12 {
                if contains(SIMD3(p.x+rOuter*cx,p.y+rOuter*sy,z)) { return false }
                if extra > 0.15, contains(SIMD3(p.x+radius*cx,p.y+radius*sy,z)) { return false }
            }
            return true
        }
        if high > low {
            let stem = p.shaftRadius ?? settings.pillarRadius
            var heights=[low,high]
            heights.reserveCapacity(Int(ceil((high - low) / 0.5)) + profile.count + 2)
            for sec in profile {
                let sz = sec.z - lift
                if sz > low && sz < high { heights.append(sz) }
            }
            let steps=max(1,Int(ceil((high-low)/0.5)))
            for i in 1..<steps { heights.append(low+(high-low)*Double(i)/Double(steps)) }
            heights.sort()
            var constHeights: [Double] = []
            constHeights.reserveCapacity(heights.count)
            for z in heights {
                guard let r = radius(at: z + lift) else { continue }
                if abs(r - stem) <= 1e-9 {
                    constHeights.append(z)
                } else if !ringClear(at: z, radius: r, extra: clearance) {
                    return false
                }
            }
            if !constHeights.isEmpty {
                let rOuter = stem + clearance
                for (cx, sy) in Self.ring12 {
                    if columnContainsAny(x: p.x + rOuter * cx, y: p.y + rOuter * sy, sortedHeights: constHeights) { return false }
                    if clearance > 0.15, columnContainsAny(x: p.x + stem * cx, y: p.y + stem * sy, sortedHeights: constHeights) { return false }
                }
            }
        }
        if !p.isTrunk && p.head == nil && clearance > 0 {
            let coneLow = max(low, high)
            let coneHigh = upperContact - 0.55
            if coneHigh > coneLow {
                let cSteps = max(1, Int(ceil((coneHigh - coneLow) / 0.25)))
                for i in 1...cSteps {
                    let z = coneLow + (coneHigh - coneLow) * Double(i) / Double(cSteps)
                    guard let radius = radius(at: z + lift) else { continue }
                    let dz = upperContact - z
                    let extra = min(clearance, max(min(0.20, clearance), (dz - 0.35) * 0.45))
                    if !ringClear(at: z, radius: radius, extra: extra) { return false }
                }
            }
        }
        return true
    }

    /// The outward direction of the surface closest to `point`. Queries the CSR `fine` grid directly.
    func surfaceNormal(near point: SIMD3<Double>) -> SIMD3<Double>? {
        guard fine.width > 0, fine.height > 0 else { return nil }
        var best = Double.infinity, normal: SIMD3<Double>?
        func checkCell(_ c: Int) {
            for j in fine.range(cell: c) {
                let t = triangles[Int(fine.items[j])]
                let lo = simd_min(simd_min(t.0, t.1), t.2), hi = simd_max(simd_max(t.0, t.1), t.2)
                guard simd_length(simd_max(simd_max(lo - point, point - hi), .zero)) < best else { continue }
                let n = simd_cross(t.1 - t.0, t.2 - t.0), length = simd_length(n)
                guard length > 1e-12 else { continue }
                let distance = Self.distance(from: point, to: t)
                if distance < best { best = distance; normal = n / length }
            }
        }
        let x0 = max(0, min(fine.width - 1, Int(((point.x - 0.01 - fine.origin.x) / fine.cell).rounded(.down))))
        let x1 = max(0, min(fine.width - 1, Int(((point.x + 0.01 - fine.origin.x) / fine.cell).rounded(.down))))
        let y0 = max(0, min(fine.height - 1, Int(((point.y - 0.01 - fine.origin.y) / fine.cell).rounded(.down))))
        let y1 = max(0, min(fine.height - 1, Int(((point.y + 0.01 - fine.origin.y) / fine.cell).rounded(.down))))
        for cy in y0...y1 { for cx in x0...x1 { checkCell(cy * fine.width + cx) } }
        if normal == nil {
            // Fallback for off-surface queries slightly beyond a single fine cell.
            let pad = max(1, Int((2.0 / fine.cell).rounded(.up)))
            let bx0 = max(0, x0 - pad), bx1 = min(fine.width - 1, x1 + pad)
            let by0 = max(0, y0 - pad), by1 = min(fine.height - 1, y1 + pad)
            for cy in by0...by1 { for cx in bx0...bx1 where cy < y0 || cy > y1 || cx < x0 || cx > x1 {
                checkCell(cy * fine.width + cx)
            } }
        }
        return normal
    }
    /// Closest distance from a point to a triangle.
    private static func distance(from p: SIMD3<Double>, to t: (SIMD3<Double>,SIMD3<Double>,SIMD3<Double>)) -> Double {
        let ab = t.1-t.0, ac = t.2-t.0, n = simd_cross(ab,ac), ap = p-t.0
        let v = simd_dot(simd_cross(ap,ac),n)/simd_dot(n,n), w = simd_dot(simd_cross(ab,ap),n)/simd_dot(n,n)
        if v >= 0, w >= 0, v+w <= 1 { return abs(simd_dot(ap,n))/simd_length(n) }
        func toEdge(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
            let e = b-a, u = min(1,max(0,simd_dot(p-a,e)/max(simd_dot(e,e),1e-18)))
            return simd_distance(p,a+e*u)
        }
        return min(toEdge(t.0,t.1),toEdge(t.1,t.2),toEdge(t.2,t.0))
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

    /// Every triangle corner numbered by position (to 0.1 µm), so corners that meet share a number: importers don't
    /// share vertices between triangles. `ids` has three entries per triangle; `vertexCount` is the number of welded vertices.
    /// Single-mesh parts reuse their local-space `MeshWeldCache` in O(1) across rotations/moves.
    struct WeldedCorners {
        var ids: [Int32] = [], vertexCount: Int = 0
    }
    static func weldKey(_ p: SIMD3<Double>) -> SIMD3<Int64> {
        SIMD3(Int64((p.x * 1e4).rounded()), Int64((p.y * 1e4).rounded()), Int64((p.z * 1e4).rounded()))
    }
    func weldedCorners() -> WeldedCorners {
        if let cachedWeld { return WeldedCorners(ids: cachedWeld.ids, vertexCount: cachedWeld.vertexCount) }
        var welded = WeldedCorners()
        welded.ids = [Int32](repeating: 0, count: triangles.count * 3)
        var keys: [SIMD3<Int64>] = []
        var mask = 1023
        while mask < triangles.count { mask = mask * 2 + 1 }
        var slots = [Int32](repeating: -1, count: mask + 1)
        func slot(_ k: SIMD3<Int64>) -> Int {
            var h = (UInt64(bitPattern: k.x) &* 0x9E37_79B9_7F4A_7C15) ^ (UInt64(bitPattern: k.y) &* 0xC2B2_AE3D_27D4_EB4F)
            h ^= UInt64(bitPattern: k.z) &* 0x1656_67B1_9E37_79F9
            return Int(truncatingIfNeeded: h ^ (h >> 31)) & mask
        }
        for corner in 0..<triangles.count * 3 {
            let t = triangles[corner / 3]
            let key = Self.weldKey(corner % 3 == 0 ? t.0 : corner % 3 == 1 ? t.1 : t.2)
            var i = slot(key)
            while slots[i] >= 0 && keys[Int(slots[i])] != key { i = (i + 1) & mask }
            if slots[i] < 0 {
                slots[i] = Int32(keys.count); keys.append(key)
                if keys.count * 2 > mask {
                    mask = mask * 2 + 1
                    slots = [Int32](repeating: -1, count: mask + 1)
                    for (n, k) in keys.enumerated() {
                        var j = slot(k)
                        while slots[j] >= 0 { j = (j + 1) & mask }
                        slots[j] = Int32(n)
                    }
                    welded.ids[corner] = Int32(keys.count - 1)
                    continue
                }
            }
            welded.ids[corner] = slots[i]
        }
        welded.vertexCount = keys.count
        return welded
    }

    struct LocalMinima {
        var points: [SIMD3<Double>], edges: [(SIMD3<Double>, SIMD3<Double>)]
        /// For each welded vertex, its place in `points`, or -1 when it isn't a minimum.
        var index: [Int32]
    }
    /// Vertices with no lower neighbour, and edges joining two of them (matched by position, since importers
    /// don't share vertices between triangles). A vertex met more than once keeps the position it was last met at.
    func localMinima(_ welded: WeldedCorners) -> LocalMinima {
        let ids = welded.ids, count = welded.vertexCount
        var point = [SIMD3<Double>](repeating: .zero, count: count), isMinimum = [Bool](repeating: true, count: count)
        for (n, t) in triangles.enumerated() {
            let a = Int(ids[3 * n]), b = Int(ids[3 * n + 1]), c = Int(ids[3 * n + 2])
            point[a] = t.0; isMinimum[a] = isMinimum[a] && t.1.z >= t.0.z - 1e-6 && t.2.z >= t.0.z - 1e-6
            point[b] = t.1; isMinimum[b] = isMinimum[b] && t.0.z >= t.1.z - 1e-6 && t.2.z >= t.1.z - 1e-6
            point[c] = t.2; isMinimum[c] = isMinimum[c] && t.0.z >= t.2.z - 1e-6 && t.1.z >= t.2.z - 1e-6
        }
        var edges: [UInt64: (SIMD3<Double>, SIMD3<Double>)] = [:]
        for (n, t) in triangles.enumerated() {
            for (i, j, a, b) in [(0, 1, t.0, t.1), (1, 2, t.1, t.2), (2, 0, t.2, t.0)] {
                let va = Int(ids[3 * n + i]), vb = Int(ids[3 * n + j])
                guard isMinimum[va], isMinimum[vb] else { continue }
                let lo = UInt64(min(va, vb)), hi = UInt64(max(va, vb))
                edges[(lo << 32) | hi] = (a, b)
            }
        }
        // Sorted so the same plate always gets the same supports.
        func before(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Bool { (a.z, a.x, a.y) < (b.z, b.x, b.y) }
        let minima = isMinimum.indices.filter { isMinimum[$0] }.sorted { before(point[$0], point[$1]) }
        var index = [Int32](repeating: -1, count: count)
        for (place, vertex) in minima.enumerated() { index[vertex] = Int32(place) }
        return LocalMinima(points: minima.map { point[$0] },
                           edges: edges.values.sorted { before($0.0, $1.0) || ($0.0 == $1.0 && before($0.1, $1.1)) }, index: index)
    }
}

/// Points kept at least a minimum distance apart, found through a uniform hash grid.
struct PointGrid {
    let cell: Double
    private(set) var all: [SIMD3<Double>] = []
    private var cells: [SIMD2<Int>: [Int]] = [:]
    init(cell: Double) { self.cell = max(cell, 0.01) }
    /// Whether `p` is at least `minimumDistance` from every point already here.
    func hasRoom(for p: SIMD3<Double>, minimumDistance: Double) -> Bool {
        let cx = Int((p.x / cell).rounded(.down)), cy = Int((p.y / cell).rounded(.down)), reach = Int((minimumDistance / cell).rounded(.up))
        for dx in -reach...reach { for dy in -reach...reach {
            for i in cells[SIMD2(cx + dx, cy + dy)] ?? [] where simd_distance(all[i], p) < minimumDistance { return false }
        } }
        return true
    }
    @discardableResult mutating func insert(_ p: SIMD3<Double>, minimumDistance: Double) -> Bool {
        guard hasRoom(for: p, minimumDistance: minimumDistance) else { return false }
        cells[SIMD2(Int((p.x / cell).rounded(.down)), Int((p.y / cell).rounded(.down))), default: []].append(all.count); all.append(p); return true
    }
}

extension PlateExport {
    /// Plans Resinroom's own supports and writes a P1 file: pad, pillars and tips unioned with the lifted part.
    public static func exportWithSupports(_ objects: [SceneObject], printer: PrinterProfile, material: MaterialProfile? = nil,
                                          settings: SLASupports.Settings? = .init(), planned: SLASupports.Plan? = nil,
                                          antialias: Bool = true, picture: Data? = nil,
                                          progress: @escaping @Sendable (Double) -> Void = { _ in },
                                          isCancelled: @escaping @Sendable () -> Bool = { false }) throws -> Data {
        let objects = objects.filter(\.isVisible)
        guard !objects.isEmpty else { throw ModelError.invalid("There are no visible objects to export.") }
        let correction = SupportScene.bottomCorrection(objects: objects, defaults: settings)
        let lift = SupportScene.lift(objects: objects, defaults: settings) + correction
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
        guard let defaultThickness = printer.layers.last?.thickness else { throw ModelError.invalid("The printer profile has no layers.") }
        let thickness = try material.map { try PP1Writer.LayerSettings(preset: $0).thickness } ?? defaultThickness
        // `planned`: the supports Prepare shows (moved with their parts), so the print has exactly those.
        let plan = try planned ?? SupportScene.plan(objects, defaults: settings, thickness: thickness, isCancelled: isCancelled)
        progress(0.1)
        let raster = PlateRaster(machine: printer.machine), slicer = try MeshSlicer(objects: SupportScene.displayObjects(objects, defaults: settings), sourceLift: lift)
        let count = Int(((slicer.height + lift) / thickness).rounded(.up))
        let results = LayerResults(count: count)
        DispatchQueue.concurrentPerform(iterations: count) { i in
            guard !isCancelled() else { return }
            let z = (Double(i) + 0.5) * thickness
            results.set(i, slicer.layer(i, thickness: thickness, raster: raster, antialias: antialias, lift: lift, discs: plan?.discs(at: z) ?? [],
                                        fillsBelow: correction > 0, form: printer.layerForm))
            progress(0.1 + results.fraction * 0.9)
        }
        guard !isCancelled() else { throw CancellationError() }
        let preview = objects.map(\.worldBounds).map { PlateRect(x0: Double($0.minimum.x), y0: Double($0.minimum.y), x1: Double($0.maximum.x), y1: Double($0.maximum.y)) }
        let name = objects.count == 1 ? objects[0].name : "\(objects.count) parts"
        return try printer.write(PP1Writer.Job(modelName: name, layers: results.finished, preview: preview, material: material, picture: picture))
    }
}

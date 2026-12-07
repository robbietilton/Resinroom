import Foundation
import simd

/// Where cached supports go after their part moved: turned about the vertical axis through `pivot`, then shifted.
/// Supports don't depend on where a part sits on the plate or which way it faces around Z, so a part that only
/// slid or spun keeps its supports.
public struct SupportPlacement: Sendable, Equatable {
    public var translation: SIMD3<Float> = .zero
    /// Radians about +Z.
    public var angle: Float = 0
    public var pivot: SIMD3<Float> = .zero
    public init(translation: SIMD3<Float> = .zero, angle: Float = 0, pivot: SIMD3<Float> = .zero) {
        self.translation = translation; self.angle = angle; self.pivot = pivot
    }
    private var turn: simd_quatf { simd_quatf(angle: angle, axis: SIMD3(0, 0, 1)) }
    public func apply(_ p: SIMD3<Float>) -> SIMD3<Float> { turn.act(p - pivot) + pivot + translation }
    public func unapply(_ p: SIMD3<Float>) -> SIMD3<Float> { turn.inverse.act(p - pivot - translation) + pivot }
    public var matrix: simd_float4x4 {
        var shift = matrix_identity_float4x4; shift.columns.3 = SIMD4(pivot + translation, 1)
        var back = matrix_identity_float4x4; back.columns.3 = SIMD4(-pivot, 1)
        return shift * simd_float4x4(turn) * back
    }
    /// The same placement raised or lowered, for showing groups with different lifts together.
    public func raised(_ z: Float) -> SupportPlacement { var copy = self; copy.translation.z += z; return copy }
}

/// Per-independent-group preview cache. Visibility is deliberately absent from cache keys.
public struct SupportPreviewCache {
    public struct Request: Sendable {
        public let objects: [SceneObject]
        public let settings: SLASupports.Settings
        public let thickness: Double
        /// Other recipes are blockers, never additional contact targets. Coordinates use this request’s lift.
        public var obstacles: [SceneObject] = []
        /// A common XY shift is rigid placement, not a change to support geometry.
        func xyTranslation(from other: Request, comparingEdits: Bool = true) -> SIMD3<Float>? {
            guard settings == other.settings, thickness == other.thickness,
                  objects.count == other.objects.count, obstacles.count == other.obstacles.count,
                  let first = objects.first, let previous = other.objects.first else { return nil }
            let shift = first.transform.position-previous.transform.position
            guard shift.z == 0 else { return nil }
            guard !comparingEdits || zip(objects,other.objects).allSatisfy({ $0.supports?.edits == $1.supports?.edits }) else { return nil }
            guard zip(objects,other.objects).allSatisfy({ $0.adjustments == $1.adjustments && $0.innerShell?.id == $1.innerShell?.id }) else { return nil }
            for (object,old) in zip(objects + obstacles,other.objects + other.obstacles) {
                guard object.id == old.id,object.mesh.id == old.mesh.id else { return nil }
                var geometry = old.transform
                geometry.position.x = object.transform.position.x; geometry.position.y = object.transform.position.y
                // Includes exact Z, rotation, uniform scale and retained nonuniform deformation.
                guard geometry == object.transform else { return nil }
                let difference = object.transform.position-old.transform.position-shift
                guard abs(difference.x) <= 0.00001,abs(difference.y) <= 0.00001 else { return nil }
            }
            return shift
        }
        /// How to place `other`'s supports for this request: a plain XY move, or a turn about Z (plus any move) of
        /// everything in it, its parts and any nearby parts it keeps clear of, together as one rigid piece (one part
        /// turned, or several turned as a group). Nil when the supports have to be planned again.
        func placement(from other: Request, comparingEdits: Bool = true) -> SupportPlacement? {
            if let shift = xyTranslation(from: other, comparingEdits: comparingEdits) { return SupportPlacement(translation: shift) }
            guard settings == other.settings, thickness == other.thickness,
                  objects.count == other.objects.count, obstacles.count == other.obstacles.count,
                  let first = objects.first, let firstOld = other.objects.first else { return nil }
            let pairs = Array(zip(objects + obstacles, other.objects + other.obstacles))
            for (index, (object, old)) in pairs.enumerated() {
                guard object.id == old.id, object.mesh.id == old.mesh.id,
                      object.adjustments == old.adjustments, object.innerShell?.id == old.innerShell?.id,
                      // Hand edits only matter on the parts being supported; nearby parts are just kept clear of.
                      index >= objects.count || !comparingEdits || object.supports?.edits == old.supports?.edits,
                      abs(object.transform.position.z - old.transform.position.z) <= 0.001 else { return nil }
            }
            func linear(_ m: simd_float4x4) -> simd_float3x3 {
                simd_float3x3(columns: (SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z),
                                        SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z),
                                        SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z)))
            }
            func origin(_ m: simd_float4x4) -> SIMD3<Float> { SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z) }
            let before = linear(firstOld.transform.matrix)
            guard abs(simd_determinant(before)) > 1e-12 else { return nil }
            let change = linear(first.transform.matrix) * before.inverse
            let angle = atan2(change.columns.0.y, change.columns.0.x)
            let rotation = simd_quatf(angle: angle, axis: SIMD3(0, 0, 1)), turn = simd_float3x3(rotation)
            let placement = SupportPlacement(translation: first.transform.position - firstOld.transform.position, angle: angle,
                                             pivot: firstOld.transform.position)
            for (index, (object, old)) in pairs.enumerated() {
                // Only a turn about the vertical axis: anything that tilts or stretches a part changes its overhangs.
                let previous = linear(old.transform.matrix)
                guard abs(simd_determinant(previous)) > 1e-12 else { return nil }
                let own = linear(object.transform.matrix) * previous.inverse
                for (a, b) in [(own.columns.0, turn.columns.0), (own.columns.1, turn.columns.1), (own.columns.2, turn.columns.2)] {
                    guard simd_reduce_max(abs(a - b)) <= 0.0002 else { return nil }
                }
                // The first part sets the turn and move; every other one has to have gone round with it.
                guard index > 0 else { continue }
                let expected = rotation.act(origin(old.transform.matrix) - placement.pivot) + placement.pivot + placement.translation
                guard simd_reduce_max(abs(origin(object.transform.matrix) - expected)) <= 0.01 else { return nil }
            }
            return placement
        }
    }
    /// Immutable support geometry (either a full mesh or a raft mesh plus GPU-instanced rod frustums) and cheap
    /// placement; moves and turns about Z retain the GPU buffers.
    public struct MeshInstance: Sendable {
        public let mesh: Mesh?
        public let rods: [SLASupports.Frustum]
        public let rodsID: UUID
        public let placement: SupportPlacement
        /// The parts these supports hold, so they can show as selected with them.
        public var objectIDs: Set<UUID> = []
        public var translation: SIMD3<Float> { placement.translation }
        public init(mesh: Mesh, placement: SupportPlacement = SupportPlacement(), objectIDs: Set<UUID> = []) {
            self.mesh = mesh; self.rods = []; self.rodsID = mesh.id; self.placement = placement; self.objectIDs = objectIDs
        }
        public init(raft: Mesh?, rods: [SLASupports.Frustum], rodsID: UUID = UUID(),
                    placement: SupportPlacement = SupportPlacement(), objectIDs: Set<UUID> = []) {
            self.mesh = raft; self.rods = rods; self.rodsID = rodsID; self.placement = placement; self.objectIDs = objectIDs
        }
        public init(mesh: Mesh, translation: SIMD3<Float>) { self.init(mesh: mesh, placement: SupportPlacement(translation: translation)) }
    }
    public struct Entry: Sendable {
        public let request: Request
        /// Geometry remains in the original request's coordinates; apply translation when displaying it.
        public private(set) var plan: SLASupports.Plan
        public private(set) var mesh: Mesh?
        public private(set) var raft: Mesh?
        public private(set) var rods: [SLASupports.Frustum]
        public private(set) var rodsID: UUID
        public let placement: SupportPlacement
        public var translation: SIMD3<Float> { placement.translation }
        public var instance: MeshInstance? {
            if !rods.isEmpty || raft != nil {
                return MeshInstance(raft: raft, rods: rods, rodsID: rodsID, placement: placement, objectIDs: plan.objectIDs)
            }
            return mesh.map { MeshInstance(mesh: $0, placement: placement, objectIDs: plan.objectIDs) }
        }
        /// The same placement with new supports, for showing a result before the full plan arrives.
        public func replacing(plan: SLASupports.Plan, buildFullMesh: Bool? = nil) throws -> Entry {
            var copy = Entry(original: self, placement: placement)
            copy.plan = plan
            copy.raft = try plan.raftMesh()
            copy.rods = plan.frustums()
            copy.rodsID = UUID()
            copy.mesh = (buildFullMesh ?? (mesh != nil)) ? try plan.mesh() : nil
            return copy
        }
        fileprivate init(original: Entry, placement: SupportPlacement) {
            request = original.request; plan = original.plan; mesh = original.mesh
            raft = original.raft; rods = original.rods; rodsID = original.rodsID
            self.placement = placement
        }
        public init(request: Request, plan: SLASupports.Plan, buildFullMesh: Bool = true) throws {
            self.request = request; self.plan = plan
            raft = try plan.raftMesh()
            rods = plan.frustums()
            rodsID = UUID()
            mesh = buildFullMesh ? try plan.mesh() : nil
            placement = SupportPlacement()
        }
    }
    private var entries: [UUID:Entry] = [:]
    public init() {}
    /// Plate height follows print settings, never temporary mesh-generation availability.
    public static func lift(objects: [SceneObject],enabled: Bool,settings: SLASupports.Settings) -> Float {
        Float(SupportScene.lift(objects: objects, defaults: enabled ? settings : nil))
    }
    public func entry(for request: Request) -> Entry? {
        guard let id = request.objects.first?.id,let entry = entries[id],
              let placement = request.placement(from: entry.request) else { return nil }
        return Entry(original: entry, placement: placement)
    }
    /// An older result that still fits while a new plan is on its way: only the hand edits differ.
    public static func carried(_ entry: Entry, to request: Request) -> Entry? {
        guard request.objects.first?.id == entry.request.objects.first?.id,
              let placement = request.placement(from: entry.request, comparingEdits: false) else { return nil }
        return Entry(original: entry, placement: placement)
    }
    /// The supports already showing for a part whose holes or hollow changed but which hasn't moved. They stay on screen
    /// until the new plan is ready, so the supports don't blink off and back on.
    public static func standIn(_ entry: Entry, for request: Request) -> Entry? {
        guard entry.request.objects.map(\.id) == request.objects.map(\.id),
              zip(entry.request.objects,request.objects).allSatisfy({ $0.transform == $1.transform && $0.mesh.id == $1.mesh.id }),
              entry.request.settings == request.settings, entry.request.thickness == request.thickness else { return nil }
        return entry
    }
    public mutating func insert(_ entry: Entry) {
        if let id = entry.request.objects.first?.id { entries[id] = entry }
    }
    public mutating func retain(objects: [SceneObject]) {
        let ids = Set(objects.map(\.id))
        entries = entries.filter { $0.value.request.objects.allSatisfy { ids.contains($0.id) } }
    }
    public static func requests(objects: [SceneObject],settings: SLASupports.Settings,thickness: Double, enabled: Bool = true) -> [Request] {
        var batches: [(SLASupports.Settings, [SceneObject])] = []
        for object in objects where object.isVisible {
            guard let recipe = SupportScene.settings(for: object, defaults: enabled ? settings : nil) else { continue }
            if let i = batches.firstIndex(where: { $0.0 == recipe }) { batches[i].1.append(object) }
            else { batches.append((recipe, [object])) }
        }
        return batches.flatMap { recipe, parts in
            groups(parts, settings: recipe).map { group in
                var request = Request(objects: group, settings: recipe, thickness: thickness)
                let ids = Set(group.map(\.id)), reach = Float(max(recipe.padRadius, recipe.braceSpan) + recipe.pillarRadius)
                let bounds = Bounds(points: group.flatMap { [$0.worldBounds.minimum, $0.worldBounds.maximum] })
                request.obstacles = objects.filter { other in
                    guard other.isVisible, !ids.contains(other.id) else { return false }
                    let b = other.worldBounds
                    return b.minimum.x <= bounds.maximum.x + reach && b.maximum.x >= bounds.minimum.x - reach &&
                           b.minimum.y <= bounds.maximum.y + reach && b.maximum.y >= bounds.minimum.y - reach
                }.sorted { $0.id.uuidString < $1.id.uuidString }.map { other in
                    var copy = other
                    copy.transform.position.z += Float(SupportScene.lift(for: other, defaults: enabled ? settings : nil) - recipe.padThickness - recipe.elevation)
                    return copy
                }
                return request
            }
        }
    }
    public static func build(_ request: Request, includeCups: Bool = true, validate: Bool = true,
                             buildFullMesh: Bool = true, isCancelled: @Sendable () -> Bool = { false }) throws -> Entry {
        try Entry(request: request, plan: validatedPlan(request, includeCups: includeCups, validate: validate, isCancelled: isCancelled), buildFullMesh: buildFullMesh)
    }
    static func validatedPlan(_ request: Request, includeCups: Bool = true, validate: Bool = true,
                              isCancelled: @Sendable () -> Bool = { false }) throws -> SLASupports.Plan {
        let plan = try SLASupports.plan(request.objects,settings:request.settings,thickness:request.thickness,
                                        includeCups: includeCups, validate: validate, isCancelled:isCancelled)
        if isCancelled() { throw CancellationError() }
        if !request.obstacles.isEmpty {
            let world = SupportGeometry(request.obstacles), s = request.settings, lift = s.padThickness + s.elevation
            var samples = 0
            for p in plan.shafts {
                if isCancelled() { throw CancellationError() }
                let sections = p.sections(settings: s)
                for (a, b) in zip(sections, sections.dropFirst()) {
                    let steps = max(1, Int(ceil((b.z - a.z) / 0.5)))
                    for step in 0...steps {
                        if step.isMultiple(of: 64), isCancelled() { throw CancellationError() }
                        samples += 9
                        guard samples <= 4_000_000 else { throw ModelError.invalid("Object support collision checking exceeded its work limit. Separate parts or use a shared recipe.") }
                        let t = Double(step) / Double(steps), z = a.z + (b.z-a.z)*t - lift, r = a.radius + (b.radius-a.radius)*t
                        for k in 0..<9 {
                            let angle = Double(k)*Double.pi/4, radius = k == 8 ? 0 : r
                            if world.contains(SIMD3(p.x+radius*cos(angle), p.y+radius*sin(angle), z)) {
                                throw ModelError.invalid("Supports intersect another object. Move the parts apart or use a shared support recipe.")
                            }
                        }
                    }
                }
            }
            for p in plan.pillars {
                guard let head = p.head else { continue }
                let steps = max(1,Int(ceil(simd_distance(head.knee,head.tip)/0.25)))
                for step in 0...steps {
                    let t = Double(step)/Double(steps)
                    let along: SIMD3<Double> = (head.tip-head.knee)*t
                    let q: SIMD3<Double> = head.knee+along-SIMD3<Double>(0,0,lift)
                    if world.contains(q) { throw ModelError.invalid("Supports intersect another object. Move the parts apart or use a shared support recipe.") }
                }
            }
            for brace in plan.braces + plan.branches where !world.isClear(brace, radius: brace.radius ?? s.braceRadius, lift: lift) {
                throw ModelError.invalid("Support braces intersect another object. Move the parts apart or use a shared support recipe.")
            }
        }
        return plan
    }
    /// Reuse already-generated Auto-prepare plans instead of planning those objects a second time.
    public static func seed(objects: [SceneObject], plan: SLASupports.Plan, thickness: Double, buildFullMesh: Bool = true) throws -> [Entry] {
        let requests = requests(objects:objects,settings:plan.settings,thickness:thickness)
        let components = plan.components.isEmpty ? [plan] : plan.components
        return try requests.map { request in
            guard let component = components.first(where:{ $0.objectIDs == Set(request.objects.map(\.id)) }) else {
                throw ModelError.invalid("Support group ownership is missing.")
            }
            return try Entry(request:request,plan:component,buildFullMesh:buildFullMesh)
        }
    }
    /// Group XY neighbours whose contacts, braces or raft footprints can interact.
    /// Separated groups have disjoint pads, so their meshes remain independently stable.
    public static func groups(_ input: [SceneObject],settings: SLASupports.Settings) -> [[SceneObject]] {
        let objects = input.filter(\.isVisible).sorted { $0.id.uuidString < $1.id.uuidString }
        let padRadius = settings.padRadius
        let reach = max(2*padRadius,settings.braceSpan,settings.spacing*0.75,2*settings.pillarRadius)+0.01
        let bounds = objects.map(\.worldBounds)
        var remaining = Set(objects.indices), result: [[SceneObject]] = []
        while let first = remaining.min() {
            remaining.remove(first)
            var queue = [first],offset = 0
            while offset < queue.count {
                let a = bounds[queue[offset]]; offset += 1
                for next in remaining.sorted() {
                    let b = bounds[next]
                    if Double(a.minimum.x)-reach <= Double(b.maximum.x) && Double(b.minimum.x)-reach <= Double(a.maximum.x) &&
                       Double(a.minimum.y)-reach <= Double(b.maximum.y) && Double(b.minimum.y)-reach <= Double(a.maximum.y) {
                        remaining.remove(next); queue.append(next)
                    }
                }
            }
            result.append(queue.sorted().map { objects[$0] })
        }
        return result
    }
}

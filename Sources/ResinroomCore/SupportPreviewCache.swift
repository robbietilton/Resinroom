import Foundation
import simd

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
    }
    /// Immutable support mesh plus cheap placement; XY moves retain the GPU mesh identity.
    public struct MeshInstance: Sendable {
        public let mesh: Mesh
        public let translation: SIMD3<Float>
        public init(mesh: Mesh,translation: SIMD3<Float> = .zero) { self.mesh = mesh; self.translation = translation }
    }
    public struct Entry: Sendable {
        public let request: Request
        /// Geometry remains in the original request's coordinates; apply translation when displaying it.
        public private(set) var plan: SLASupports.Plan
        public private(set) var mesh: Mesh?
        public let translation: SIMD3<Float>
        public var instance: MeshInstance? { mesh.map { MeshInstance(mesh:$0,translation:translation) } }
        /// The same placement with new supports, for showing a result before the full plan arrives.
        public func replacing(plan: SLASupports.Plan) throws -> Entry {
            var copy = Entry(original: self,translation: translation)
            copy.plan = plan; copy.mesh = try plan.mesh()
            return copy
        }
        fileprivate init(original: Entry,translation: SIMD3<Float>) {
            request = original.request; plan = original.plan; mesh = original.mesh; self.translation = translation
        }
        public init(request: Request,plan: SLASupports.Plan) throws {
            self.request = request; self.plan = plan; mesh = try plan.mesh(); translation = .zero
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
              let shift = request.xyTranslation(from:entry.request) else { return nil }
        return Entry(original:entry,translation:shift)
    }
    /// An older result that still fits while a new plan is on its way: only the hand edits differ.
    public static func carried(_ entry: Entry, to request: Request) -> Entry? {
        guard request.objects.first?.id == entry.request.objects.first?.id,
              let shift = request.xyTranslation(from: entry.request,comparingEdits: false) else { return nil }
        return Entry(original: entry,translation: shift)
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
                let ids = Set(group.map(\.id)), reach = Float(max(recipe.padRadius, recipe.braceSpan) + recipe.maximumPillarRadius)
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
    public static func build(_ request: Request,isCancelled: @Sendable () -> Bool = { false }) throws -> Entry {
        try Entry(request: request, plan: validatedPlan(request, isCancelled: isCancelled))
    }
    static func validatedPlan(_ request: Request,isCancelled: @Sendable () -> Bool = { false }) throws -> SLASupports.Plan {
        let plan = try SLASupports.plan(request.objects,settings:request.settings,thickness:request.thickness,isCancelled:isCancelled)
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
            for brace in plan.braces where !world.isClear(brace, radius: s.braceRadius, lift: lift) {
                throw ModelError.invalid("Support braces intersect another object. Move the parts apart or use a shared support recipe.")
            }
        }
        return plan
    }
    /// Reuse already-generated Auto-prepare plans instead of planning those objects a second time.
    public static func seed(objects: [SceneObject],plan: SLASupports.Plan,thickness: Double) throws -> [Entry] {
        let requests = requests(objects:objects,settings:plan.settings,thickness:thickness)
        let components = plan.components.isEmpty ? [plan] : plan.components
        return try requests.map { request in
            guard let component = components.first(where:{ $0.objectIDs == Set(request.objects.map(\.id)) }) else {
                throw ModelError.invalid("Support group ownership is missing.")
            }
            return try Entry(request:request,plan:component)
        }
    }
    /// Group XY neighbours whose contacts, braces or raft footprints can interact.
    /// Separated groups have disjoint pads, so their meshes remain independently stable.
    public static func groups(_ input: [SceneObject],settings: SLASupports.Settings) -> [[SceneObject]] {
        let objects = input.filter(\.isVisible).sorted { $0.id.uuidString < $1.id.uuidString }
        let padRadius = settings.padRadius
        let reach = max(2*padRadius,settings.braceSpan,settings.spacing*0.75,2*settings.maximumPillarRadius)+0.01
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

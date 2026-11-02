import Foundation

/// Per-independent-group preview cache. Visibility is deliberately absent from cache keys.
public struct SupportPreviewCache {
    public struct Request: Sendable {
        public let objects: [SceneObject]
        public let settings: SLASupports.Settings
        public let thickness: Double
        /// A common XY shift is rigid placement, not a change to support geometry.
        func xyTranslation(from other: Request) -> SIMD3<Float>? {
            guard settings == other.settings, thickness == other.thickness,
                  objects.count == other.objects.count,
                  let first = objects.first, let previous = other.objects.first else { return nil }
            let shift = first.transform.position-previous.transform.position
            guard shift.z == 0 else { return nil }
            for (object,old) in zip(objects,other.objects) {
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
        public let plan: SLASupports.Plan
        public let mesh: Mesh?
        public let translation: SIMD3<Float>
        public var instance: MeshInstance? { mesh.map { MeshInstance(mesh:$0,translation:translation) } }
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
        enabled && objects.contains(where:{ $0.isVisible }) && settings.isValid ? Float(settings.padThickness+settings.elevation) : 0
    }
    public func entry(for request: Request) -> Entry? {
        guard let id = request.objects.first?.id,let entry = entries[id],
              let shift = request.xyTranslation(from:entry.request) else { return nil }
        return Entry(original:entry,translation:shift)
    }
    public mutating func insert(_ entry: Entry) {
        if let id = entry.request.objects.first?.id { entries[id] = entry }
    }
    public mutating func retain(objects: [SceneObject]) {
        let ids = Set(objects.map(\.id))
        entries = entries.filter { $0.value.request.objects.allSatisfy { ids.contains($0.id) } }
    }
    public static func requests(objects: [SceneObject],settings: SLASupports.Settings,thickness: Double) -> [Request] {
        groups(objects,settings:settings).map { Request(objects:$0,settings:settings,thickness:thickness) }
    }
    public static func build(_ request: Request,isCancelled: @Sendable () -> Bool = { false }) throws -> Entry {
        let plan = try SLASupports.plan(request.objects,settings:request.settings,thickness:request.thickness,isCancelled:isCancelled)
        if isCancelled() { throw CancellationError() }
        return try Entry(request:request,plan:plan)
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
        let padRadius = max(settings.pillarRadius+settings.padMargin,settings.spacing*0.75)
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

import Foundation

/// Per-independent-group preview cache. Visibility is deliberately absent from cache keys.
public struct SupportPreviewCache {
    public struct Request: Sendable {
        public let objects: [SceneObject]
        public let settings: SLASupports.Settings
        public let thickness: Double
        func matches(_ other: Request) -> Bool {
            settings == other.settings && thickness == other.thickness && objects.count == other.objects.count &&
            zip(objects,other.objects).allSatisfy { $0.id == $1.id && $0.mesh.id == $1.mesh.id && $0.transform == $1.transform }
        }
    }
    public struct Entry: Sendable {
        public let request: Request
        public let plan: SLASupports.Plan
        public let mesh: Mesh?
        public init(request: Request,plan: SLASupports.Plan) throws {
            self.request = request; self.plan = plan; mesh = try plan.mesh()
        }
    }
    private var entries: [UUID:Entry] = [:]
    public init() {}
    /// Plate height follows print settings, never temporary mesh-generation availability.
    public static func lift(objects: [SceneObject],enabled: Bool,settings: SLASupports.Settings) -> Float {
        enabled && objects.contains(where:{ $0.isVisible }) && settings.isValid ? Float(settings.padThickness+settings.elevation) : 0
    }
    public func entry(for request: Request) -> Entry? {
        guard let id = request.objects.first?.id,let entry = entries[id],entry.request.matches(request) else { return nil }
        return entry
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

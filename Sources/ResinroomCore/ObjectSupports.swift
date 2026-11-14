import Foundation

public struct ObjectSupports: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var settings: SLASupports.Settings
    public var edits: SupportEdits
    public init(enabled: Bool, settings: SLASupports.Settings, edits: SupportEdits = .init()) {
        self.enabled = enabled; self.settings = settings; self.edits = edits
    }
}

/// One common display origin, with independent physical lift and recipe per object.
/// A disabled object stays on the physical plate, even beside a lifted supported part.
public enum SupportScene {
    /// Gives objects without their own settings a copy of `template`.
    public static func materialized(_ objects: [SceneObject], template: ObjectSupports) -> [SceneObject] {
        objects.map { object in
            guard object.supports == nil else { return object }
            var copy = object; copy.supports = template; return copy
        }
    }
    public static func settings(for object: SceneObject, defaults: SLASupports.Settings?) -> SLASupports.Settings? {
        if let override = object.supports { return override.enabled ? override.settings : nil }
        return defaults
    }
    public static func lift(for object: SceneObject, defaults: SLASupports.Settings?) -> Double {
        guard let s = settings(for: object, defaults: defaults), s.isValid else { return 0 }
        return s.padThickness + s.elevation
    }
    /// With no supports anywhere on the plate, every part stands on it: its bottom correction (the largest asked for)
    /// raises the print that much, the gap filled with each part's first layer. Otherwise 0: the pad takes the squash.
    public static func bottomCorrection(objects: [SceneObject], defaults: SLASupports.Settings?) -> Double {
        let visible = objects.filter(\.isVisible)
        guard !visible.isEmpty, visible.allSatisfy({ settings(for: $0, defaults: defaults) == nil }) else { return 0 }
        return visible.map { max(0, $0.supports?.settings.bottomCorrection ?? defaults?.bottomCorrection ?? 0) }.max() ?? 0
    }
    public static func lift(objects: [SceneObject], defaults: SLASupports.Settings?) -> Double {
        objects.filter(\.isVisible).map { lift(for: $0, defaults: defaults) }.max() ?? 0
    }
    public static func displayObjects(_ objects: [SceneObject], defaults: SLASupports.Settings?) -> [SceneObject] {
        let common = lift(objects: objects, defaults: defaults)
        return objects.map { object in
            var copy = object
            copy.transform.position.z += Float(lift(for: object, defaults: defaults) - common)
            return copy
        }
    }
    public static func plan(_ objects: [SceneObject], defaults: SLASupports.Settings?, thickness: Double,
                            isCancelled: @Sendable () -> Bool = { false }) throws -> SLASupports.Plan? {
        let objects = objects.filter(\.isVisible)
        guard objects.allSatisfy({ settings(for: $0, defaults: defaults)?.isValid != false }) else {
            throw ModelError.invalid("Some object support values are out of range.")
        }
        // Keep the established combined raft and cross-object routing for a shared recipe.
        let active = objects.filter { settings(for: $0, defaults: defaults) != nil }
        guard let first = active.first, let recipe = settings(for: first, defaults: defaults) else { return nil }
        if active.count == objects.count && active.allSatisfy({ settings(for: $0, defaults: defaults) == recipe }) {
            return try SLASupports.plan(objects, settings: recipe, thickness: thickness, isCancelled: isCancelled)
        }
        let plans = try SupportPreviewCache.requests(objects: objects, settings: defaults ?? .init(), thickness: thickness,
                                                     enabled: defaults != nil).map { request in
            if isCancelled() { throw CancellationError() }
            return try SupportPreviewCache.validatedPlan(request, isCancelled: isCancelled)
        }
        return try SLASupports.combined(plans, lift: lift(objects: objects, defaults: defaults))
    }
}

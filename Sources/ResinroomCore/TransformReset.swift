import Foundation
import simd

public enum TransformReset {
    public enum Component { case move,rotate,scale }
    /// Move resets placement, not the imported mesh origin. Only offer it when the action moves geometry.
    public static func canApply(to input: [SceneObject], selection: Set<UUID>, component: Component) -> Bool {
        if component == .move {
            let reset = applying(to: input, selection: selection, component: .move)
            return zip(input, reset).contains {
                simd_reduce_max(abs($0.transform.position - $1.transform.position)) > 0.0001
            }
        }
        return input.contains { object in
            guard object.isVisible, selection.contains(object.id) else { return false }
            let values = component == .rotate ? object.transform.rotation : object.transform.worldAxisScale
            let baseline: Float = component == .scale ? 1 : 0
            return simd_reduce_max(abs(values - SIMD3<Float>(repeating: baseline))) > 0.00001
        }
    }

    public static func applying(to input:[SceneObject],selection:Set<UUID>,component:Component) -> [SceneObject] {
        var objects = input
        let indices = objects.indices.filter { objects[$0].isVisible && selection.contains(objects[$0].id) }
        guard !indices.isEmpty else { return objects }
        let ids = Set(indices.map { objects[$0].id })
        if component == .move {
            let bounds = Bounds(points:indices.flatMap { [objects[$0].worldBounds.minimum,objects[$0].worldBounds.maximum] })
            let shift = SIMD3(bounds.center.x,bounds.center.y,bounds.minimum.z)
            for i in indices { objects[i].transform.position -= shift }
        } else {
            for i in indices {
                let center = objects[i].worldBounds.center
                if component == .rotate { objects[i].transform.rotation = .zero }
                else { objects[i].transform = objects[i].transform.resettingScale() }
                objects[i].transform.position += center-objects[i].worldBounds.center
            }
            BuildPlate.raiseToPlate(&objects,ids:ids)
            BuildPlate.settleOnPlate(&objects,before:input,ids:ids)
        }
        return objects
    }
}

/// Numeric transform field readouts and edits for one or more selected parts.
public enum SelectionTransform {
    /// Combined placement of the selection: group XY center and lowest Z (matches `TransformReset` and `SceneObject.placement`).
    public static func placement(of objects: [SceneObject]) -> SIMD3<Float> {
        guard !objects.isEmpty else { return .zero }
        if objects.count == 1 { return objects[0].placement }
        let bounds = Bounds(points: objects.flatMap { [$0.worldBounds.minimum, $0.worldBounds.maximum] })
        return SIMD3(bounds.center.x, bounds.center.y, bounds.minimum.z)
    }

    /// Shared rotation on `axis` (degrees), or `nil` when selected parts have different angles on that axis.
    public static func rotation(of objects: [SceneObject], axis: Int) -> Float? {
        guard let first = objects.first?.transform.rotation[axis] else { return nil }
        return objects.dropFirst().allSatisfy { abs($0.transform.rotation[axis] - first) <= 0.01 } ? first : nil
    }

    /// Shared world-axis scale on `axis` (percentage, e.g. 100), or `nil` when selected parts differ on that axis.
    public static func scalePercent(of objects: [SceneObject], axis: Int) -> Float? {
        guard let first = objects.first?.transform.worldAxisScale[axis] else { return nil }
        let percent = first * 100
        return objects.dropFirst().allSatisfy { abs($0.transform.worldAxisScale[axis] * 100 - percent) <= 0.01 } ? percent : nil
    }

    /// Moves all selected parts together so the group's placement on `axis` becomes `millimeters`, keeping relative layout.
    public static func moving(_ objects: [SceneObject], axis: Int, to millimeters: Float) -> [UUID: Transform] {
        guard !objects.isEmpty else { return [:] }
        let current = placement(of: objects)
        var delta = SIMD3<Float>.zero
        delta[axis] = millimeters - current[axis]
        return Dictionary(uniqueKeysWithValues: objects.map { object in
            var next = object.transform
            next.position += delta
            return (object.id, next)
        })
    }

    /// Sets each selected part's rotation on `axis` (or adds `degrees` when `relative` is true, e.g. scrubbing a mixed
    /// field) about its own center.
    public static func rotating(_ objects: [SceneObject], axis: Int, to degrees: Float, relative: Bool = false) -> [UUID: Transform] {
        Dictionary(uniqueKeysWithValues: objects.map { object in
            var next = object.transform.rotation
            next[axis] = relative ? next[axis] + degrees : degrees
            return (object.id, object.transform(rotatedTo: next))
        })
    }

    /// Scales each selected part on `axis` to `percent`% (or multiplies by `percent / 100` when `relative` is true,
    /// e.g. scrubbing a mixed field) about its own center.
    public static func scaling(_ objects: [SceneObject], axis: Int, to percent: Float, relative: Bool = false) -> [UUID: Transform] {
        Dictionary(uniqueKeysWithValues: objects.map { object in
            var factors = SIMD3<Float>(repeating: 1)
            if relative {
                factors[axis] = percent / 100
            } else {
                let current = object.transform.worldAxisScale[axis]
                factors[axis] = current > 1e-6 ? (percent / 100 / current) : 1
            }
            return (object.id, object.transform.scaled(by: factors, about: object.worldBounds.center))
        })
    }
}

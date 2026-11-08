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

import Foundation

public enum TransformReset {
    public enum Component { case move,rotate,scale }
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
        }
        return objects
    }
}

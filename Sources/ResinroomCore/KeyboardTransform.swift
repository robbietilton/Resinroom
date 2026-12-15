import Foundation
import simd

/// Blender-style modal transform math, independent of AppKit event routing.
public struct KeyboardTransform: Sendable {
    public enum Operation: String, Sendable { case move = "Move", rotate = "Rotate", scale = "Scale" }
    public enum Value: Sendable { case move(SIMD3<Float>), rotate(Float), scale(Float) }
    public let operation: Operation
    public let pivot: SIMD3<Float>
    public private(set) var constraint: GizmoConstraint = .view
    public var numericText = ""
    /// Millimetres per typed unit for a move (25.4 when the interface shows inches).
    public var lengthScale: Float = 1
    private let right, up: SIMD3<Float>
    private let worldPerPoint: Float
    private let start, center: SIMD2<Float>
    private var raw, effective: SIMD2<Float>
    private var angle: Float = 0
    private var lastAngle: Float
    /// Turning about X, Y or Z: the turn measured on that axis's plane, like dragging its gizmo ring, so the turn
    /// follows the pointer and the wedge's edge points at it. `lastPlane` is the pointer on the plane last time.
    private var planeAngle: Float = 0
    private var lastPlane: SIMD3<Float>?

    public init(operation: Operation,pivot: SIMD3<Float>,right: SIMD3<Float>,up: SIMD3<Float>,
                worldPerPoint: Float,start: SIMD2<Float>,center: SIMD2<Float>) {
        self.operation = operation; self.pivot = pivot; self.right = right; self.up = up
        self.worldPerPoint = worldPerPoint; self.start = start; self.center = center
        raw = start; effective = start
        lastAngle = atan2(start.y-center.y,start.x-center.x)
    }
    /// The axis a rotation turns about: the locked axis, or the view direction.
    public var rotationNormal: SIMD3<Float> {
        constraint.axisIndex.map(GizmoConstraint.axis) ?? simd_normalize(simd_cross(right,up))
    }
    /// For drawing a turn: from the pivot to where the pointer was when it began, laid into the plane of the turn
    /// (along the view direction, so on screen it still points at where the pointer started). Nil when the plane is
    /// seen edge-on, or the pointer started on the pivot.
    public var rotationStart: SIMD3<Float>? { onPlane(start) }
    /// A screen point laid into the plane of the turn along the view direction. Nil when the plane is seen edge-on or
    /// the point is on the pivot.
    private func onPlane(_ point: SIMD2<Float>) -> SIMD3<Float>? {
        let normal = rotationNormal, back = simd_normalize(simd_cross(right,up))
        let offset = (point-center)*worldPerPoint
        var vector = right*offset.x+up*offset.y
        let facing = simd_dot(back,normal)
        guard abs(facing) > 0.08, simd_length(point-center) > 1 else { return nil }
        vector -= back*(simd_dot(vector,normal)/facing)
        return simd_length(vector) > 1e-4 ? vector : nil
    }
    /// A locked turn follows the pointer on the axis's plane, unless that plane is edge-on or the turn began on the
    /// pivot; then it's the angle swept on screen.
    private var turnsOnPlane: Bool { constraint.axisIndex != nil && simd_length(start-center) >= 10 && onPlane(start) != nil }
    private mutating func restartPlaneTurn() {
        lastPlane = nil; planeAngle = 0
        guard turnsOnPlane, let from = onPlane(start), let to = onPlane(effective) else { return }
        planeAngle = GizmoConstraint.signedAngle(from: from, to: to, normal: rotationNormal); lastPlane = to
    }
    public mutating func lock(axis: Int,excluding: Bool) {
        guard (0..<3).contains(axis) else { return }
        let next = GizmoConstraint(rawValue: axis+(excluding && operation != .rotate ? 3 : 0))!
        constraint = constraint == next ? .view : next
        restartPlaneTurn()
    }
    public mutating func movePointer(to point: SIMD2<Float>,precision: Bool) {
        guard point.x.isFinite, point.y.isFinite else { return }
        let delta = (point-raw)*(precision ? 0.1 : 1)
        raw = point; effective += delta
        if simd_length(start-center) < 10 { angle += delta.x*0.01 }
        else if simd_length(effective-center) > 1 {
            let next = atan2(effective.y-center.y,effective.x-center.x)
            var step = next-lastAngle
            if step > .pi { step -= 2 * .pi } else if step < -.pi { step += 2 * .pi }
            angle += step; lastAngle = next
        }
        if turnsOnPlane, let now = onPlane(effective) {
            if let lastPlane { planeAngle += GizmoConstraint.signedAngle(from: lastPlane, to: now, normal: rotationNormal) }
            else if let from = onPlane(start) { planeAngle = GizmoConstraint.signedAngle(from: from, to: now, normal: rotationNormal) }
            lastPlane = now
        }
    }
    /// Exact operation delta used for both the live readout and geometry (radians for rotation).
    public func value(snapping: Bool) -> Value? {
        let numeric: Float?
        if numericText.isEmpty { numeric = nil }
        else {
            guard let value = Float(numericText), value.isFinite else { return nil }
            numeric = operation == .move ? value * lengthScale : value
        }
        switch operation {
        case .move:
            var movement = constrainedMove()
            if let numeric {
                if let axis = constraint.axisIndex { movement = GizmoConstraint.axis(axis)*numeric }
                else if constraint == .view { movement = right*numeric }
                else {
                    let direction = simd_length_squared(movement) > 1e-8 ? simd_normalize(movement) : simd_normalize(constraint.mask)
                    movement = direction*numeric
                }
            }
            if snapping { movement = movement.rounded(.toNearestOrAwayFromZero) }
            return .move(movement)
        case .rotate:
            let normal = constraint.axisIndex.map(GizmoConstraint.axis) ?? simd_normalize(simd_cross(right,up))
            let viewNormal = simd_normalize(simd_cross(right,up))
            let facing: Float = simd_dot(normal,viewNormal) >= 0 ? 1 : -1
            var radians = numeric.map { $0 * .pi/180 } ?? (turnsOnPlane ? planeAngle : angle*facing)
            if snapping { let step: Float = .pi/36; radians = (radians/step).rounded()*step }
            return .rotate(radians)
        case .scale:
            let radius = simd_length(start-center)
            var factor = numeric ?? (radius >= 10 ? simd_length(effective-center)/radius : exp((effective.x-start.x+effective.y-start.y)*0.01))
            if numeric == nil { factor = max(factor,0.01) }
            guard factor.isFinite, factor > 0 else { return nil }
            if snapping { factor = max((factor*20).rounded()/20,0.05) }
            return .scale(factor)
        }
    }
    public func applying(to starts: [UUID: Transform],snapping: Bool) -> [UUID: Transform]? {
        guard let value = value(snapping:snapping) else { return nil }
        let update: (Transform) -> Transform
        switch value {
        case .move(let movement):
            update = { var t = $0; t.position += movement; return t }
        case .rotate(let radians):
            let normal = constraint.axisIndex.map(GizmoConstraint.axis) ?? simd_normalize(simd_cross(right,up))
            let rotation = simd_quatf(angle:radians,axis:normal)
            update = { $0.rotated(by:rotation,about:pivot) }
        case .scale(let factor):
            if constraint == .view { update = { $0.scaled(by:factor,about:pivot) } }
            else {
                let factors = SIMD3<Float>(repeating:1)+constraint.mask*(factor-1)
                update = { $0.scaled(by:factors,about:pivot) }
            }
        }
        let result = starts.mapValues(update)
        return result.values.allSatisfy(\.isValid) ? result : nil
    }
    private func constrainedMove() -> SIMD3<Float> {
        let delta = (effective-start)*worldPerPoint
        let viewMove = right*delta.x+up*delta.y
        if let axis = constraint.axisIndex {
            let a = GizmoConstraint.axis(axis), projection = SIMD2(simd_dot(a,right),simd_dot(a,up))
            let denominator = simd_length_squared(projection)
            return a*(denominator > 1e-4 ? simd_dot(delta,projection)/denominator : delta.x)
        }
        if let normal = constraint.normalIndex {
            let u = GizmoConstraint.axis((normal+1)%3), v = GizmoConstraint.axis((normal+2)%3)
            let ux = simd_dot(u,right), uy = simd_dot(u,up), vx = simd_dot(v,right), vy = simd_dot(v,up)
            let determinant = ux*vy-vx*uy
            if abs(determinant) > 1e-4 {
                return u*((delta.x*vy-vx*delta.y)/determinant)+v*((ux*delta.y-delta.x*uy)/determinant)
            }
            return viewMove*constraint.mask
        }
        return viewMove
    }
}

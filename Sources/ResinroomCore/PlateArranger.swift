import Foundation
import simd

/// Conservative shelf packing of transformed bounding boxes. Does not change part orientation.
public enum PlateArranger {
    /// Preserve current orientations whenever possible; otherwise try modest, shared
    /// rigid rotations before declaring failure. Never resize or overlap parts.
    public static func arrangeWithRotations(_ objects: [SceneObject], spacing: Float = 5,
                                            margin: Float = 3, lift: Float = 0) throws -> [SceneObject] {
        guard lift.isFinite, lift >= 0 else { throw ModelError.invalid("Invalid support lift.") }
        func fit(_ objects: [SceneObject]) throws -> [SceneObject] {
            let result = try arrange(objects,spacing:spacing,margin:margin)
            guard result.allSatisfy({ $0.worldBounds.maximum.z+lift <= BuildPlate.size.z+0.001 }) else {
                throw ModelError.invalid("The arranged parts exceed the build height including supports.")
            }
            return result
        }
        do { return try fit(objects) }
        catch is CancellationError { throw CancellationError() }
        catch { /* Try rotation alternatives without changing the source scene. */ }
        // Preserve the existing part-count limit before doing the bounded search.
        guard objects.count <= 512 else { return try fit(objects) }
        for tilt: Float in [0,15,30,45,60,75,90] {
            var fitting: [[SceneObject]] = []
            for axis: SIMD3<Float> in [SIMD3(1,0,0),SIMD3(0,1,0)] {
                for yaw: Float in [0,90] {
                    try Task.checkCancellation()
                    if tilt == 0 && yaw == 0 { continue }
                    let q = simd_quatf(angle:yaw * .pi/180,axis:SIMD3(0,0,1)) *
                            simd_quatf(angle:tilt * .pi/180,axis:axis)
                    let rotated = objects.map { object in
                        var copy = object
                        copy.transform = copy.transform.rotated(by:q,about:object.worldBounds.center)
                        return copy
                    }
                    do { fitting.append(try fit(rotated)) }
                    catch is CancellationError { throw CancellationError() }
                    catch { /* Continue deterministic rotation search. */ }
                }
            }
            // Prefer the least additional tilt, then the shorter print at that tilt.
            if let best = fitting.min(by: {
                ($0.map { $0.worldBounds.size.z }.max() ?? 0) <
                ($1.map { $0.worldBounds.size.z }.max() ?? 0)
            }) { return best }
        }
        throw ModelError.invalid("Could not arrange all parts with this spacing and rotation search. Try Auto-prepare or adjust the orientation manually. Your layout has not been changed.")
    }
    public static func arrange(_ objects: [SceneObject], spacing: Float = 5, margin: Float = 3) throws -> [SceneObject] {
        guard spacing.isFinite, spacing >= 0, margin.isFinite, margin >= 0,
              margin * 2 < min(BuildPlate.size.x, BuildPlate.size.y) else {
            throw ModelError.invalid("Arrangement spacing and margins must be finite, nonnegative, and fit the plate.")
        }
        guard objects.count <= 512 else { throw ModelError.invalid("This arranger supports up to 512 parts.") }
        guard !objects.isEmpty else { return [] }
        let bounds = objects.map(\.worldBounds)
        let width = BuildPlate.size.x - 2 * margin, height = BuildPlate.size.y - 2 * margin
        for i in objects.indices {
            let size = bounds[i].size
            guard objects[i].transform.isValid, size.x.isFinite, size.y.isFinite, size.z.isFinite,
                  size.x <= width, size.y <= height, size.z <= BuildPlate.size.z else {
                throw ModelError.invalid("\(objects[i].name) does not fit within the build volume with the current orientation and margin.")
            }
        }
        let order = objects.indices.sorted {
            if bounds[$0].size.y != bounds[$1].size.y { return bounds[$0].size.y > bounds[$1].size.y }
            if bounds[$0].size.x != bounds[$1].size.x { return bounds[$0].size.x > bounds[$1].size.x }
            return $0 < $1
        }
        var result = objects
        var x: Float = 0, y: Float = 0, rowHeight: Float = 0, usedWidth: Float = 0
        var rowOccupied = false
        for index in order {
            try Task.checkCancellation()
            let b = bounds[index], size = b.size
            if rowOccupied && x + size.x > width {
                x = 0; y += rowHeight + spacing; rowHeight = 0; rowOccupied = false
            }
            guard y + size.y <= height else {
                throw ModelError.invalid("Could not arrange all parts with this spacing. Remove parts or try another orientation. Your layout has not been changed.")
            }
            result[index].transform.position += SIMD3(x - b.minimum.x, y - b.minimum.y, -b.minimum.z)
            usedWidth = max(usedWidth, x + size.x)
            rowHeight = max(rowHeight, size.y); x += size.x + spacing; rowOccupied = true
        }
        let usedHeight = y + rowHeight
        for index in result.indices {
            result[index].transform.position -= SIMD3(usedWidth / 2, usedHeight / 2, 0)
            guard BuildPlate.contains(result[index].worldBounds) else {
                throw ModelError.invalid("Arrangement failed the final build-volume check. Your layout has not been changed.")
            }
        }
        return result
    }
}
